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

-- Size of a file in bytes, 0 when it does not exist.
function M.file_size(path)
    local f = io.open(path, "rb")
    if not f then
        return 0
    end
    local size = f:seek("end")
    f:close()
    return size or 0
end

-- Disk use of the given scenes: bytes of preview + full + meta files, and how many scenes have an image.
function M.cache_stats(dir, scene_ids)
    local bytes = 0
    local images = 0
    for _, id in ipairs(scene_ids) do
        local p = M.paths(dir, id)
        bytes = bytes + M.file_size(p.preview) + M.file_size(p.full) + M.file_size(p.meta)
        if M.file_exists(p.preview) or M.file_exists(p.full) then
            images = images + 1
        end
    end
    return {bytes = bytes, images = images}
end

-- Delete every cached file of one scene; missing files are ignored.
function M.remove_scene(dir, id)
    local p = M.paths(dir, id)
    os.remove(p.preview)
    os.remove(p.full)
    os.remove(p.meta)
    os.remove(p.status)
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
