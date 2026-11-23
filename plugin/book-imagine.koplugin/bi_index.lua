local J = require("bi_json")

local M = {}

function M.book_dir(data_dir, book_hash)
    return data_dir .. "/book-imagine/" .. book_hash
end

function M.paths(dir, scene_id)
    return {
        full = dir .. "/" .. scene_id .. ".png",
        preview = dir .. "/" .. scene_id .. ".preview.png",
        meta = dir .. "/" .. scene_id .. ".meta.json",
        status = dir .. "/" .. scene_id .. ".status.jsonl",
    }
end

function M.ensure_dir(path)
    os.execute('mkdir -p "' .. path .. '"')
    return true
end

function M.file_exists(path)
    local f = io.open(path, "rb")
    if not f then
        return false
    end
    f:close()
    return true
end

function M.write_file(path, bytes)
    local tmp = path .. ".tmp"
    local f, err = io.open(tmp, "wb")
    if not f then
        return nil, err
    end
    local ok, werr = f:write(bytes)
    f:close()
    if not ok then
        return nil, werr
    end
    local rok, rerr = os.rename(tmp, path)
    if not rok then
        return nil, rerr
    end
    return true
end

function M.read_file(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local data = f:read("a")
    f:close()
    return data
end

function M.load_json(path)
    local data = M.read_file(path)
    if not data then
        return {}
    end
    local ok, tbl = pcall(J.decode, data)
    if not ok or type(tbl) ~= "table" then
        return {}
    end
    return tbl
end

function M.save_json(path, tbl)
    return M.write_file(path, J.encode(tbl))
end

return M
