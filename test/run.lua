package.path = "plugin/book-imagine.koplugin/?.lua;test/?.lua;" .. package.path

local function exec_ok(status)
    -- os.execute returns (true, "exit", code) on Lua 5.3+ and a number on 5.1
    if status == true then
        return true
    end
    if type(status) == "number" then
        return status == 0
    end
    return false
end

local arg = arg or _G.arg

if arg and arg[1] then
    local T = require("testlib")
    local ok, err = pcall(dofile, arg[1])
    if not ok then
        print("FAIL " .. arg[1] .. ": " .. tostring(err))
        os.exit(1)
    end
    T.finish()
else
    local failed_files = 0
    local out = io.popen("ls test/spec/*_spec.lua 2>/dev/null")
    if out then
        for line in out:lines() do
            print("== " .. line)
            local status = os.execute('lua test/run.lua ' .. line)
            if not exec_ok(status) then
                failed_files = failed_files + 1
            end
        end
        out:close()
    end
    if failed_files == 0 then
        print("ALL SPECS PASSED")
        os.exit(0)
    else
        print(failed_files .. " SPEC FILE(S) FAILED")
        os.exit(1)
    end
end
