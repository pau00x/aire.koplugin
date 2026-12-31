--[[
    Runs dev/tests/units.lua on a computer, without KOReader:

        luajit dev/run_units.lua        (from the repository folder)

    KOReader's modules are replaced by the minimum the tests need. A test that
    needs the real KOReader (needs_ui, or T.skip) only runs inside it.
--]]

local root = arg and arg[1] or "."

local function stub(name, value)
    package.preload[name] = function() return value end
end
local gettext = setmetatable({
    pgettext = function(_ctx, s) return s end,
    ngettext = function(one, many, n) return n == 1 and one or many end,
}, { __call = function(_self, s) return s end })
local function quiet() end
stub("gettext", gettext)
stub("logger", { dbg = quiet, info = quiet, warn = print, err = print })
stub("datastorage", {
    getDataDir = function() return "/nonexistent" end,
    getSettingsDir = function() return "/nonexistent" end,
})
stub("libs/libkoreader-lfs", { attributes = function() return nil end })
stub("ui/widget/booklist", {})
stub("util", {})
stub("datetime", { longMonthTranslation = {}, shortDayOfWeekToLongTranslation = {}, weekDays = {} })
-- Lowercase for ASCII and basic Cyrillic, which is what the tests use
stub("ffi/utf8proc", {
    lowercase = function(s)
        return (s:lower():gsub("\208([\144-\175])", function(c)
            local b = c:byte()
            if b < 160 then return "\208" .. string.char(b + 32) end
            return "\209" .. string.char(b - 32)
        end))
    end,
})

package.loaded.aire_ui = { duration = quiet } -- views/stats/data.lua takes it when loading

local SKIP = {}
local passed, failed, skipped = 0, 0, 0
for _i, test in ipairs(dofile(root .. "/dev/tests/units.lua")) do
    local T, errors = { plugin_dir = root }, {}
    function T.ok(cond, msg)
        if not cond then table.insert(errors, msg or "expected a true value") end
    end
    function T.eq(actual, expected, msg)
        if actual ~= expected then
            table.insert(errors, string.format("%s (expected %s, got %s)", msg or "", tostring(expected), tostring(actual)))
        end
    end
    function T.skip(reason) error({ skip = SKIP, reason = reason }, 0) end
    local ok, err = xpcall(function()
        if test.needs_ui then T.skip("needs KOReader") end
        test.run(T)
    end, function(e)
        return type(e) == "table" and e or debug.traceback(tostring(e), 2)
    end)
    if not ok and type(err) == "table" and err.skip == SKIP then
        skipped = skipped + 1
        print("SKIP  " .. test.name .. "  " .. tostring(err.reason))
    else
        if not ok then table.insert(errors, tostring(err)) end
        if #errors == 0 then
            passed = passed + 1
            print("OK    " .. test.name)
        else
            failed = failed + 1
            print("FAIL  " .. test.name)
            for _j, e in ipairs(errors) do print("      " .. e) end
        end
    end
end
print(string.format("%d passed, %d failed, %d skipped", passed, failed, skipped))
os.exit(failed == 0 and passed > 0 and 0 or 1)
