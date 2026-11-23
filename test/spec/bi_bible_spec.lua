local T = require("testlib")
local B = require("bi_bible")

local function setup()
    local b = B.new(7)
    B.merge(b, {characters = {Elizabeth = "dark curly hair"}, places = {Netherfield = "Georgian house"}}, 2)
    B.merge(b, {characters = {Elizabeth = "now with a hat"}}, 5)
    B.merge(b, {characters = {Darcy = "tall"}}, 1)
    return b
end

T.test("new creates an empty bible with the seed", function()
    local b = B.new(7)
    T.eq(b.seed, 7)
    T.eq(b.style, "")
    T.eq(b.characters, {})
    T.eq(b.places, {})
end)

T.test("merge adds new entries and updates existing ones", function()
    local b = setup()
    T.eq(b.characters.Elizabeth.look, "now with a hat")
    T.eq(b.characters.Elizabeth.first_ord, 2)
    T.eq(b.characters.Darcy.look, "tall")
    T.eq(b.characters.Darcy.first_ord, 1)
    T.eq(b.places.Netherfield.look, "Georgian house")
    T.eq(b.places.Netherfield.first_ord, 2)
end)

T.test("merge ignores empty names or looks and nil updates", function()
    local b = setup()
    B.merge(b, {characters = {[""] = "x", Bad = ""}}, 6)
    T.eq(b.characters.Bad, nil)
    T.eq(b.characters[""], nil)
    T.eq(B.merge(b, nil, 3), b)
end)

T.test("looks lists present names, characters before places, joined", function()
    local b = setup()
    T.eq(B.looks(b, {"Darcy", "Ghost", "Netherfield"}), ", Darcy: tall; Netherfield: Georgian house")
    T.eq(B.looks(b, {}), "")
    T.eq(B.looks(b, {"Ghost"}), "")
end)

T.test("mentioned_in returns sorted names found in the text", function()
    local b = setup()
    T.eq(B.mentioned_in(b, "Darcy walked to Netherfield."), {"Darcy", "Netherfield"})
    T.eq(B.mentioned_in(b, "a quiet room"), {})
end)

T.test("render lists all sections with headers and trailing newlines", function()
    local b = setup()
    T.eq(B.render(b, {}, 2000),
        "Characters:\n- Darcy: tall\n- Elizabeth: now with a hat\nPlaces:\n- Netherfield: Georgian house\n")
end)

T.test("render puts mentioned names first within a section", function()
    local b = setup()
    local out = B.render(b, {"Elizabeth"}, 2000)
    T.ok(string.find(out, "Characters:\n- Elizabeth: now with a hat\n- Darcy: tall\n", 1, true) == 1,
        "got: " .. out)
end)

T.test("render stops at max_chars and returns what was built", function()
    local b = setup()
    T.eq(B.render(b, {}, 30), "Characters:\n- Darcy: tall\n")
end)

T.test("render of an empty bible is empty", function()
    local b = B.new(1)
    T.eq(B.render(b, {}, 2000), "")
end)

T.test("render defaults max_chars to 2000", function()
    local b = setup()
    T.eq(B.render(b, {}), B.render(b, {}, 2000))
end)
