local bi_prompts = require("bi_prompts")

local M = {}

function M.is_rolling(ui)
    return ui.rolling ~= nil
end

function M.page_count(ui)
    return ui.document:getPageCount()
end

function M.current_page(ui)
    if M.is_rolling(ui) then
        return ui.document:getCurrentPage()
    end
    return ui.paging.current_page
end

function M.is_scroll_mode(ui)
    if M.is_rolling(ui) then
        return ui.view.view_mode == "scroll"
    end
    return ui.view.page_scroll == true
end

function M.chapter_starts(ui)
    if ui.toc == nil then
        return {}
    end
    local ok, ticks = pcall(function()
        return ui.toc:getTocTicksFlattened()
    end)
    if not ok or ticks == nil then
        return {}
    end
    return ticks
end

function M.chapter_title(ui, page)
    if ui.toc == nil then
        return ""
    end
    local ok, title = pcall(function()
        return ui.toc:getTocTitleByPage(page)
    end)
    if not ok or title == nil then
        return ""
    end
    return tostring(title)
end

function M.anchors(ui, first, last)
    if M.is_rolling(ui) then
        local doc = ui.document
        local a = doc:getPageXPointer(first)
        local b
        if last < M.page_count(ui) then
            b = doc:getPageXPointer(last + 1)
        else
            b = "end"
        end
        return a, b
    end
    return "p" .. first, "p" .. last
end

function M.anchor_to_page(ui, anchor)
    if anchor == "end" then
        return M.page_count(ui)
    end
    local n = tonumber(anchor:match("^p(%d+)$"))
    if n then
        return n
    end
    return ui.document:getPageFromXPointer(anchor)
end

local function page_text(doc, p)
    local ok, res = pcall(function()
        return doc:getPageText(p)
    end)
    if not ok or res == nil then
        return ""
    end
    if type(res) == "string" then
        return res
    end
    if type(res) == "table" then
        local lines = {}
        for _, line in ipairs(res) do
            local words = {}
            for _, w in ipairs(line) do
                if w.word ~= nil then
                    table.insert(words, w.word)
                end
            end
            table.insert(lines, table.concat(words, " "))
        end
        return table.concat(lines, "\n")
    end
    return ""
end

function M.range_text(ui, first, last, max_chars)
    local text
    if M.is_rolling(ui) then
        local doc = ui.document
        local pc = M.page_count(ui)
        local ok, res = pcall(function()
            local a = doc:getPageXPointer(first)
            local b
            if last < pc then
                b = doc:getPageXPointer(last + 1)
            else
                b = doc:getPageXPointer(pc)
            end
            return doc:getTextFromXPointers(a, b)
        end)
        if ok and res ~= nil then
            text = tostring(res)
        else
            text = ""
        end
    else
        local parts = {}
        local doc = ui.document
        for p = first, last do
            local t = page_text(doc, p)
            table.insert(parts, "[page " .. p .. "]\n" .. t .. "\n")
        end
        text = table.concat(parts)
    end
    return bi_prompts.truncate(text, max_chars or 12000)
end

return M
