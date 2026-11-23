-- bi_planner: chapter-aligned scene splitting.
-- Pure Lua (Lua 5.1 compatible), no KOReader dependencies.

local M = {}

-- Keep unique starts within [1, total_pages], sorted ascending,
-- and make sure the list starts with 1.
local function normalize_starts(chapter_starts, total_pages)
    local seen = {}
    local out = {}
    for _, s in ipairs(chapter_starts) do
        if s >= 1 and s <= total_pages and not seen[s] then
            seen[s] = true
            out[#out + 1] = s
        end
    end
    table.sort(out)
    if #out == 0 or out[1] ~= 1 then
        table.insert(out, 1, 1)
    end
    return out
end

-- Split each merged range of length L into n = ceil(L / k) chunks:
-- base = floor(L / n), the first L % n chunks get base + 1 pages.
local function split_range(m, k, chapter, ranges)
    local L = m.last - m.first + 1
    local n = math.ceil(L / k)
    local base = math.floor(L / n)
    local rem = L % n
    local pos = m.first
    for i = 1, n do
        local len = base + (i <= rem and 1 or 0)
        ranges[#ranges + 1] = { first = pos, last = pos + len - 1, chapter = chapter }
        pos = pos + len
    end
end

-- chapter_starts: list of 1-based page numbers where chapters begin
-- total_pages: total page count of the document
-- k: target scene length in pages
-- k_min: minimum merged-chapter length before a range is emitted
-- Returns a list of { first =, last =, chapter = } (1-based, inclusive pages).
function M.split_ranges(chapter_starts, total_pages, k, k_min)
    local starts = normalize_starts(chapter_starts, total_pages)

    -- Build raw chapter spans.
    local chapters = {}
    for i, s in ipairs(starts) do
        local last
        if i < #starts then
            last = starts[i + 1] - 1
        else
            last = total_pages
        end
        chapters[#chapters + 1] = { first = s, last = last }
    end

    -- Merge short chapters: accumulate until the current range is >= k_min pages.
    local merged = {}
    local cur = nil
    for _, ch in ipairs(chapters) do
        if cur == nil then
            cur = { first = ch.first, last = ch.last }
        else
            cur.last = ch.last
        end
        if cur.last - cur.first + 1 >= k_min then
            merged[#merged + 1] = cur
            cur = nil
        end
    end
    if cur ~= nil then
        if #merged > 0 then
            merged[#merged].last = cur.last
        else
            merged[#merged + 1] = cur
        end
    end

    local ranges = {}
    for ci, m in ipairs(merged) do
        split_range(m, k, ci, ranges)
    end
    return ranges
end

-- Index and scene whose page range [first, last] contains page, or nil.
function M.scene_at(scenes, page)
    for i, s in ipairs(scenes) do
        if s.first <= page and page <= s.last then
            return i, s
        end
    end
    return nil
end

return M
