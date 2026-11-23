local _ = require("gettext")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Notification = require("ui/widget/notification")
local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Device = require("device")

local bi_bible = require("bi_bible")
local bi_document = require("bi_document")
local bi_hash = require("bi_hash")
local bi_imagesize = require("bi_imagesize")
local bi_index = require("bi_index")
local bi_planner = require("bi_planner")
local bi_prompts = require("bi_prompts")
local bi_runner = require("bi_runner")
local bi_sceneview = require("bi_sceneview")
local bi_scheduler = require("bi_scheduler")
local bi_speed = require("bi_speed")
local bi_status = require("bi_status")
local bi_transport = require("bi_transport")

local BookImagine = WidgetContainer:extend{
    name = "book-imagine",
    is_doc_only = true,
}

BookImagine.DEFAULTS = {
    server_url = "http://127.0.0.1:11234",
    chat_model = "Shiftedx/Qwen3.8-27B-pi-adapted-MLX-Attention8-BF16-Recurrence",
    image_model = "MOSS-Image-SFT-bf16",
    auto = true, k = 12, k_auto = true, k_min = 5, k_max = 40,
    prefetch = 3, placement = "preview", quality = "full", style = "none",
}

function BookImagine:init()
    self.settings = {}
    for key, value in pairs(BookImagine.DEFAULTS) do
        self.settings[key] = value
    end
    local saved = G_reader_settings:readSetting("book_imagine")
    if type(saved) == "table" then
        for key, value in pairs(saved) do
            self.settings[key] = value
        end
    end
    self.ui.menu:registerToMainMenu(self)
end

function BookImagine:saveSettings()
    G_reader_settings:saveSetting("book_imagine", self.settings)
end

-- Store one setting; replan when it changes how pages are split into scenes.
function BookImagine:setSetting(key, value, replan)
    self.settings[key] = value
    self:saveSettings()
    if replan and self.scenes then
        self:buildPlan()
    end
end

function BookImagine:onReaderReady()
    self.book_hash = (self.ui.doc_settings:readSetting("partial_md5_checksum") or "nohash")
        .. "-" .. tostring(lfs.attributes(self.document.file, "size") or 0)
    self.dir = bi_index.book_dir(DataStorage:getDataDir(), self.book_hash)
    bi_index.ensure_dir(self.dir)

    self.index = bi_index.load_json(self.dir .. "/index.json")
    if type(self.index.scenes) ~= "table" then
        self.index.scenes = {}
    end

    self.bible = bi_index.load_json(self.dir .. "/bible.json")
    if self.bible.seed == nil then
        self.bible = bi_bible.new(math.random(1, 2147483646))
        bi_index.save_json(self.dir .. "/bible.json", self.bible)
    end

    self.speed = bi_speed.new{
        seed_sec_per_page = self.ui.statistics and self.ui.statistics.avg_time or nil,
    }

    self:buildPlan()
    self.prev_page = bi_document.current_page(self.ui)
end

function BookImagine:buildPlan()
    self.k_effective = bi_speed.effective_k(self.settings, self.index.gen_times,
        self.speed and self.speed:sec_per_page())
    local ranges = bi_planner.split_ranges(
        bi_document.chapter_starts(self.ui),
        bi_document.page_count(self.ui),
        self.k_effective, self.settings.k_min)
    local scenes = {}
    local scenes_by_id = {}
    for i, r in ipairs(ranges) do
        local a, b = bi_document.anchors(self.ui, r.first, r.last)
        local id = bi_hash.hex16(self.book_hash .. "|" .. a .. "|" .. b)
        local s = {
            id = id,
            first = r.first,
            last = r.last,
            a = a,
            b = b,
            ordinal = i,
            chapter_title = bi_document.chapter_title(self.ui, r.first),
        }
        table.insert(scenes, s)
        scenes_by_id[id] = s
    end
    self.scenes = scenes
    self.scenes_by_id = scenes_by_id
    self.scheduler = bi_scheduler.new{
        scenes = scenes,
        prefetch = self.settings.prefetch,
        placement = self.settings.placement,
    }
    for _, s in ipairs(scenes) do
        local paths = bi_index.paths(self.dir, s.id)
        if bi_index.file_exists(paths.preview) then
            self.scheduler:mark(s.id, "preview", true)
        end
        if bi_index.file_exists(paths.full) then
            self.scheduler:mark(s.id, "full", true)
        end
        local rec = self.index.scenes[s.id]
        if rec and rec.shown then
            self.scheduler:mark(s.id, "shown", true)
        end
    end
end

