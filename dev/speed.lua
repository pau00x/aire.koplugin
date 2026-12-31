--[[
    aire.koplugin/dev/speed.lua
    Measure speed with real data (Tests menu ->
    "Measure speed", or scripts/pc.py speed). Steps of another test:
    uses the same data isolation (test_runner.lua).

    For each screen: prepare (read data and build it) and paint in memory, without
    e-ink refresh time. "First": with Aire caches empty; "after":
    median of subsequent runs. Then the first is repeated with the LuaJIT
    profiler to see which function takes the time.

    Output in settings/aire_speed.txt and crash.log ("Aire/Test: [SPEED]").
--]]

local DataStorage = require("datastorage")
local Event = require("ui/event")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local AGAIN = 3  -- repetitions with everything already loaded
local TOP = 6    -- functions recorded per screen

local M = {}
M.FILE = DataStorage:getSettingsDir() .. "/aire_speed.txt"

local function ms(t0) return time.to_ms(time.monotonic() - t0) end

local function median(list)
    table.sort(list)
    return list[math.ceil(#list / 2)]
end

-- Local variable `name` reachable from fn (Aire caches are private)
local function upvalue(fn, name, depth, seen)
    seen = seen or {}
    if type(fn) ~= "function" or seen[fn] then return nil end
    seen[fn] = true
    local inner = {}
    for i = 1, 255 do
        local n, v = debug.getupvalue(fn, i)
        if not n then break end
        if n == name then return v end
        if type(v) == "function" then table.insert(inner, v) end
    end
    if depth > 0 then
        for _i, f in ipairs(inner) do
            local v = upvalue(f, name, depth - 1, seen)
            if v ~= nil then return v end
        end
    end
end

-- Paints visible windows in memory, bottom to top, like UIManager
local function paint()
    local stack = UIManager._window_stack
    local first = 1
    for i = #stack, 1, -1 do
        if stack[i].widget.covers_fullscreen then first = i break end
    end
    for i = first, #stack do
        local w = stack[i]
        w.widget:paintTo(Screen.bb, w.x, w.y)
    end
end

-- Samples per function: first Aire frame on the stack (or KOReader's if none)
local function profile(fn)
    local ok, jp = pcall(require, "jit.profile")
    if not ok then return fn(), {} end
    local counts, total = {}, 0
    jp.start("fi2", function(thread, samples)
        total = total + samples
        local stack = jp.dumpstack(thread, "pF\n", 40)
        local leaf, own
        for line in stack:gmatch("[^\n]+") do
            leaf = leaf or line
            if line:find("aire.koplugin", 1, true) and not line:find("dev/speed", 1, true)
                    and not line:find("dev/test_runner", 1, true)
                    -- (wraps painting of all frames: says nothing)
                    and not line:find("styles/ui/dialogs.lua", 1, true) then
                own = line
                break
            end
        end
        local key = (own or "KOReader"):gsub("^.*aire%.koplugin/", "")
        if leaf ~= own then key = key .. "  <-  " .. tostring(leaf):gsub("^.*/([^/]+/[^/]+)$", "%1") end
        counts[key] = (counts[key] or 0) + samples
    end)
    local ok_fn, err = pcall(fn)
    jp.stop()
    if not ok_fn then error(err, 0) end
    local rows = {}
    for key, n in pairs(counts) do table.insert(rows, { key = key, n = n }) end
    table.sort(rows, function(a, b) return a.n > b.n end)
    return rows, total
end

-- Page with timings (details in the file)
function M.showResults(results)
    local L, P = package.loaded.aire_list, package.loaded.aire_pages
    return P.Page:new{
        title = "Velocidad",
        subtitle = "La primera vez · las siguientes",
        in_reader = true, -- opened from a menu: no dock
        build = function(_page, w, h)
            local ws = {}
            for _i, g in ipairs(results) do
                local label = P.label(g.title)
                label._aire_keep_next = true
                table.insert(ws, label)
                for _j, r in ipairs(g.rows) do
                    local row = L.row({ key = r[1], key_main = true, value = r[2] }, w)
                    row._aire_gap = 0
                    table.insert(ws, row)
                end
            end
            return P.packPages(ws, h)
        end,
    }:show()
end

-- One test (for test_runner.runList); on_done(results) when finished cleanly
function M.test(on_done)
    return { id = "speed/screens", suite = "speed", name = "speed", desc = "Medir la velocidad", run = function(T)
        local aire = T.aire
        for _i, key in ipairs({ "demo", "demo_stats", "demo_widgets" }) do T.config[key] = false end
        T.config.mode = "library"
        local stats_cache = upvalue(aire.getQuickStats, "cache", 3)
        T.ok(type(stats_cache) == "table", "No encuentro la caché de estadísticas")
        local lines, steps = {}, {}
        local results = {} -- for the page: { { title, rows = { { name, value }, … } }, … }

        local function out(...)
            local line = string.format(...)
            table.insert(lines, line)
            logger.warn("Aire/Test: [SPEED]", line)
        end
        local function group(title) table.insert(results, { title = title, rows = {} }) end
        local function result(name, value) table.insert(results[#results].rows, { name, value }) end
        local function secs(n) return (string.format("%.2f s", n / 1000):gsub("%.", ",")) end
        local function forget()
            for key, v in pairs(stats_cache) do
                stats_cache[key] = type(v) == "table" and (key == "months" or key == "recaps" or key == "md5") and {} or nil
            end
            aire:invalidateLibraryCache()
            aire:invalidateWidgetData()
            aire:closeGridViews()
            if aire.forgetHomeCover then aire:forgetHomeCover() end
        end
        local function add(name, fn)
            table.insert(steps, { name = name, wait = 0.05, no_shot = true, fn = fn })
        end
        local function memory()
            collectgarbage() collectgarbage()
            return collectgarbage("count") / 1024
        end

        -- before: reset everything as before opening it (not counting its time)
        local function measure(name, before, open, cold)
            local function once()
                before()
                paint()
                if cold then cold() end -- libera portadas: no pintar hasta abrir
                collectgarbage() collectgarbage()
                local t0 = time.monotonic()
                open()
                local build = ms(t0)
                t0 = time.monotonic()
                paint()
                return build, ms(t0)
            end
            local first_b, first_p
            if cold then
                add(name .. " (primera)", function() first_b, first_p = once() end)
            end
            add(name, function()
                local forget_all = cold
                cold = nil
                if not first_b then first_b, first_p = once() end
                local b, p = {}, {}
                for i = 1, AGAIN do b[i], p[i] = once() end
                cold = forget_all
                out("%s: primera %.0f + %.0f ms · después %.0f + %.0f ms",
                    name, first_b, first_p, median(b), median(p))
                result(name:gsub("^Lector: (.)", string.upper),
                    secs(first_b + first_p) .. " · " .. secs(median(b) + median(p)))
            end)
            add(name .. " (perfil)", function()
                before()
                paint()
                if cold then cold() end
                local rows, total = profile(function() open() paint() end)
                for i = 1, math.min(TOP, #rows) do
                    if rows[i].n >= total * 0.04 then
                        out("      %3.0f %%  %s", rows[i].n * 100 / total, rows[i].key)
                    end
                end
            end)
        end

        -- Startup: load Aire files (without running them again)
        add("arranque", function()
            out("Pantalla %dx%d · %s", T.screen.w, T.screen.h, os.date("%d/%m/%Y %H:%M"))
            if aire.load_ms then out("Cargar Aire al arrancar KOReader: %.0f ms", aire.load_ms) end
            out("Memoria de Lua al empezar: %.1f MB", memory())
        end)

        local function home() aire:showHome() end
        local function stats() aire:showStatsView() end
        add("grupo", function() group("Inicio y pestañas") end)
        measure("Inicio", stats, home, forget)
        measure("Inicio: volver a dibujar", home, function() aire:apply() end)
        measure("Librería", home, function() aire:showGridView("library") end, forget)
        measure("Librería: pasar página", function()
            aire:showGridView("library")
        end, function() aire:gridPageTurn(1) end)
        measure("Colecciones", home, function() aire:showGridView("collections") end, forget)
        measure("Historial", home, function() aire:showGridView("history") end, forget)
        measure("Terminados", stats, function() aire:showGridView("finished") end, forget)
        measure("Explorador", home, function() aire:showExplorer() end, forget)
        add("grupo", function() group("Estadísticas") end)
        measure("Estadísticas", home, stats, forget)
        measure("Libros empezados", stats, function() aire:showInProgressView() end, forget)
        measure("Calendario (Días)", stats, function() aire:showCalendarView() end, forget)
        measure("Géneros y hábitos", stats, function() aire:showHabitsView() end, forget)
        measure("Resumen del mes", stats, function() aire:showRecapView("month") end, forget)
        measure("Resumen del año", stats, function() aire:showRecapView("year") end, forget)
        measure("Resumen de siempre", stats, function() aire:showRecapView("all") end, forget)

        -- Windows: close any opened ones before repeating
        local base
        local function closeWindows()
            base = base or T.windowCount()
            while T.windowCount() > base do UIManager:close(T.topWindow()) end
        end
        local function window(name, open)
            measure(name, function() home() closeWindows() end, open)
        end
        add("grupo", function() group("Ventanas") end)
        window("Calendario (Libros)", function() aire:showBooksCalendar() end)
        window("Menú de arriba", function() aire.ui.menu:onShowMenu() end)
        window("Hoja de energía", function() aire:showPowerSheet() end)
        window("Elegir widget", function() aire:showWidgetPicker("1:1") end)
        local last = G_reader_settings:readSetting("lastfile")
        if last and require("libs/libkoreader-lfs").attributes(last, "mode") == "file" then
            window("Ficha del último libro", function() aire:showBookMenu(last) end)
        end
        add("cerrar", function() closeWindows() end)

        -- Does memory grow when going back and forth?
        add("memoria", function()
            local function tour()
                for _i, kind in ipairs({ "library", "collections", "history" }) do
                    aire:showGridView(kind) paint()
                end
                stats() paint()
                home() paint()
            end
            tour()
            local before = memory()
            for _i = 1, 10 do tour() end
            local after = memory()
            out("Memoria de Lua: %.1f MB; tras 10 vueltas por las pestañas: %.1f MB", before, after)
            group("General")
            if aire.load_ms then result("Cargar Aire al arrancar", secs(aire.load_ms)) end
            result("Memoria tras 10 vueltas", (string.format("%+.1f MB", after - before):gsub("%.", ",")))
        end)

        -- Reader: a test book, turn a page, and open its sheets
        local ReaderUI = require("apps/reader/readerui")
        local start, t_open
        add("abrir libro", function()
            local file = T.prepareTempEpub("aire_speed.epub")
            start = time.monotonic()
            ReaderUI:showReader(file, nil, false, false, function() t_open = ms(start) end)
        end)
        table.insert(steps, { name = "libro abierto", wait = 1.5, no_shot = true, fn = function()
            local rui = ReaderUI.instance
            T.ok(rui and rui.document, "El libro de prueba no se ha abierto")
            if t_open then out("Lector: abrir el libro de prueba: %.0f ms", t_open) end
            if rui.statistics then rui.statistics.is_enabled = false end
            paint()
            base = T.windowCount()
        end })
        local page = 3
        local function turn()
            page = page % 20 + 1
            ReaderUI.instance:handleEvent(Event:new("GotoPage", page))
        end
        add("grupo", function() group("Lector") end)
        measure("Lector: pasar página", function() turn() end, turn)
        local function reader(name, open)
            measure(name, function() closeWindows() end, function() open(ReaderUI.instance) end)
        end
        reader("Lector: menú de arriba", function(r) r.menu:onShowMenu() end)
        reader("Lector: hoja de abajo", function(r) r.config:onShowConfigMenu() end)
        reader("Lector: índice", function(r) r.toc:onShowToc() end)
        reader("Lector: mapa del libro", function(r) r.thumbnail:onShowBookMap() end)
        add("guardar", function()
            closeWindows()
            local fh = assert(io.open(M.FILE, "w"))
            fh:write(table.concat(lines, "\n"), "\n")
            fh:close()
            if on_done then on_done(results) end
        end)
        return steps
    end }
end

return M
