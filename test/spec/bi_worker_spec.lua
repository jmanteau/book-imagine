local T = require("testlib")
local W = require("bi_worker")
local B = require("bi_bible")
local P = require("bi_prompts")

local CHAT_OK =
    '{"choices":[{"message":{"content":"{\\"scene\\":\\"S\\",\\"image_prompt\\":\\"A hall\\",\\"present\\":[\\"Darcy\\"],\\"bible_updates\\":{\\"characters\\":{\\"Darcy\\":\\"tall\\"}}}"}}]}'
local IMAGES_OK = '{"data":[{"b64_json":"UE5HREFUQQ=="}]}'

local function make_deps(chat_responses, models_body)
    local d = { stages = {}, files = {}, posts = {}, chat = chat_responses }
    d.models_body = models_body or '{"data":[{"id":"moss","loaded":false}]}'
    function d.emit(t)
        d.stages[#d.stages + 1] = t
    end
    function d.write_file(path, bytes)
        d.files[path] = bytes
        return true
    end
    function d.now()
        return 1
    end
    function d.post_json(url, tbl, timeout)
        d.posts[#d.posts + 1] = { url = url, body = tbl, timeout = timeout }
        if url:find("chat") then
            local r = d.chat[#d.chat + 1] or d.chat[#d.chat]
            return r.status, r.body
        elseif url:find("load%-model") then
            return 200, "{}"
        end
        return 200, IMAGES_OK
    end
    function d.get_json(url, timeout)
        d.last_get = { url = url, timeout = timeout }
        return 200, d.models_body
    end
    return d
end

local function job_overrides()
    return {
        server_url = "http://s",
        chat_model = "q",
        image_model = "moss",
        system = "sys",
        user = "u",
        scene_id = "x",
        ordinal = 1,
        bible = B.new(1),
        style = "",
        seed = 3,
        size_full = "1024x1360",
        size_preview = "384x512",
        quality = P.QUALITY.full,
        kinds = { "preview", "full" },
        paths = { full = "/c/x.png", preview = "/c/x.preview.png", meta = "/c/x.meta.json" },
    }
end

local function stage_names(deps)
    local out = {}
    for i, t in ipairs(deps.stages) do
        out[i] = t.stage
    end
    return out
end

T.test("happy path: preview + full, model loaded via POST", function()
    local deps = make_deps({ { status = 200, body = CHAT_OK } })
    local job = job_overrides()
    T.eq(W.run_job(job, deps), true)
    T.eq(stage_names(deps), { "summarize", "bible", "model", "preview", "image", "full", "image", "done" })
    T.eq(deps.files["/c/x.png"], "PNGDATA")
    T.eq(deps.files["/c/x.preview.png"], "PNGDATA")
    local load_post, img_post
    for _, p in ipairs(deps.posts) do
        if p.url:find("load%-model") then
            load_post = p
        elseif p.url:find("images") then
            img_post = p
        end
    end
    T.ok(load_post ~= nil)
    T.eq(load_post.body.model, "moss")
    T.eq(img_post.body.prompt, "A hall, Darcy: tall")
    T.eq(img_post.body.size, "1024x1360")
    T.eq(img_post.body.steps, 50)
    T.eq(img_post.body.seed, 3)
    -- preview request used preview size and quality
    for _, p in ipairs(deps.posts) do
        if p.url:find("images") and p.body.size == "384x512" then
            T.eq(p.body.steps, 8)
            return
        end
    end
    T.ok(false, "no preview image request found")
end)

T.test("chat 500: returns false with summarize error emit", function()
    local deps = make_deps({ { status = 500, body = "boom" } })
    T.eq(W.run_job(job_overrides(), deps), false)
    local last = deps.stages[#deps.stages]
    T.eq(last.stage, "error")
    T.eq(last.where, "summarize")
    T.eq(last.status, 500)
end)

T.test("unparseable chat content: one retry at temperature 0.3, then fallback scene", function()
    local plain = '{"choices":[{"message":{"content":"just words"}}]}'
    local deps = make_deps({ { status = 200, body = plain }, { status = 200, body = plain } })
    local job = job_overrides()
    T.eq(W.run_job(job, deps), true)
    local chat_posts = {}
    for _, p in ipairs(deps.posts) do
        if p.url:find("chat") then
            chat_posts[#chat_posts + 1] = p
        end
    end
    T.eq(#chat_posts, 2)
    T.eq(chat_posts[2].body.temperature, 0.3)
    T.ok(chat_posts[1].body.temperature ~= 0.3)
    local img_post
    for _, p in ipairs(deps.posts) do
        if p.url:find("images") then
            img_post = p
            break
        end
    end
    T.ok(img_post.body.prompt:find("^just words") == 1)
    local meta = require("bi_json").decode(deps.files["/c/x.meta.json"])
    T.eq(meta.scene, "")
end)

T.test("model already loaded: no load-model POST", function()
    local deps = make_deps({ { status = 200, body = CHAT_OK } }, '{"data":[{"id":"moss","loaded":true}]}')
    T.eq(W.run_job(job_overrides(), deps), true)
    for _, p in ipairs(deps.posts) do
        T.ok(p.url:find("load%-model") == nil, "unexpected load-model post: " .. p.url)
    end
end)

T.test("ensure_model: missing model triggers load, bad status reported", function()
    local loaded = make_deps({ { status = 200, body = CHAT_OK } }, '{"data":[{"id":"other","loaded":true}]}')
    T.eq(W.ensure_model("http://s", "moss", loaded), true)
    local d2 = make_deps({}, nil)
    d2.post_json = function()
        return 503, "nope"
    end
    local ok, err = W.ensure_model("http://s", "moss", d2)
    T.eq(ok, nil)
    T.ok(err:find("load%-model failed: 503") ~= nil)
end)
