-- Stable 64-bit (two 32-bit lanes) string hash, rendered as 16 hex chars.
-- Pure arithmetic: no bit operators, works on Lua 5.1 / LuaJIT and 5.3+.
local M = {}

function M.hex16(s)
    local h1, h2 = 5381, 0
    for i = 1, #s do
        local b = s:byte(i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = (h2 * 31 + b) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end

return M
