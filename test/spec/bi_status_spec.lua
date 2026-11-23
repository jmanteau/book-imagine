local M = require("bi_status")
local T = require("testlib")

T.test("format_bytes: bytes", function()
    T.eq(M.format_bytes(0), "0 B")
    T.eq(M.format_bytes(512), "512 B")
end)

T.test("format_bytes: KB and MB", function()
    T.eq(M.format_bytes(1536), "1.5 KB")
    T.eq(M.format_bytes(13002342), "12.4 MB")
end)

T.test("parse_models: ok", function()
    local ids = M.parse_models('{"data":[{"id":"a","loaded":true},{"id":"b"}]}')
    T.eq(ids, {"a", "b"})
end)

T.test("parse_models: bad JSON", function()
    T.eq(M.parse_models("oops"), nil)
end)

T.test("parse_models: missing data", function()
    T.eq(M.parse_models('{"models":[]}'), nil)
    T.eq(M.parse_models('"str"'), nil)
end)

T.test("render: full info, server ok, chat found, image missing", function()
    local out = M.render({
        auto = true,
        placement = "preview",
        k = 12,
        k_auto = true,
        sec_per_page = 3.4,
        scenes_total = 20,
        scenes_ready = 3,
        scenes_shown = 1,
        job_ordinal = 4,
        job_stage = "drawing",
        cache_bytes = 1536,
        server = { ok = true, models = { "q", "other" } },
        chat_model = "q",
        image_model = "m",
    })
    T.eq(out, table.concat({
        "Automatic: on",
        "Placement: preview",
        "Scenes ahead: 12 pages (auto)",
        "Reading speed: 3 s/page",
        "Scenes: 3 of 20 ready, 1 shown",
        "Job: scene 4, drawing",
        "Cache: 1.5 KB",
        "Server: ok, 2 models",
        "Chat model: q (found)",
        "Image model: m (missing)",
    }, "\n"))
end)

T.test("render: server nil, job idle, sec_per_page nil", function()
    local out = M.render({
        auto = false,
        placement = "margin",
        k = 5,
        k_auto = false,
        sec_per_page = nil,
        scenes_total = 10,
        scenes_ready = 0,
        scenes_shown = 0,
        job_ordinal = nil,
        job_stage = nil,
        cache_bytes = 0,
        server = nil,
        chat_model = "c",
        image_model = "i",
    })
    T.ok(string.find(out, "Automatic: off", 1, true))
    T.ok(string.find(out, "Scenes ahead: 5 pages (fixed)", 1, true))
    T.ok(string.find(out, "Reading speed: unknown", 1, true))
    T.ok(string.find(out, "Scenes: 0 of 10 ready, 0 shown", 1, true))
    T.ok(string.find(out, "Job: idle", 1, true))
    T.ok(string.find(out, "Cache: 0 B", 1, true))
    T.ok(string.find(out, "Server: not checked", 1, true))
end)

T.test("render: server unreachable", function()
    local out = M.render({
        auto = true,
        placement = "preview",
        k = 3,
        k_auto = true,
        sec_per_page = 2,
        scenes_total = 1,
        scenes_ready = 1,
        scenes_shown = 1,
        job_ordinal = 1,
        job_stage = nil,
        cache_bytes = 2048,
        server = { ok = false, message = "timeout" },
        chat_model = "c",
        image_model = "i",
    })
    T.ok(string.find(out, "Server: unreachable (timeout)", 1, true))
    T.ok(string.find(out, "Job: scene 1, starting", 1, true))
    T.ok(string.find(out, "Cache: 2.0 KB", 1, true))
end)
