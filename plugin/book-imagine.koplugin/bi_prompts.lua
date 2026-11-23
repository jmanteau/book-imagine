local bi_json = require("bi_json")
local bi_bible = require("bi_bible")

local M = {}

M.SYSTEM =
    "You are the art director of a book companion app. You receive a stretch of a book and the current story bible (known characters and places with their established looks). Pick the SINGLE scene or moment that best captures this stretch - not a list of everything that happens. Describe ONE image. Use the bible's looks for any character or place that appears. Add bible entries only for new, visually described characters or places, based strictly on the text. Do not invent details for events beyond the given text."

M.SCENE_SCHEMA = {
    type = "object",
    required = { "scene", "image_prompt", "present", "bible_updates" },
    properties = {
        scene = { type = "string" },
        image_prompt = {
            type = "string",
            description = "60-120 words: setting, time, light, palette, mood, subjects and positions, composition. No text in the image unless it is part of the scene.",
        },
        present = { type = "array", items = { type = "string" } },
        bible_updates = {
            type = "object",
            properties = {
                characters = { type = "object", additionalProperties = { type = "string" } },
                places = { type = "object", additionalProperties = { type = "string" } },
            },
        },
    },
}

M.NEGATIVE = "text, watermark, signature, extra limbs, deformed hands"

M.PRESETS = {
    none = "",
    eink = "black and white ink illustration, high contrast, bold shapes, cross-hatching, clean line art, no fine gradients, no small text",
    watercolor = "watercolor, muted palette, soft edges",
    noir = "film noir, chiaroscuro, deep shadows, monochrome",
}

M.QUALITY = {
    preview = { steps = 8, guidance_scale = 3.0 },
    fast = { steps = 25, guidance_scale = 3.0 },
    full = { steps = 50, guidance_scale = 3.0 },
}

function M.truncate(text, max_chars)
    if #text <= max_chars then
        return text
    end
    local head = math.floor(max_chars * 2 / 3)
    return string.sub(text, 1, head) .. "\n[...]\n" .. string.sub(text, -max_chars + head + 7)
end

function M.user_message(chapter_title, text, bible_text)
    local prefix = ""
    if type(chapter_title) == "string" and chapter_title ~= "" then
        prefix = "[chapter: " .. chapter_title .. "]\n\n"
    end
    local suffix = ""
    if type(bible_text) == "string" and bible_text ~= "" then
        suffix = "\n\n[story bible]\n" .. bible_text
    end
    return prefix .. text .. suffix
end

function M.chat_request(model, system, user, opts)
    opts = opts or {}
    return {
        model = model,
        messages = {
            { role = "system", content = system },
            { role = "user", content = user },
        },
        response_format = {
            type = "json_schema",
            json_schema = { name = "scene", schema = M.SCENE_SCHEMA },
        },
        max_tokens = opts.max_tokens or 768,
        temperature = opts.temperature or 0.7,
        chat_template_kwargs = { enable_thinking = false },
    }
end

local function strip_fences(content)
    local s = content
    s = string.gsub(s, "^%s*```[Jj][Ss][Oo][Nn]%s*\n", "")
    s = string.gsub(s, "^%s*```%s*\n", "")
    s = string.gsub(s, "\n%s*```%s*$", "")
    return s
end

function M.parse_scene(content)
    if type(content) ~= "string" then
        return nil
    end
    local ok, scene = pcall(bi_json.decode, strip_fences(content))
    if not ok or type(scene) ~= "table" then
        return nil
    end
    if type(scene.scene) ~= "string" or scene.scene == "" then
        return nil
    end
    if type(scene.image_prompt) ~= "string" or scene.image_prompt == "" then
        return nil
    end
    if type(scene.present) ~= "table" then
        scene.present = {}
    end
    if type(scene.bible_updates) ~= "table" then
        scene.bible_updates = {}
    end
    return scene
end

function M.image_prompt(scene, bible, style)
    local out = scene.image_prompt .. bi_bible.looks(bible, scene.present or {})
    if style ~= nil and style ~= "" then
        out = out .. ", " .. style
    end
    return out
end

function M.image_request(model, prompt, size, opts)
    return {
        model = model,
        prompt = prompt,
        size = size,
        steps = opts.steps,
        guidance_scale = opts.guidance_scale,
        seed = opts.seed,
        negative_prompt = opts.negative_prompt or M.NEGATIVE,
    }
end

return M
