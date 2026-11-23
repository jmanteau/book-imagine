local T = require("testlib")
local H = require("bi_hash")

T.test("hex16 known value for abc", function()
    T.eq(H.hex16("abc"), "0b885c8b00017862")
end)

T.test("hex16 empty string", function()
    T.eq(H.hex16(""), "0000150500000000")
end)

T.test("hex16 always returns 16 lowercase hex chars", function()
    for _, s in ipairs({"a", "abc", "The quick brown fox", string.rep("x", 5000)}) do
        local out = H.hex16(s)
        T.ok(type(out) == "string" and #out == 16, "length: " .. tostring(out))
        T.ok(string.match(out, "^%x+$") ~= nil, "hex: " .. out)
        T.eq(out, string.lower(out), "lowercase: " .. out)
    end
end)

T.test("hex16 deterministic", function()
    T.eq(H.hex16("book-imagine"), H.hex16("book-imagine"))
end)

T.test("hex16 different inputs differ", function()
    local seen = {}
    for _, s in ipairs({"a", "b", "ab", "ba", "abc", "abcd", "hello", "world",
        string.rep("x", 1), string.rep("x", 2)}) do
        local out = H.hex16(s)
        T.ok(seen[out] == nil, "collision on " .. s)
        seen[out] = true
    end
end)
