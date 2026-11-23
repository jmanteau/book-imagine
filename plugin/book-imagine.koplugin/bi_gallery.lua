local _ = require("gettext")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local bi_index = require("bi_index")

local M = {}

-- One entry per scene that has an image, in book order.
-- file_exists is a function(path) -> bool (bi_index.file_exists in production).
function M.entries(scenes, dir, file_exists)
    local out = {}
    for _, s in ipairs(scenes) do
        local p = bi_index.paths(dir, s.id)
        local kind
        if file_exists(p.full) then
            kind = "full"
        elseif file_exists(p.preview) then
            kind = "preview"
        end
        if kind then
            out[#out + 1] = {
                scene = s,
                kind = kind,
                text = string.format("%d. %s", s.ordinal, s.chapter_title or ""),
                mandatory = string.format("p. %d-%d", s.first, s.last)
                    .. (kind == "preview" and " (preview)" or ""),
            }
        end
    end
    return out
end

-- Show the gallery for a BookImagine plugin instance.
function M.show(plugin)
    local entries = M.entries(plugin.scenes or {}, plugin.dir, bi_index.file_exists)
    if #entries == 0 then
        UIManager:show(InfoMessage:new{ text = _("No scenes generated yet.") })
        return
    end
    local menu
    local items = {}
    for _, e in ipairs(entries) do
        items[#items + 1] = {
            text = e.text,
            mandatory = e.mandatory,
            callback = function() plugin:showScene(e.scene.id, e.kind, false) end,
            go_page = e.scene.first,
        }
    end
    menu = Menu:new{
        title = _("Scene gallery"),
        item_table = items,
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
    }
    -- hold an entry: close the gallery and jump to the scene's first page
    menu.onMenuHold = function(_, item)
        UIManager:close(menu)
        plugin.ui:handleEvent(Event:new("GotoPage", item.go_page))
        return true
    end
    UIManager:show(menu)
end

return M
