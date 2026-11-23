local _ = require("gettext")
local T_ = require("ffi/util").template
local UIManager = require("ui/uimanager")
local bi_gallery = require("bi_gallery")
local bi_index = require("bi_index")
local bi_prompts = require("bi_prompts")

local M = {}

-- Radio item: checked when plugin.settings[key] == value.
function M.radio(plugin, key, value, label, replan)
    return {
        text = label,
        checked_func = function() return plugin.settings[key] == value end,
        callback = function() plugin:setSetting(key, value, replan) end,
        keep_menu_open = true,
    }
end

function M.action_items(plugin)
    return {
        {
            text = _("Generate scene now"),
            callback = function() plugin:pump(true) end,
        },
        {
            text = _("Cancel current job"),
            enabled_func = function() return plugin.running ~= nil end,
            callback = function() plugin:cancelJob() end,
        },
        {
            text = _("View last scene"),
            enabled_func = function() return plugin.last_scene ~= nil end,
            callback = function()
                local paths = bi_index.paths(plugin.dir, plugin.last_scene)
                plugin:showScene(plugin.last_scene,
                    bi_index.file_exists(paths.full) and "full" or "preview")
            end,
        },
        {
            text = _("Scene gallery"),
            callback = function() bi_gallery.show(plugin) end,
        },
        {
            text = _("Regenerate this scene"),
            enabled_func = function() return plugin:currentScene() ~= nil end,
            callback = function()
                local s = plugin:currentScene()
                if s then plugin:regenerateScene(s) end
            end,
        },
    }
end

function M.settings_items(plugin)
    return {
        {
            text = _("Automatic scene images"),
            checked_func = function() return plugin.settings.auto end,
            callback = function() plugin:setSetting("auto", not plugin.settings.auto) end,
            keep_menu_open = true,
        },
        {
            text = _("Placement"),
            sub_item_table = {
                M.radio(plugin, "placement", "preview", _("Before the scene (preview)"), true),
                M.radio(plugin, "placement", "recap", _("After the scene (recap)"), true),
            },
        },
        {
            text = _("Image quality"),
            sub_item_table = {
                M.radio(plugin, "quality", "preview", _("Preview only (fastest)")),
                M.radio(plugin, "quality", "fast", _("Fast")),
                M.radio(plugin, "quality", "full", _("Full")),
            },
        },
        {
            text = _("Art style"),
            sub_item_table = {
                M.radio(plugin, "style", "none", _("None")),
                M.radio(plugin, "style", "eink", _("E-ink (high contrast)")),
                M.radio(plugin, "style", "watercolor", _("Watercolor")),
                M.radio(plugin, "style", "noir", _("Film noir")),
            },
        },
    }
end

-- Full sub_item_table of the Book Imagine menu.
function M.build(plugin)
    local items = {}
    for _, it in ipairs(M.action_items(plugin)) do items[#items + 1] = it end
    items[#items].separator = true
    for _, it in ipairs(M.settings_items(plugin)) do items[#items + 1] = it end
    return items
end

return M
