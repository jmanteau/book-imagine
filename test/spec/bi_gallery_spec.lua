-- glue specs load KOReader modules as stubs; gettext must return plain strings
package.preload["gettext"] = function() return function(s) return s end end
require("kostubs")
local T = require("testlib")

local M = require("bi_gallery")

local scenes = {
    { id = "a", ordinal = 1, first = 1, last = 10, chapter_title = "One" },
    { id = "b", ordinal = 2, first = 11, last = 20, chapter_title = "Two" },
    { id = "c", ordinal = 3, first = 21, last = 30 },
}

T.test("entries keeps only scenes with an image, full preferred over preview", function()
    local file_exists = function(p) return p == "/d/a.png" or p == "/d/b.preview.png" end
    local entries = M.entries(scenes, "/d", file_exists)
    T.eq(#entries, 2)
    T.eq(entries[1].kind, "full")
    T.eq(entries[1].text, "1. One")
    T.eq(entries[1].mandatory, "p. 1-10")
    T.eq(entries[2].kind, "preview")
    T.eq(entries[2].text, "2. Two")
    T.eq(entries[2].mandatory, "p. 11-20 (preview)")
end)

T.test("entries without any files is empty", function()
    local entries = M.entries(scenes, "/d", function() return false end)
    T.eq(#entries, 0)
end)

T.test("entries tolerates missing chapter_title", function()
    local entries = M.entries({ scenes[3] }, "/d", function(p) return p == "/d/c.png" end)
    T.eq(#entries, 1)
    T.eq(entries[1].text, "3. ")
    T.eq(entries[1].mandatory, "p. 21-30")
end)
