local T = require("testlib")
local S = require("bi_speed")

T.test("turns at 0, 20, 60, 500, 510 give ema 21.2 with 3 samples", function()
    local t = S.new({})
    for _, x in ipairs({ 0, 20, 60, 500, 510 }) do
        t:on_forward_turn(x)
    end
    T.near(t:sec_per_page(), 21.2, 1e-9)
    T.eq(t:samples(), 3)
end)

T.test("seed used when no turns accepted", function()
    local t = S.new({ seed_sec_per_page = 30 })
    T.eq(t:sec_per_page(), 30)
    T.eq(t:samples(), 0)
end)

T.test("no seed and no turns: nil", function()
    T.eq(S.new({}):sec_per_page(), nil)
end)

T.test("auto_k clamps and scales", function()
    T.eq(S.auto_k(190, 30, 5, 40), 9)
    T.eq(S.auto_k(190, 5, 5, 40), 40)
    T.eq(S.auto_k(10, 60, 5, 40), 5)
    T.eq(S.auto_k(190, nil, 5, 40), nil)
    T.eq(S.auto_k(190, 0, 5, 40), nil)
end)

T.test("median of odd and even lists", function()
    T.eq(S.median({ 3, 1, 2 }), 2)
    T.eq(S.median({ 4, 1, 3, 2 }), 2.5)
    T.eq(S.median({}), nil)
end)

T.test("median does not reorder the input", function()
    local l = { 4, 1, 3, 2 }
    S.median(l)
    T.eq(l, { 4, 1, 3, 2 })
end)
