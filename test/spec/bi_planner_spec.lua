local T = require("testlib")
local Pl = require("bi_planner")

local function triples(ranges)
    local out = {}
    for _, r in ipairs(ranges) do
        out[#out + 1] = { r.first, r.last, r.chapter }
    end
    return out
end

T.test("no chapter starts: even split of the whole book", function()
    T.eq(triples(Pl.split_ranges({}, 30, 12, 5)),
        { { 1, 10, 1 }, { 11, 20, 1 }, { 21, 30, 1 } })
end)

T.test("short first chapter merged into the next", function()
    T.eq(triples(Pl.split_ranges({ 1, 5, 40 }, 60, 12, 5)),
        { { 1, 10, 1 }, { 11, 20, 1 }, { 21, 30, 1 }, { 31, 39, 1 },
          { 40, 50, 2 }, { 51, 60, 2 } })
end)

T.test("trailing short chapter extends the previous range", function()
    T.eq(triples(Pl.split_ranges({ 1, 58 }, 60, 12, 5)),
        { { 1, 12, 1 }, { 13, 24, 1 }, { 25, 36, 1 }, { 37, 48, 1 }, { 49, 60, 1 } })
end)

T.test("duplicates and out-of-range starts are dropped, 1 inserted", function()
    T.eq(triples(Pl.split_ranges({ 3, 3, 70 }, 60, 12, 5)),
        { { 1, 12, 1 }, { 13, 24, 1 }, { 25, 36, 1 }, { 37, 48, 1 }, { 49, 60, 1 } })
end)

T.test("odd lengths: first chunks get one extra page", function()
    T.eq(triples(Pl.split_ranges({ 1, 20, 25 }, 40, 12, 5)),
        { { 1, 10, 1 }, { 11, 19, 1 }, { 20, 24, 2 }, { 25, 32, 3 }, { 33, 40, 3 } })
end)

T.test("only short chapters: emitted alone", function()
    T.eq(triples(Pl.split_ranges({ 1, 2 }, 4, 12, 5)),
        { { 1, 4, 1 } })
end)

T.test("chapter index is the merged-range index, not the raw chapter", function()
    local r = Pl.split_ranges({ 1, 5, 40 }, 60, 12, 5)
    T.eq(r[1].chapter, 1)
    T.eq(r[4].chapter, 1)
    T.eq(r[5].chapter, 2)
    T.eq(r[6].chapter, 2)
end)

T.test("scene_at", function()
    local sc = { { first = 1, last = 10 }, { first = 11, last = 20 } }
    local i, s = Pl.scene_at(sc, 1)
    T.eq(i, 1)
    T.eq(s.last, 10)
    i, s = Pl.scene_at(sc, 15)
    T.eq(i, 2)
    T.eq(s.first, 11)
    T.eq(Pl.scene_at(sc, 21), nil)
    T.eq(Pl.scene_at({}, 1), nil)
end)
