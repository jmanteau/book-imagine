local _ = require("gettext")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Notification = require("ui/widget/notification")
local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local bi_bible = require("bi_bible")
local bi_document = require("bi_document")
local bi_hash = require("bi_hash")
local bi_index = require("bi_index")
local bi_planner = require("bi_planner")
local bi_prompts = require("bi_prompts")
local bi_scheduler = require("bi_scheduler")
local bi_speed = require("bi_speed")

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
    local ranges = bi_planner.split_ranges(
        bi_document.chapter_starts(self.ui),
        bi_document.page_count(self.ui),
        self.settings.k, self.settings.k_min)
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

function BookImagine:addToMainMenu(menu_items)
    menu_items.book_imagine = {
        text = _("Book Imagine"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Automatic scene images"),
                checked_func = function()
                    return self.settings.auto
                end,
                callback = function()
                    self.settings.auto = not self.settings.auto
                    self:saveSettings()
                end,
            },
            {
                text = _("Placement: show before the scene (preview)"),
                checked_func = function()
                    return self.settings.placement == "preview"
                end,
                callback = function()
                    self.settings.placement = "preview"
                    self:saveSettings()
                    self:buildPlan()
                end,
            },
            {
                text = _("Placement: show after the scene (recap)"),
                checked_func = function()
                    return self.settings.placement == "recap"
                end,
                callback = function()
                    self.settings.placement = "recap"
                    self:saveSettings()
                    self:buildPlan()
                end,
            },
        },
    }
end

return BookImagine
