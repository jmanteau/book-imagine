local M = {}

M.TARGET_AREA = 1024 * 1360

local MIN_SIDE = 256
local PREVIEW_LONG = 512

function M.round16(x)
    return math.max(16, math.floor(x / 16 + 0.5) * 16)
end

function M.full_size(w, h)
    local scale = math.sqrt(M.TARGET_AREA / (w * h))
    local W = M.round16(w * scale)
    local H = M.round16(h * scale)
    if W < MIN_SIDE then W = MIN_SIDE end
    if H < MIN_SIDE then H = MIN_SIDE end
    return W, H
end

function M.preview_size(w, h)
    if h >= w then
        return M.round16(math.max(MIN_SIDE, w * PREVIEW_LONG / h)), PREVIEW_LONG
    end
    return PREVIEW_LONG, M.round16(math.max(MIN_SIDE, h * PREVIEW_LONG / w))
end

function M.to_string(W, H)
    return string.format("%dx%d", W, H)
end

return M
