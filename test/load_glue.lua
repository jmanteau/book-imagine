-- Usage: lua test/load_glue.lua <plugin file> [field ...]
-- Loads a KOReader glue file with stubbed KOReader modules and checks that it returns a table with the given fields.
package.path = "plugin/book-imagine.koplugin/?.lua;test/?.lua;" .. package.path
require("kostubs")
local chunk = assert(loadfile(arg[1]))
local mod = chunk()
assert(type(mod) == "table", arg[1] .. " did not return a table")
for i = 2, #arg do
    assert(rawget(mod, arg[i]) ~= nil, arg[1] .. " is missing field " .. arg[i])
end
print("ok " .. arg[1])
