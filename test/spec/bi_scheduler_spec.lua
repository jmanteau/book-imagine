local T = require("testlib")
local S = require("bi_scheduler")

local function scenes()
    return {
        { id = "a", first = 1, last = 10 },
        { id = "b", first = 11, last = 20 },
        { id = "c", first = 21, last = 30 },
        { id = "d", first = 31, last = 40 },
    }
end

T.test("preview, page 5: next_jobs spans b and c", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.eq(s:next_jobs(5), {
        { scene_id = "b", kind = "preview" },
        { scene_id = "b", kind = "full" },
        { scene_id = "c", kind = "preview" },
        { scene_id = "c", kind = "full" },
    })
end)

T.test("done scenes drop out of next_jobs", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "preview", true)
    s:mark("b", "full", true)
    T.eq(s:next_jobs(5), {
        { scene_id = "c", kind = "preview" },
        { scene_id = "c", kind = "full" },
    })
end)

T.test("failed scene is skipped", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "preview", true)
    s:mark("b", "full", true)
    s:mark("c", "failed", true)
    T.eq(s:next_jobs(5), {})
end)

T.test("on_page: late when nothing done", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.eq(s:on_page(10, 11), { scene_id = "b", late = true })
end)

T.test("on_page: preview image when preview done", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "preview", true)
    T.eq(s:on_page(10, 11), { scene_id = "b", image = "preview" })
end)

T.test("on_page: full image when full done", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "full", true)
    T.eq(s:on_page(10, 11), { scene_id = "b", image = "full" })
end)

T.test("on_page: nil once shown", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "full", true)
    s:mark("b", "shown", true)
    T.ok(s:on_page(10, 11) == nil)
end)

T.test("on_page: nil on backward turn", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.ok(s:on_page(12, 11) == nil)
end)

T.test("on_page: nil on jump", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.ok(s:on_page(5, 11) == nil)
end)

T.test("recap, page 5: next_jobs starts with a; on_page shows a", function()
    local r = S.new({ scenes = scenes(), prefetch = 2, placement = "recap" })
    T.eq(r:next_jobs(5)[1], { scene_id = "a", kind = "preview" })
    r:mark("a", "full", true)
    T.eq(r:on_page(10, 11), { scene_id = "a", image = "full" })
end)

T.test("past the last scene: no jobs", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.eq(s:next_jobs(35), {})
end)

T.test("keep_running: relevant and next, but not further", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.ok(s:keep_running("c", 5) == true)
    T.ok(s:keep_running("d", 5) == false)
end)

T.test("set_scenes with the same ids keeps marks", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    s:mark("b", "preview", true)
    s:set_scenes(scenes())
    T.eq(s:get("b").preview, true)
end)

T.test("mark with a bad field raises", function()
    local s = S.new({ scenes = scenes(), prefetch = 2 })
    T.raises(function() s:mark("a", "nope", true) end, "bad field")
end)
