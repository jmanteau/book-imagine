local J = require("bi_json")
local T = require("testlib")

T.test("encode scalars", function()
    T.eq(J.encode(nil), "null")
    T.eq(J.encode(J.null), "null")
    T.eq(J.encode(true), "true")
    T.eq(J.encode(false), "false")
    T.eq(J.encode(0), "0")
    T.eq(J.encode(3), "3")
    T.eq(J.encode(-12), "-12")
    T.eq(J.encode(1.5), "1.5")
    T.eq(J.encode(1e15), "1e+15") -- integral but >= 1e15 -> %.14g
    T.eq(J.encode(2.5e-7), "2.5e-07")
end)

T.test("encode rejects non-finite numbers", function()
    T.raises(function() J.encode(0 / 0) end, "non-finite")
    T.raises(function() J.encode(math.huge) end, "non-finite")
    T.raises(function() J.encode(-math.huge) end, "non-finite")
end)

T.test("encode string escapes", function()
    T.eq(J.encode('a"b'), '"a\\"b"')
    T.eq(J.encode("a\\b"), '"a\\\\b"')
    T.eq(J.encode("\n\r\t\b\f"), '"\\n\\r\\t\\b\\f"')
    -- other control bytes: \u00XX lowercase
    T.eq(J.encode("\1"), '"\\u0001"')
    T.eq(J.encode("\31"), '"\\u001f"')
    -- UTF-8 passes through unchanged
    T.eq(J.encode("\195\169"), '"\195\169"')
end)

T.test("encode tables: array vs object, sorted keys, no spaces", function()
    T.eq(J.encode({1, 2, "x"}), "[1,2,\"x\"]")
    T.eq(J.encode({}), "{}")
    T.eq(J.encode({b = 1, a = 2}), '{"a":2,"b":1}')
    T.eq(J.encode({b = 1, a = {1, 2, "x"}, c = true, d = 'q"\n'}),
        [[{"a":[1,2,"x"],"b":1,"c":true,"d":"q\"\n"}]])
    T.eq(J.encode({a = {b = J.null}}), '{"a":{"b":null}}')
end)

T.test("encode non-string keys in objects error", function()
    T.raises(function() J.encode({[2] = "x"}) end, "non-string key")
    T.raises(function() J.encode({x = 1, [1] = 2}) end, "non-string key")
    T.raises(function() J.encode({[true] = "x"}) end, "non-string key")
end)

T.test("decode objects and arrays", function()
    T.eq(J.decode('{"a":[1,2,{"b":null},null],"s":"\195\169\\n","t":true,"u":"\\ud83d\\ude00"}'),
        {a = {1, 2, {}, J.null}, s = "\195\169\n", t = true, u = "\240\159\152\128"})
    T.eq(J.decode("{}"), {})
    T.eq(J.decode("[]"), {})
    T.eq(J.decode("  {\"a\":1}  "), {a = 1})
    T.eq(J.decode("-1.5e2"), -150)
end)

T.test("decode null semantics", function()
    T.eq(J.decode("null"), J.null)
    local v = J.decode('{"a":null,"b":1}')
    T.ok(v.a == nil, "null object value leaves key absent")
    T.eq(v.b, 1)
    local arr = J.decode("[null,1]")
    T.ok(arr[1] == J.null, "null in array is the sentinel")
    T.eq(arr[2], 1)
end)

T.test("decode \\uXXXX and surrogate pairs", function()
    T.eq(J.decode('"\\u0041"'), "A")
    T.eq(J.decode('"\\u00e9"'), "\195\169")
    T.eq(J.decode('"\\ud83d\\ude00"'), "\240\159\152\128")
    T.raises(function() J.decode('"\\ud800"') end, "surrogate")
    T.raises(function() J.decode('"\\udc00"') end, "surrogate")
    T.raises(function() J.decode('"\\ud83d\\u0041"') end, "surrogate")
end)

T.test("decode syntax errors carry positions", function()
    T.raises(function() J.decode('{"a":') end, "at position")
    T.raises(function() J.decode('{"a":1} x') end, "trailing garbage")
    T.raises(function() J.decode("") end, "at position")
    T.raises(function() J.decode("tru") end, "invalid literal")
    T.raises(function() J.decode('"unterminated') end, "unterminated")
    T.raises(function() J.decode('{"a" 1}') end, "expected ':'")
    T.raises(function() J.decode('[1 2]') end, "expected ',' or ']'")
    T.raises(function() J.decode('{"a":1,}') end, "expected string key")
end)

T.test("decode rejects trailing garbage after arrays", function()
    T.raises(function() J.decode("[1]x") end, "trailing garbage")
    T.eq(J.decode("[1,\n 2 , 3 ]"), {1, 2, 3})
end)

T.test("round trip", function()
    local v = {
        n = 42,
        f = 1.5,
        s = 'quote" back\\ nl\n tab\t ctrl\1 utf8\195\169',
        arr = {1, 2, {x = "y"}},
        b = false,
    }
    T.eq(J.decode(J.encode(v)), v)
end)

T.test("decodes large base64-ish strings fast", function()
    local s = string.rep("A", 2000000)
    local t = os.clock()
    local v = J.decode('{"x":"' .. s .. '"}')
    T.eq(#v.x, 2000000)
    T.ok(os.clock() - t < 1.5, "too slow")
end)

T.test("null sentinel tostring", function()
    T.eq(tostring(J.null), "null")
end)
