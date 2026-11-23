local B = require("bi_base64")
local T = require("testlib")

T.test("encode/decode 3-char group", function()
    T.eq(B.encode("Man"), "TWFu")
    T.eq(B.decode("TWFu"), "Man")
end)

T.test("encode/decode with one pad char", function()
    T.eq(B.encode("Ma"), "TWE=")
    T.eq(B.decode("TWE="), "Ma")
end)

T.test("encode/decode with two pad chars", function()
    T.eq(B.encode("M"), "TQ==")
    T.eq(B.decode("TQ=="), "M")
end)

T.test("whitespace ignored anywhere", function()
    T.eq(B.decode("TW\nFu"), "Man")
    T.eq(B.decode("TW F\tu"), "Man")
    T.eq(B.decode("TQ\n=\n="), "M")
    T.eq(B.decode(B.encode("hello world") .. "\n"), "hello world")
end)

T.test("invalid character raises", function()
    T.raises(function() B.decode("T@==") end, "invalid character")
    T.raises(function() B.decode("TWF$") end, "invalid character")
end)

T.test("bad length raises", function()
    T.raises(function() B.decode("TWF") end, "bad length")
    T.raises(function() B.decode("TWFuTWF") end, "bad length")
end)

T.test("round-trip of all 256 byte values", function()
    local all = {}
    for i = 0, 255 do
        all[#all + 1] = string.char(i)
    end
    all = table.concat(all)
    T.eq(B.decode(B.encode(all)), all)
end)

T.test("decode empty string", function()
    T.eq(B.encode(""), "")
    T.eq(B.decode(""), "")
end)
