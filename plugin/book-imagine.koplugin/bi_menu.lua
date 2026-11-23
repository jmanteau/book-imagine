local _ = require("gettext")
local T_ = require("ffi/util").template
local UIManager = require("ui/uimanager")
local InputDialog = require("ui/widget/inputdialog")
local SpinWidget = require("ui/widget/spinwidget")
local DoubleSpinWidget = require("ui/widget/doublespinwidget")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local TextViewer = require("ui/widget/textviewer")
local bi_bible = require("bi_bible")
local bi_gallery = require("bi_gallery")
local bi_index = require("bi_index")
local bi_json = require("bi_json")
local bi_prompts = require("bi_prompts")
local bi_status = require("bi_status")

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

-- Free-text prompt via an InputDialog; on_save receives the entered text.
function M.ask_text(title, value, on_save)
    local dialog
    dialog = InputDialog:new{
        title = title,
        input = value or "",
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                on_save(text)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- Show "Checking…", then run fn on the next tick (fn may block for a few seconds).
function M.after_message(text, fn)
    local msg = InfoMessage:new{ text = text }
    UIManager:show(msg)
    UIManager:forceRePaint()
    UIManager:nextTick(function()
        UIManager:close(msg)
        fn()
    end)
end

function M.status_item(plugin)
    return {
        text = _("Status"),
        callback = function()
            M.after_message(_("Checking server…"), function()
                UIManager:show(TextViewer:new{
                    title = _("Book Imagine status"),
                    text = plugin:statusText(plugin:checkServer()),
                })
            end)
        end,
    }
end

function M.server_item(plugin)
    return {
        text = _("Server"),
        sub_item_table = {
            {
                text_func = function() return T_(_("Server URL: %1"), plugin.settings.server_url) end,
                callback = function()
                    M.ask_text(_("Server URL"), plugin.settings.server_url,
                        function(t) plugin:setSetting("server_url", t) end)
                end,
            },
            {
                text_func = function() return T_(_("Chat model: %1"), plugin.settings.chat_model) end,
                callback = function()
                    M.ask_text(_("Chat model"), plugin.settings.chat_model,
                        function(t) plugin:setSetting("chat_model", t) end)
                end,
            },
            {
                text_func = function() return T_(_("Image model: %1"), plugin.settings.image_model) end,
                callback = function()
                    M.ask_text(_("Image model"), plugin.settings.image_model,
                        function(t) plugin:setSetting("image_model", t) end)
                end,
            },
            {
                text = _("Test connection"),
                callback = function()
                    M.after_message(_("Checking server…"), function()
                        local r = plugin:checkServer()
                        UIManager:show(InfoMessage:new{ text = r.ok and
                            T_(_("Server OK. Models:\n%1"), table.concat(r.models, "\n")) or
                            T_(_("Server unreachable: %1"), r.message) })
                    end)
                end,
            },
        },
    }
end

function M.bible_item(plugin)
    return {
        text = _("Story bible"),
        sub_item_table = {
            {
                text = _("View"),
                callback = function()
                    local text = bi_bible.render(plugin.bible, {}, 100000)
                    if text == "" then text = _("The story bible is empty.") end
                    UIManager:show(TextViewer:new{ title = _("Story bible"), text = text })
                end,
            },
            {
                text = _("Edit…"),
                callback = function()
                    M.ask_text(_("Story bible (JSON)"), bi_json.encode(plugin.bible), function(t)
                        local ok, v = pcall(bi_json.decode, t)
                        if ok and type(v) == "table" then
                            plugin:saveBible(v)
                        else
                            UIManager:show(InfoMessage:new{ text = _("Invalid JSON, story bible not changed.") })
                        end
                    end)
                end,
            },
            {
                text = _("Reset…"),
                callback = function()
                    UIManager:show(ConfirmBox:new{
                        text = _("Forget all characters and places of this book?"),
                        ok_text = _("Reset"),
                        ok_callback = function() plugin:resetBible() end,
                    })
                end,
            },
        },
    }
end

function M.cache_item(plugin)
    return {
        text = _("Cache"),
        sub_item_table = {
            {
                text_func = function()
                    local st = plugin:cacheStats()
                    return T_(_("%1 in %2 scenes"), bi_status.format_bytes(st.bytes), st.images)
                end,
                callback = function() end,
                keep_menu_open = true,
            },
            {
                text = _("Clear cache for this book…"),
                callback = function()
                    UIManager:show(ConfirmBox:new{
                        text = _("Delete all generated images of this book?"),
                        ok_text = _("Delete"),
                        ok_callback = function() plugin:clearCache() end,
                    })
                end,
            },
        },
    }
end

local CUSTOM_STYLE_VALUES = { none = true, eink = true, watercolor = true, noir = true }

function M.scenes_ahead_item(plugin)
    return {
        text_func = function()
            return T_("Scenes ahead: %1", plugin.settings.k_auto and "automatic" or tostring(plugin.settings.k))
        end,
        sub_item_table = {
            {
                text = _("Automatic (from reading speed)"),
                checked_func = function() return plugin.settings.k_auto end,
                callback = function() plugin:setSetting("k_auto", not plugin.settings.k_auto, true) end,
                keep_menu_open = true,
            },
            {
                text_func = function() return T_("Fixed length: %1 pages", plugin.settings.k) end,
                enabled_func = function() return not plugin.settings.k_auto end,
                callback = function()
                    UIManager:show(SpinWidget:new{
                        title_text = _("Pages per scene"),
                        value = plugin.settings.k,
                        value_min = 2,
                        value_max = 100,
                        default_value = 12,
                        callback = function(spin) plugin:setSetting("k", spin.value, true) end,
                    })
                end,
            },
            {
                text_func = function()
                    return T_("Automatic range: %1–%2 pages", plugin.settings.k_min, plugin.settings.k_max)
                end,
                enabled_func = function() return plugin.settings.k_auto end,
                callback = function()
                    UIManager:show(DoubleSpinWidget:new{
                        title_text = _("Pages per scene"),
                        left_text = _("Min"),
                        right_text = _("Max"),
                        left_value = plugin.settings.k_min,
                        left_min = 2,
                        left_max = 100,
                        right_value = plugin.settings.k_max,
                        right_min = 2,
                        right_max = 200,
                        callback = function(lo, hi)
                            if lo > hi then lo, hi = hi, lo end
                            plugin:setSetting("k_min", lo)
                            plugin:setSetting("k_max", hi, true)
                        end,
                    })
                end,
            },
        },
    }
end

function M.prefetch_item(plugin)
    return {
        text_func = function() return T_("Scenes to prepare ahead: %1", plugin.settings.prefetch) end,
        callback = function()
            UIManager:show(SpinWidget:new{
                title_text = _("Scenes to prepare ahead"),
                value = plugin.settings.prefetch,
                value_min = 1,
                value_max = 10,
                default_value = 3,
                callback = function(spin) plugin:setSetting("prefetch", spin.value, true) end,
            })
        end,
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
                {
                    text = _("Custom…"),
                    checked_func = function()
                        return not CUSTOM_STYLE_VALUES[plugin.settings.style]
                    end,
                    callback = function()
                        M.ask_text(_("Art style (free text)"), plugin.settings.style,
                            function(t) plugin:setSetting("style", t) end)
                    end,
                    keep_menu_open = true,
                },
            },
        },
        M.scenes_ahead_item(plugin),
        M.prefetch_item(plugin),
    }
end

-- Full sub_item_table of the Book Imagine menu.
function M.build(plugin)
    local items = { M.status_item(plugin) }
    for _, it in ipairs(M.action_items(plugin)) do items[#items + 1] = it end
    items[#items].separator = true
    local settings = M.settings_items(plugin)
    settings[#settings].separator = true
    for _, it in ipairs(settings) do items[#items + 1] = it end
    items[#items + 1] = M.server_item(plugin)
    items[#items + 1] = M.bible_item(plugin)
    items[#items + 1] = M.cache_item(plugin)
    return items
end

return M
