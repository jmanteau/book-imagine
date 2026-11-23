-- glue specs load KOReader modules as stubs; gettext must return plain strings
package.preload["gettext"] = function() return function(s) return s end end
package.preload["ffi/util"] = function()
    return { template = function(s, ...)
        local a = {...}
        return (s:gsub("%%(%d)", function(i) return tostring(a[tonumber(i)]) end))
    end }
end
require("kostubs")
local T = require("testlib")

local M = require("bi_menu")

local calls = {}
local plugin = { settings = { auto = true, placement = "preview", quality = "full", style = "none", k = 12, k_auto = true, k_min = 5, k_max = 40, prefetch = 3 }, scenes = {} }
function plugin:setSetting(k, v, replan) self.settings[k] = v; calls[#calls + 1] = k end
function plugin:pump() calls[#calls + 1] = "pump" end
function plugin:currentScene() return nil end

local function texts(items)
    local out = {}
    for _, it in ipairs(items) do
        if it.text then out[#out + 1] = it.text end
    end
    return out
end

T.test("build returns actions then settings in order", function()
    local items = M.build(plugin)
    T.eq(texts(items), {
        "Generate scene now",
        "Cancel current job",
        "View last scene",
        "Scene gallery",
        "Regenerate this scene",
        "Automatic scene images",
        "Placement",
        "Image quality",
        "Art style",
    })
end)

T.test("every item has a callback or a sub_item_table", function()
    for _, it in ipairs(M.build(plugin)) do
        T.ok(it.callback ~= nil or it.sub_item_table ~= nil)
    end
end)

T.test("radio reflects and sets the setting", function()
    local r = M.radio(plugin, "placement", "recap", "x", true)
    T.eq(r.checked_func(), false)
    r.callback()
    T.eq(r.checked_func(), true)
    T.eq(plugin.settings.placement, "recap")
end)

T.test("Automatic scene images toggles auto off", function()
    local items = M.settings_items(plugin)
    T.eq(items[1].text, "Automatic scene images")
    T.eq(plugin.settings.auto, true)
    items[1].callback()
    T.eq(plugin.settings.auto, false)
end)

T.test("scenes_ahead_item label follows k_auto", function()
    local item = M.scenes_ahead_item(plugin)
    T.eq(item.text_func(), "Scenes ahead: automatic")
    plugin.settings.k_auto = false
    T.eq(item.text_func(), "Scenes ahead: 12")
    plugin.settings.k_auto = true
end)

T.test("scenes_ahead_item submenu toggles k_auto and gates fixed/range rows", function()
    local sub = M.scenes_ahead_item(plugin).sub_item_table
    T.eq(#sub, 3)
    T.eq(sub[1].checked_func(), true)
    T.eq(sub[2].enabled_func(), false)
    T.eq(sub[3].enabled_func(), true)
    sub[1].callback()
    T.eq(plugin.settings.k_auto, false)
    T.eq(sub[2].enabled_func(), true)
    T.eq(sub[3].enabled_func(), false)
    T.eq(sub[2].text_func(), "Fixed length: 12 pages")
end)

T.test("prefetch_item label reflects setting", function()
    T.eq(M.prefetch_item(plugin).text_func(), "Scenes to prepare ahead: 3")
end)

T.test("settings_items ends with scenes ahead and prefetch items", function()
    local items = M.settings_items(plugin)
    T.ok(items[#items].text_func ~= nil)
    T.ok(items[#items - 1].text_func ~= nil)
end)

T.test("custom style item checked only for non-default styles", function()
    local style_item
    for _, it in ipairs(M.settings_items(plugin)) do
        if it.text == "Art style" then style_item = it end
    end
    local custom = style_item.sub_item_table[#style_item.sub_item_table]
    T.eq(custom.text, "Custom…")
    T.eq(custom.checked_func(), false)
    plugin.settings.style = "pastel"
    T.eq(custom.checked_func(), true)
    plugin.settings.style = "noir"
end)
