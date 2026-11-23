local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local Notification = require("ui/widget/notification")

local Screen = Device.screen

local SceneView = InputContainer:extend{
    image_file = nil,   -- path of the PNG to show
    is_preview = false, -- true when showing the low-resolution preview
    on_dismiss = nil,   -- optional function(self) called after closing
}

function SceneView:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
    self[1] = ImageWidget:new{
        file = self.image_file,
        width = self.dimen.w,
        height = self.dimen.h,
        scale_factor = 0,
        file_do_cache = false,
    }
end

function SceneView:close()
    UIManager:close(self, "full")
    if self.on_dismiss then
        self.on_dismiss(self)
    end
end

function SceneView:onTap()
    self:close()
    return true
end

function SceneView:onSwipe()
    self:close()
    return true
end

function SceneView:onHold()
    return true
end

function SceneView:onShow()
    if self.is_preview then
        UIManager:show(Notification:new{ text = "Preview image" })
    end
    return true
end

function SceneView:onCloseWidget()
    UIManager:setDirty(nil, "full")
end

return SceneView
