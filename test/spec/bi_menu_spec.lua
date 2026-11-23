-- glue specs load KOReader modules as stubs; gettext must return plain strings
package.preload["gettext"] = function() return function(s) return s end end
require("kostubs")
local T = require("testlib")

local M = require("bi_menu")

local calls = {}
local plugin = { settings = { auto = true, placement = "preview", quality = "full", style = "none" }, scenes = {} }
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
