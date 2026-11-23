local http = require("socket.http")
local ltn12 = require("ltn12")
local socketutil = require("socketutil")
local bi_json = require("bi_json")

local M = {}

-- Sends one HTTP request with a JSON body (or none) and returns status_code, body_string.
function M.request(method, url, tbl, timeout_s)
    local body
    if tbl ~= nil then
        body = bi_json.encode(tbl)
    end
    socketutil:set_timeout(30, timeout_s or 60)
    local sink = {}
    local ok, code, err = pcall(function()
        local r, e = http.request{
            url = url,
            method = method,
            headers = {
                ["Content-Type"] = "application/json",
                ["Content-Length"] = tostring(body and #body or 0),
            },
            source = body and ltn12.source.string(body) or nil,
            sink = ltn12.sink.table(sink),
        }
        return r, e
    end)
    socketutil:reset_timeout()
    if not ok or code == nil then
        return nil, tostring(code or err)
    end
    return code, table.concat(sink)
end

function M.post_json(url, tbl, timeout_s) return M.request("POST", url, tbl, timeout_s) end
function M.get_json(url, timeout_s) return M.request("GET", url, nil, timeout_s) end

return M
