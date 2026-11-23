local M = require("bi_index")
local T = require("testlib")

local function scratch()
    local dir = os.tmpname()
    os.remove(dir)
    M.ensure_dir(dir)
    return dir
end

T.test("book_dir", function()
    T.eq(M.book_dir("/data", "abc123"), "/data/book-imagine/abc123")
end)

T.test("paths", function()
    local p = M.paths("/x", "id1")
    T.eq(p.full, "/x/id1.png")
    T.eq(p.preview, "/x/id1.preview.png")
    T.eq(p.meta, "/x/id1.meta.json")
    T.eq(p.status, "/x/id1.status.jsonl")
end)

T.test("write_file/read_file binary round trip", function()
    local dir = scratch()
    local p = dir .. "/bin"
    local bytes = "a\0b\1\255z"
    T.ok(M.write_file(p, bytes))
    T.eq(M.read_file(p), bytes)
    T.ok(not M.file_exists(p .. ".tmp"), "no .tmp left behind")
end)

T.test("read_file of missing file is nil", function()
    local dir = scratch()
    T.eq(M.read_file(dir .. "/nope"), nil)
end)

T.test("save_json/load_json round trip", function()
    local dir = scratch()
    local p = dir .. "/meta.json"
    local v = {scenes = {x = {shown = true}}}
    T.ok(M.save_json(p, v))
    T.eq(M.load_json(p), v)
end)

T.test("load_json of missing file returns {}", function()
    local dir = scratch()
    T.eq(M.load_json(dir .. "/missing.json"), {})
end)

T.test("load_json of non-JSON returns {}", function()
    local dir = scratch()
    local p = dir .. "/bad.json"
    M.write_file(p, "not json")
    T.eq(M.load_json(p), {})
end)

T.test("load_json of a JSON scalar returns {}", function()
    local dir = scratch()
    local p = dir .. "/scalar.json"
    M.write_file(p, "42")
    T.eq(M.load_json(p), {})
end)

T.test("file_exists", function()
    local dir = scratch()
    T.ok(not M.file_exists(dir .. "/nope"))
    M.write_file(dir .. "/yes", "x")
    T.ok(M.file_exists(dir .. "/yes"))
end)
