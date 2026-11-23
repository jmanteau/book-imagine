local bi_json = require("bi_json")
local bi_base64 = require("bi_base64")
local bi_bible = require("bi_bible")
local bi_prompts = require("bi_prompts")

local M = {}

-- Decode a server body; nil on bad JSON (reported by callers as status "bad-json").
local function decode_body(body)
    local ok, tbl = pcall(bi_json.decode, body)
    if not ok or type(tbl) ~= "table" then
        return nil
    end
    return tbl
end

local function copy_opts(src)
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

function M.ensure_model(server_url, model, deps)
    local status, body = deps.get_json(server_url .. "/v1/models", 30)
    if status ~= 200 then
        return nil, "list-models failed: " .. status
    end
    local decoded = decode_body(body)
    if not decoded then
        return nil, "list-models bad-json"
    end
    local loaded
    for _, entry in ipairs(decoded.data or {}) do
        if entry.id == model then
            loaded = entry.loaded
            break
        end
    end
    if loaded == true then
        return true
    end
    local lstatus = deps.post_json(server_url .. "/v1/load-model", { model = model }, 300)
    if lstatus == 200 then
        return true
    end
    return nil, "load-model failed: " .. lstatus
end

local function chat_content(decoded)
    local choice = decoded.choices and decoded.choices[1]
    local msg = choice and choice.message
    if type(msg) == "table" then
        return msg.content
    end
    return nil
end

function M.run_job(job, deps)
    deps.emit({ stage = "summarize" })
    local status, body = deps.post_json(
        job.server_url .. "/v1/chat/completions",
        bi_prompts.chat_request(job.chat_model, job.system, job.user), 600)
    local decoded
    if status == 200 then
        decoded = decode_body(body)
    end
    local scene
    if decoded then
        scene = bi_prompts.parse_scene(chat_content(decoded))
    end
    if scene == nil then
        -- one retry with a cooler temperature; a hard failure is not retried
        if decoded then
            status, body = deps.post_json(
                job.server_url .. "/v1/chat/completions",
                bi_prompts.chat_request(job.chat_model, job.system, job.user, { temperature = 0.3 }), 600)
            if status == 200 then
                decoded = decode_body(body)
            end
            if decoded then
                scene = bi_prompts.parse_scene(chat_content(decoded))
            end
        end
    end
    if scene == nil then
        if not decoded then
            local err_status = (status == 200) and "bad-json" or status
            deps.emit({ stage = "error", where = "summarize", status = err_status })
            return false
        end
        local content = chat_content(decoded)
        scene = { scene = "", image_prompt = tostring(content):sub(1, 800), present = {}, bible_updates = {} }
    end

    bi_bible.merge(job.bible, scene.bible_updates, job.ordinal)
    deps.emit({ stage = "bible", bible = job.bible })

    deps.emit({ stage = "model" })
    local ok, err = M.ensure_model(job.server_url, job.image_model, deps)
    if not ok then
        deps.emit({ stage = "error", where = "model", message = err })
        return false
    end

    local prompt = bi_prompts.image_prompt(scene, job.bible, job.style)

    for _, kind in ipairs(job.kinds) do
        deps.emit({ stage = kind })
        local options
        if kind == "preview" then
            options = copy_opts(bi_prompts.QUALITY.preview)
        else
            options = copy_opts(job.quality)
        end
        options.seed = job.seed
        local rstatus, rbody = deps.post_json(
            job.server_url .. "/v1/images/generations",
            bi_prompts.image_request(job.image_model, prompt,
                kind == "preview" and job.size_preview or job.size_full, options), 1800)
        if rstatus ~= 200 then
            deps.emit({ stage = "error", where = kind, status = rstatus })
            return false
        end
        local decoded_img = decode_body(rbody)
        if not decoded_img then
            deps.emit({ stage = "error", where = kind, status = "bad-json" })
            return false
        end
        local png = bi_base64.decode(decoded_img.data[1].b64_json)
        local path = kind == "preview" and job.paths.preview or job.paths.full
        deps.write_file(path, png)
        deps.emit({ stage = "image", kind = kind, path = path })
    end

    deps.write_file(job.paths.meta, bi_json.encode({
        scene_id = job.scene_id,
        scene = scene.scene,
        image_prompt = scene.image_prompt,
        final_prompt = prompt,
        seed = job.seed,
        size = job.size_full,
        style = job.style or "",
        chat_model = job.chat_model,
        image_model = job.image_model,
        created = deps.now(),
    }))
    deps.emit({ stage = "done" })
    return true
end

return M