function BookImagine:onDocumentRerendered()
    local page_count = bi_document.page_count(self.ui)
    for _, s in ipairs(self.scenes) do
        s.first = bi_document.anchor_to_page(self.ui, s.a)
        if s.b == "end" then
            s.last = page_count
        else
            s.last = bi_document.anchor_to_page(self.ui, s.b) - 1
        end
    end
    self.scheduler:set_scenes(self.scenes)
end

function BookImagine:onPageUpdate(page)
    if self.scheduler == nil then
        return
    end
    local prev = self.prev_page
    self.prev_page = page
    if prev and page == prev + 1 then
        self.speed:on_forward_turn(os.time())
    end
    if bi_document.is_scroll_mode(self.ui) then
        return
    end
    local d = self.scheduler:on_page(prev or page, page)
    if d and d.image then
        self:showScene(d.scene_id, d.image)
    elseif d and d.late then
        self.late_scene = d.scene_id
    end
    self:pump()
end

function BookImagine:showScene(id, kind, mark_shown)
    local paths = bi_index.paths(self.dir, id)
    UIManager:show(bi_sceneview:new{
        image_file = kind == "full" and paths.full or paths.preview,
        is_preview = kind ~= "full",
    }, "full")
    if mark_shown == false then
        return
    end
    self.scheduler:mark(id, "shown", true)
    self.index.scenes[id] = self.index.scenes[id] or {}
    self.index.scenes[id].shown = true
    self.last_scene = id
    bi_index.save_json(self.dir .. "/index.json", self.index)
end

function BookImagine:buildJob(scene, kinds)
    local rec = self.index.scenes[scene.id]
    local text = bi_document.range_text(self.ui, scene.first, scene.last, 12000)
    local user = bi_prompts.user_message(
        scene.chapter_title, text,
        bi_bible.render(self.bible, bi_bible.mentioned_in(self.bible, text), 2000))
    local w, h = Device.screen:getWidth(), Device.screen:getHeight()
    local fw, fh = bi_imagesize.full_size(w, h)
    local pw, ph = bi_imagesize.preview_size(w, h)
    return {
        scene_id = scene.id,
        ordinal = scene.ordinal,
        kinds = kinds,
        text = text,
        user = user,
        system = bi_prompts.SYSTEM,
        bible = self.bible,
        seed = (rec and rec.seed) or self.bible.seed,
        style = bi_prompts.PRESETS[self.settings.style] or self.settings.style,
        quality = bi_prompts.QUALITY[self.settings.quality] or bi_prompts.QUALITY.full,
        size_full = bi_imagesize.to_string(fw, fh),
        size_preview = bi_imagesize.to_string(pw, ph),
        paths = bi_index.paths(self.dir, scene.id),
        server_url = self.settings.server_url,
        chat_model = self.settings.chat_model,
        image_model = self.settings.image_model,
    }
end

function BookImagine:pump(force)
    if self.running then
        return
    end
    if not force and not self.settings.auto then
        return
    end
    if self.scheduler == nil then
        return
    end
    local jobs = self.scheduler:next_jobs(self.prev_page or 1)
    if #jobs == 0 then
        return
    end
    local id = jobs[1].scene_id
    self.job_scene_id = id
    self.job_started = os.time()
    self.job_stage = nil
    local kinds = {}
    for _, j in ipairs(jobs) do
        if j.scene_id == id then
            kinds[#kinds + 1] = j.kind
        end
    end
    self.running = bi_runner.start(self:buildJob(self.scenes_by_id[id], kinds),
        function(st) self:onWorkerStatus(id, st) end,
        function()
            self.running = nil
            self.job_scene_id = nil
            self.job_stage = nil
            UIManager:nextTick(function() self:pump() end)
        end)
    if self.running == nil then
        self.scheduler:mark(id, "failed", true)
    end
end

function BookImagine:onWorkerStatus(id, st)
    self.job_stage = st.stage
    if st.stage == "image" then
        self.scheduler:mark(id, st.kind, true)
        if self.late_scene == id then
            UIManager:show(Notification:new{text = _("Scene image ready")})
            self.late_scene = nil
        end
    elseif st.stage == "bible" then
        self.bible = st.bible
        bi_index.save_json(self.dir .. "/bible.json", self.bible)
    elseif st.stage == "error" then
        self.scheduler:mark(id, "failed", true)
        logger.warn("BookImagine: worker error", st.where, st.status, st.message)
    elseif st.stage == "done" then
        if self.job_started then
            self.index.gen_times = bi_speed.push_sample(self.index.gen_times or {}, os.time() - self.job_started, 10)
            bi_index.save_json(self.dir .. "/index.json", self.index)
        end
    else
        logger.dbg("BookImagine: worker stage", st.stage)
    end
end

function BookImagine:onCloseDocument()
    if self.running then
        self.running.cancel()
        self.running = nil
    end
end

function BookImagine:cancelJob()
    if self.running then
        self.running.cancel()
        self.running = nil
        self.job_scene_id = nil
        self.job_stage = nil
    end
end

-- Scene containing the current page, or nil.
function BookImagine:currentScene()
    if not self.scenes then return nil end
    local _, s = bi_planner.scene_at(self.scenes, self.prev_page or 1)
    return s
end

-- Delete a scene's images and generate it again with a new seed.
function BookImagine:regenerateScene(s)
    if self.job_scene_id == s.id then
        self:cancelJob()
    end
    bi_index.remove_scene(self.dir, s.id)
    local rec = self.index.scenes[s.id] or {}
    rec.seed = math.random(1, 2147483646)
    rec.shown = nil
    self.index.scenes[s.id] = rec
    bi_index.save_json(self.dir .. "/index.json", self.index)
    for _, field in ipairs({"preview", "full", "shown", "failed"}) do
        self.scheduler:mark(s.id, field, false)
    end
    self:pump(true)
end

-- Delete all images of this book; the story bible is kept.
function BookImagine:clearCache()
    self:cancelJob()
    for _, s in ipairs(self.scenes or {}) do
        bi_index.remove_scene(self.dir, s.id)
    end
    self.index.scenes = {}
    bi_index.save_json(self.dir .. "/index.json", self.index)
    self.last_scene = nil
    self:buildPlan()
end

function BookImagine:saveBible(bible)
    self.bible = bible
    bi_index.save_json(self.dir .. "/bible.json", self.bible)
end

function BookImagine:resetBible()
    self:saveBible(bi_bible.new(math.random(1, 2147483646)))
end

-- {bytes, images} for this book's scenes.
function BookImagine:cacheStats()
    local ids = {}
    for _, s in ipairs(self.scenes or {}) do
        ids[#ids + 1] = s.id
    end
    return bi_index.cache_stats(self.dir, ids)
end

-- Blocking check of the server (short timeouts). Returns {ok = true, models = ids} or {ok = false, message = text}.
function BookImagine:checkServer()
    local url = self.settings.server_url
    local code, body = bi_transport.get_json(url .. "/health", 5)
    if code ~= 200 then
        return {ok = false, message = code and ("HTTP " .. tostring(code)) or tostring(body)}
    end
    local mcode, mbody = bi_transport.get_json(url .. "/v1/models", 5)
    local models = mcode == 200 and bi_status.parse_models(mbody) or nil
    return {ok = true, models = models or {}}
end

-- Multi-line status for the Status dialog; server is nil or a checkServer() result.
function BookImagine:statusText(server)
    local total, ready, shown = 0, 0, 0
    for _, s in ipairs(self.scenes or {}) do
        total = total + 1
        local st = self.scheduler and self.scheduler:get(s.id)
        if st and (st.preview or st.full) then
            ready = ready + 1
        end
        if st and st.shown then
            shown = shown + 1
        end
    end
    local job = self.job_scene_id and self.scenes_by_id[self.job_scene_id]
    return bi_status.render{
        auto = self.settings.auto,
        placement = self.settings.placement,
        k = self.k_effective or self.settings.k,
        k_auto = self.settings.k_auto,
        sec_per_page = self.speed and self.speed:sec_per_page(),
        scenes_total = total,
        scenes_ready = ready,
        scenes_shown = shown,
        job_ordinal = job and job.ordinal,
        job_stage = self.job_stage,
        cache_bytes = self:cacheStats().bytes,
        server = server,
        chat_model = self.settings.chat_model,
        image_model = self.settings.image_model,
    }
end

function BookImagine:addToMainMenu(menu_items)
    menu_items.book_imagine = {
        text = _("Book Imagine"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Automatic scene images"),
                checked_func = function()
                    return self.settings.auto
                end,
                callback = function()
                    self:setSetting("auto", not self.settings.auto)
                end,
            },
            {
                text = _("Placement: show before the scene (preview)"),
                checked_func = function()
                    return self.settings.placement == "preview"
                end,
                callback = function()
                    self:setSetting("placement", "preview", true)
                end,
            },
            {
                text = _("Placement: show after the scene (recap)"),
                checked_func = function()
                    return self.settings.placement == "recap"
                end,
                callback = function()
                    self:setSetting("placement", "recap", true)
                end,
            },
            {
                text = _("View last scene"),
                enabled_func = function()
                    return self.last_scene ~= nil
                end,
                callback = function()
                    local paths = bi_index.paths(self.dir, self.last_scene)
                    self:showScene(self.last_scene,
                        bi_index.file_exists(paths.full) and "full" or "preview")
                end,
            },
            {
                text = _("Generate scene now"),
                callback = function()
                    self:pump(true)
                end,
            },
        },
    }
end

return BookImagine
