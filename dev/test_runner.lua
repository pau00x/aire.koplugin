--[[
    aire.koplugin/dev/test_runner.lua
    Ejecutor de tests automáticos on-device con aislamiento de datos reales.
    Solo existe en dev/ (no se publica ni se carga en producción).

    Cada test es { name, desc, run = function(T) ... end }. run puede:
      · hacer las comprobaciones directamente (test síncrono), o
      · devolver una lista de pasos { { name, wait, fn, no_shot }, ... } que se
        ejecutan en serie dejando pintar a KOReader entre uno y otro.

    Capturas: si un paso ya hizo su propia captura (T.shot / T.checkModal) o
    tiene no_shot = true, no se hace la captura automática del final del paso
    (sería la pantalla de debajo, repetida).

    Errores silenciados: Aire envuelve mucho en pcall y solo deja un
    logger.warn("Aire…: error …"). Durante cada test esos avisos se recogen y,
    si aparece alguno, el test FALLA aunque sus comprobaciones pasen.
--]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local Screen = require("device").screen

local M = {}

local SUITES = {
    "pilot",
    "units",
    "grid_views",
    "stats_views",
    "ui_styles",
    "widgets",
    "explorer_mode",
    "regressions",
    "extra_screens",
    "reader_flows",
    "real_data",
    "screens",
}

-- (AIRE_TMP: en el PC, una carpeta por biblioteca para probar varias a la vez)
-- Ruta real: en el Kindle /tmp es un enlace y KOReader muestra adonde lleva
local TMP_DIR = os.getenv("AIRE_TMP") or "/tmp"
local TMP_BOOK_DIR = (require("ffi/util").realpath(TMP_DIR) or TMP_DIR) .. "/aire_test_books"

local function rmrf(path)
    local attr = lfs.attributes(path)
    if not attr then return end
    if attr.mode == "directory" then
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then
                rmrf(path .. "/" .. entry)
            end
        end
        lfs.rmdir(path)
    else
        os.remove(path)
    end
end

-- Grupos de la hoja de pruebas. "screens" no está: son recorridos solo para el PC
local GROUPS = {
    { title = "Inicio y widgets", "widgets" },
    { title = "Librería y colecciones", "grid_views", "pilot" },
    { title = "Estadísticas", "stats_views" },
    { title = "Explorador", "explorer_mode" },
    { title = "Lector", "reader_flows" },
    { title = "Ventanas y menús", "ui_styles", "extra_screens" },
    { title = "Fallos ya corregidos", "regressions" },
    { title = "Cálculos y textos", "units" },
    { title = "Con tus libros", "real_data" },
}
local GROUP_OF = {}
for _i, g in ipairs(GROUPS) do
    for _j, suite in ipairs(g) do GROUP_OF[suite] = g.title end
end

local running = false
-- Una captura por paso, solo en el PC
local capture_shots = os.getenv("AIRE_TMP") ~= nil
local shot_seq = 0
local shot_dir = nil

local function getShotDir()
    local base = DataStorage:getFullDataDir() .. "/screenshots"
    lfs.mkdir(base)
    return base .. "/aire_tests"
end

local function safeName(s)
    s = tostring(s or "step"):gsub("[^%w_%-]", "_"):gsub("_+", "_"):gsub("^_", ""):gsub("_$", "")
    return s ~= "" and s or "step"
end

---------------------------------------------------------------------------
-- Utilidades de copia y sandbox
---------------------------------------------------------------------------
local function deepCopy(t, seen)
    if type(t) ~= "table" then return t end
    seen = seen or {}
    if seen[t] then return seen[t] end
    local out = {}
    seen[t] = out
    for k, v in pairs(t) do
        out[deepCopy(k, seen)] = deepCopy(v, seen)
    end
    return out
end

local function restoreTableInPlace(target, snapshot)
    for k in pairs(target) do target[k] = nil end
    for k, v in pairs(snapshot) do target[k] = v end
end

local function cleanupTestStats()
    pcall(function()
        local db_path = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
        if lfs.attributes(db_path, "mode") ~= "file" then return end
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = SQ3.open(db_path)
        if not conn then return end
        pcall(function()
            conn:exec("DELETE FROM page_stat_data WHERE id_book IN (SELECT id FROM book WHERE title = 'Aire Libro de Prueba');")
            conn:exec("DELETE FROM book WHERE title = 'Aire Libro de Prueba';")
        end)
        conn:close()
    end)
end

-- ¿Es un aviso de Aire que indica un error tragado por un pcall?
local function isAireError(args, n)
    local first = args[1]
    if type(first) ~= "string" or not first:match("^Aire") or first:match("^Aire/Test") then
        return false
    end
    local parts = {}
    for i = 1, n do parts[i] = tostring(args[i]) end
    local text = table.concat(parts, " ")
    if text:lower():find("error", 1, true) then return text end
    return false
end

-- Estado compartido entre el sandbox y T de un test concreto
local function newContext()
    return {
        cleanups = {},      -- funciones a ejecutar al terminar (LIFO)
        temp_files = {},    -- EPUBs temporales (para limpiar la caché de CoverBrowser)
        aire_errors = {},   -- avisos "Aire…: error …" capturados
        allowed = {},       -- patrones de avisos permitidos en este test
        step_shot = false,  -- el paso actual ya hizo su captura
    }
end

local function createSandbox(aire, config, ctx)
    local ReadHistory = require("readhistory")
    local ReadCollection = require("readcollection")
    local ok_bl, BookList = pcall(require, "ui/widget/booklist")
    local stats_cls = aire.ui and aire.ui.statistics and getmetatable(aire.ui.statistics)
    stats_cls = stats_cls and stats_cls.__index

    local snap_config = deepCopy(config)
    local snap_view = aire.view
    local snap_gv = aire._gv
    local snap_w_cache = aire._w_cache
    local snap_fc_path = aire.ui and aire.ui.file_chooser and aire.ui.file_chooser.path
    local snap_windows = {}
    for _i, w in ipairs(UIManager._window_stack) do snap_windows[w.widget] = true end

    -- Los ajustes de KOReader cambian solo en memoria y se restauran al acabar
    -- (copia superficial: basta con devolver cada clave a su valor)
    local snap_settings = {}
    for k, v in pairs(G_reader_settings.data) do snap_settings[k] = v end
    local orig_flush = G_reader_settings.flush

    local snap_hist = deepCopy(ReadHistory.hist)
    local orig_rh_flush = ReadHistory._flush
    local orig_rh_update = ReadHistory.updateLastBookTime

    local snap_coll = deepCopy(ReadCollection.coll)
    local snap_coll_settings = deepCopy(ReadCollection.coll_settings)
    local orig_rc_write = ReadCollection.write
    local orig_rc_update = ReadCollection.updateLastBookTime

    local orig_bl_set = ok_bl and BookList and BookList.setBookInfoCacheProperty
    local orig_st_ready = stats_cls and stats_cls.onReaderReady
    local orig_st_insert = stats_cls and stats_cls.insertDB
    local orig_st_close = stats_cls and stats_cls.onCloseDocument

    local orig_warn, orig_err = logger.warn, logger.err

    -- Bloquear escrituras a disco durante el test
    G_reader_settings.flush = function() end
    ReadHistory._flush = function() end
    ReadHistory.updateLastBookTime = function() end
    ReadCollection.write = function() end
    ReadCollection.updateLastBookTime = function() end
    if ok_bl and BookList and orig_bl_set then
        BookList.setBookInfoCacheProperty = function() end
        ctx.setBookInfoCacheProperty = orig_bl_set -- para los tests que la comprueban
    end
    if stats_cls then
        stats_cls.onReaderReady = function() end
        stats_cls.insertDB = function() end
        stats_cls.onCloseDocument = function() end
    end

    -- Recoger los errores que Aire solo deja en el log
    local function capture(orig)
        return function(...)
            local args, n = { ... }, select("#", ...)
            local text = isAireError(args, n)
            if text then
                local allowed = false
                for _i, pat in ipairs(ctx.allowed) do
                    if text:find(pat) then allowed = true break end
                end
                if not allowed then table.insert(ctx.aire_errors, text) end
            end
            return orig(...)
        end
    end
    logger.warn = capture(orig_warn)
    logger.err = capture(orig_err)

    local cleaned = false
    local function teardown()
        if cleaned then return end
        cleaned = true

        -- Limpiezas registradas por el propio test (LIFO)
        for i = #ctx.cleanups, 1, -1 do
            local ok, err = pcall(ctx.cleanups[i])
            if not ok then orig_warn("Aire/Test: error en limpieza del test:", err) end
        end

        -- Si algún test de lector dejó ReaderUI abierto, cerrarlo primero
        pcall(function()
            local ReaderUI = require("apps/reader/readerui")
            if ReaderUI.instance then
                ReaderUI.instance:onClose(false)
            end
        end)

        pcall(function()
            -- Cerrar cualquier ventana abierta durante el test
            -- (por identidad: un aviso temporal que ya estaba puede cerrarse solo)
            local extra = {}
            for _i, w in ipairs(UIManager._window_stack) do
                if not snap_windows[w.widget] then table.insert(extra, 1, w.widget) end
            end
            for _i, widget in ipairs(extra) do UIManager:close(widget) end
        end)

        -- Borrar libros y .sdr temporales de /tmp y su rastro en la caché de CoverBrowser
        if #ctx.temp_files > 0 then
            pcall(function()
                local BIM = require("bookinfomanager")
                for _i, path in ipairs(ctx.temp_files) do pcall(BIM.deleteBookInfo, BIM, path) end
            end)
        end
        pcall(rmrf, TMP_BOOK_DIR)

        -- Restaurar métodos originales
        restoreTableInPlace(G_reader_settings.data, snap_settings)
        G_reader_settings.flush = orig_flush
        ReadHistory._flush = orig_rh_flush
        ReadHistory.updateLastBookTime = orig_rh_update
        ReadCollection.write = orig_rc_write
        ReadCollection.updateLastBookTime = orig_rc_update
        if ok_bl and BookList and orig_bl_set then
            BookList.setBookInfoCacheProperty = orig_bl_set
        end
        if stats_cls then
            stats_cls.onReaderReady = orig_st_ready
            stats_cls.insertDB = orig_st_insert
            stats_cls.onCloseDocument = orig_st_close
        end
        cleanupTestStats()

        -- Restaurar datos en memoria
        restoreTableInPlace(config, snap_config)
        ReadHistory.hist = snap_hist
        ReadCollection.coll = snap_coll
        ReadCollection.coll_settings = snap_coll_settings

        -- Restaurar estado de Aire (o reabrir FileManager si ReaderUI lo cerró)
        pcall(function()
            local FM = require("apps/filemanager/filemanager")
            if not FM.instance then
                FM:showFiles()
                return
            end
            local cur_aire = aire
            if cur_aire._aire_closed and FM.instance.aire then
                cur_aire = FM.instance.aire
            end
            if cur_aire._widgets_edit then cur_aire._widgets_edit = nil end
            if cur_aire.closeGridViews then cur_aire:closeGridViews() end
            if cur_aire.closeStatsView then cur_aire:closeStatsView() end
            cur_aire._gv = snap_gv
            cur_aire._w_cache = snap_w_cache
            if snap_fc_path and cur_aire.ui and cur_aire.ui.file_chooser and cur_aire.ui.file_chooser.path ~= snap_fc_path then
                cur_aire.ui.file_chooser:changeToPath(snap_fc_path)
            end
            cur_aire.view = snap_view or "home"
            cur_aire:apply()
            UIManager:setDirty(cur_aire.ui, "ui")
        end)

        -- Dejar de capturar avisos (lo de la restauración también cuenta)
        logger.warn, logger.err = orig_warn, orig_err
    end

    return teardown
end

---------------------------------------------------------------------------
-- Aserciones y helpers para los tests
---------------------------------------------------------------------------
local SKIP = {}

local function makeT(aire, config, plugin_dir, ctx, test)
    local T = {}

    function T.ok(cond, msg)
        if not cond then
            error(msg or "Assertion failed: expected truthy", 2)
        end
    end

    function T.eq(actual, expected, msg)
        if actual ~= expected then
            error(string.format("%s (expected %s, got %s)",
                msg or "Assertion failed", tostring(expected), tostring(actual)), 2)
        end
    end

    function T.neq(actual, not_expected, msg)
        if actual == not_expected then
            error(string.format("%s (unexpected %s)",
                msg or "Assertion failed", tostring(actual)), 2)
        end
    end

    -- Marca el test como SALTADO (no aplica en este dispositivo / configuración)
    function T.skip(reason)
        error(setmetatable({ reason = reason or "no aplica" }, SKIP), 0)
    end

    -- Registrar una limpieza que se ejecuta siempre al terminar el test,
    -- también si falla a medias (restaurar funciones parcheadas, etc.)
    function T.cleanup(fn)
        table.insert(ctx.cleanups, fn)
    end

    -- Permitir avisos "Aire…: error" que el test provoca a propósito
    function T.allowError(pattern)
        table.insert(ctx.allowed, pattern)
    end

    -- Sustituir t[key] durante el test y restaurarlo al final.
    -- Si el valor original no estaba en la propia tabla (venía de la clase),
    -- se vuelve a dejar a nil para no fijar una copia en la instancia.
    function T.patch(t, key, value)
        local had_own = rawget(t, key) ~= nil
        local orig = rawget(t, key)
        t[key] = value
        T.cleanup(function()
            if had_own then t[key] = orig else rawset(t, key, nil) end
        end)
        return orig
    end

    function T.widgetVisible(widget, msg)
        if not widget then
            error((msg or "Widget is nil"), 2)
        end
        if type(widget.getSize) == "function" then
            local s = widget:getSize()
            if not s or (s.w or 0) <= 0 or (s.h or 0) <= 0 then
                error(string.format("%s (invalid size %sx%s)",
                    msg or "Widget has zero size", tostring(s and s.w), tostring(s and s.h)), 2)
            end
        end
    end

    function T.topWindow(msg)
        local top = UIManager._window_stack[#UIManager._window_stack]
        if not top or not top.widget then
            error(msg or "No top window in UIManager._window_stack", 2)
        end
        return top.widget
    end

    function T.windowCount()
        return #UIManager._window_stack
    end

    function T.fakeBooks(count)
        local list = {}
        local now = os.time()
        for i = 1, (count or 6) do
            table.insert(list, {
                path = string.format("demo://test_book_%d.epub", i),
                fake = true,
                title = string.format("Libro Test %d", i),
                sort_title = string.format("Libro Test %d", i),
                author = string.format("Autora %d", ((i - 1) % 3) + 1),
                status = (i % 3 == 0) and "complete" or ((i % 2 == 0) and "reading" or "new"),
                mtime = now - i * 3600,
                time = now - i * 3600,
            })
        end
        return list
    end

    -- Captura de pantalla con nombre "<nº>_<suite>_<etiqueta>.png"
    function T.shot(label)
        ctx.step_shot = true
        -- (pintar siempre: hasta entonces nada sabe en qué sitio está)
        pcall(function() UIManager:forceRePaint() end)
        if not capture_shots or not shot_dir then return end
        shot_seq = shot_seq + 1
        local file = string.format("%s/%03d_%s_%s.png", shot_dir, shot_seq, test.suite, safeName(label))
        local ok, err = pcall(Screen.shot, Screen, file)
        if ok then
            logger.warn("Aire/Test: [SHOT]", file)
        else
            logger.warn("Aire/Test: [SHOT-ERR]", file, tostring(err))
        end
    end

    -- El paso actual no necesita captura automática
    function T.noShot()
        ctx.step_shot = true
    end

    function T.checkModal(label, base_windows, no_shot)
        T.ok(T.windowCount() > base_windows, label .. " debe abrir una ventana")
        local top = T.topWindow(label .. " sin ventana superior")
        T.widgetVisible(top, label .. " debe tener tamaño > 0")
        if type(top.getSize) == "function" then
            local s = top:getSize()
            T.ok(s.w <= T.screen.w + 2, label .. " ancho excede pantalla: " .. tostring(s.w))
            T.ok(s.h <= T.screen.h + 2, label .. " alto excede pantalla: " .. tostring(s.h))
        end
        if no_shot then T.noShot() else T.shot(label) end
        UIManager:close(top)
        T.eq(T.windowCount(), base_windows, label .. " debe cerrarse limpiamente")
    end

    function T.prepareTempEpub(filename)
        lfs.mkdir(TMP_BOOK_DIR)
        local src_path = plugin_dir .. "/dev/fixtures/aire_test.epub"
        local dst_path = TMP_BOOK_DIR .. "/" .. (filename or "aire_test.epub")
        local src = assert(io.open(src_path, "rb"), "No se encuentra fixture: " .. src_path)
        local data = src:read("*a")
        src:close()
        local dst = assert(io.open(dst_path, "wb"), "No se pudo escribir EPUB temporal: " .. dst_path)
        dst:write(data)
        dst:close()
        table.insert(ctx.temp_files, dst_path)
        return dst_path
    end

    T.aire = aire
    T.config = config
    T.plugin_dir = plugin_dir
    -- La real (con el enganche de Aire): el sandbox deja una vacía en BookList
    T.setBookInfoCacheProperty = ctx.setBookInfoCacheProperty
    T.screen = { w = Screen:getWidth(), h = Screen:getHeight() }
    return T
end

---------------------------------------------------------------------------
-- Carga de suites
---------------------------------------------------------------------------
function M.loadSuites(plugin_dir)
    local all_tests = {}
    local by_suite = {}
    local load_errors = {}

    for _i, suite_name in ipairs(SUITES) do
        local path = plugin_dir .. "/dev/tests/" .. suite_name .. ".lua"
        local ok, suite = pcall(dofile, path)
        by_suite[suite_name] = {}
        if ok and type(suite) == "table" then
            for _j, t in ipairs(suite) do
                if type(t) == "table" and t.name and type(t.run) == "function" then
                    local item = {
                        id = suite_name .. "/" .. t.name,
                        suite = suite_name,
                        group = GROUP_OF[suite_name],
                        name = t.name,
                        desc = t.desc,
                        run = t.run,
                    }
                    table.insert(all_tests, item)
                    table.insert(by_suite[suite_name], item)
                end
            end
        else
            logger.warn("Aire/Test: no se pudo cargar suite", suite_name, suite)
            -- Una suite que no carga es un FALLO visible, no una suite vacía
            local item = {
                id = suite_name .. "/<carga>",
                suite = suite_name,
                group = GROUP_OF[suite_name],
                name = "<carga>",
                run = function() error("La suite no se pudo cargar: " .. tostring(suite), 0) end,
            }
            table.insert(all_tests, item)
            table.insert(by_suite[suite_name], item)
            table.insert(load_errors, suite_name)
        end
    end

    return all_tests, by_suite, load_errors
end

---------------------------------------------------------------------------
-- Ejecución (soporta tests síncronos y flujos por pasos asíncronos)
---------------------------------------------------------------------------
local function errHandler(e)
    if getmetatable(e) == SKIP then return e end
    return debug.traceback(tostring(e), 2)
end

local function runOneTest(test, aire, config, plugin_dir, on_done)
    logger.warn("Aire/Test: [RUN]", test.id)
    -- Como otro toque: que no cuente el menú desde el que se lanzaron
    package.loaded.aire_screen.newAction()
    local t0 = time.monotonic()
    local ctx = newContext()
    local teardown = createSandbox(aire, config, ctx)
    local T = makeT(aire, config, plugin_dir, ctx, test)

    -- status: "ok" | "fail" | "skip"
    local function finish(status, err)
        teardown()
        if status == "ok" and #ctx.aire_errors > 0 then
            local lines = { string.format("%d error(es) de Aire en el log durante el test:", #ctx.aire_errors) }
            for i = 1, math.min(5, #ctx.aire_errors) do
                table.insert(lines, "  · " .. ctx.aire_errors[i]:sub(1, 300))
            end
            status, err = "fail", table.concat(lines, "\n")
        end
        local ms = math.floor(time.to_ms(time.since(t0)))
        if status == "ok" then
            logger.warn("Aire/Test: [PASS]", test.id, ms .. "ms")
        elseif status == "skip" then
            logger.warn("Aire/Test: [SKIP]", test.id, tostring(err))
        else
            logger.warn("Aire/Test: [FAIL]", test.id, tostring(err))
        end
        on_done(status, err, ms)
    end

    local function failOrSkip(e, prefix)
        if getmetatable(e) == SKIP then
            finish("skip", e.reason)
        else
            finish("fail", (prefix or "") .. tostring(e))
        end
    end

    local ok_init, res_or_err = xpcall(function()
        return test.run(T)
    end, errHandler)

    if not ok_init then
        failOrSkip(res_or_err)
        return
    end

    -- Si devuelve una lista de pasos { { wait = 0.05, fn = ... }, ... }, se ejecutan en serie
    if type(res_or_err) == "table" and #res_or_err > 0 then
        local steps = res_or_err
        local idx = 1
        local function nextStep()
            if idx > #steps then
                finish("ok", nil)
                return
            end
            local step = steps[idx]
            idx = idx + 1
            local delay = step.wait or 0.05
            UIManager:scheduleIn(delay, function()
                ctx.step_shot = false
                local ok_step, err_step = xpcall(function()
                    if type(step.fn) == "function" then
                        step.fn(T)
                    elseif type(step[1]) == "function" then
                        step[1](T)
                    end
                end, errHandler)
                if not ok_step then
                    failOrSkip(err_step, string.format("[step %d: %s] ", idx - 1, tostring(step.name or "?")))
                else
                    if not step.no_shot and not ctx.step_shot then
                        T.shot(test.name .. "_" .. tostring(step.name or (idx - 1)))
                    end
                    nextStep()
                end
            end)
        end
        nextStep()
    else
        finish("ok", nil)
    end
end

function M.runList(title, tests, aire, config, plugin_dir, on_all_done)
    if running then
        UIManager:show(InfoMessage:new{ text = "Ya hay una ejecución de tests en curso.", timeout = 2 })
        return
    end
    if #tests == 0 then
        UIManager:show(InfoMessage:new{ text = "No hay tests para ejecutar.", timeout = 2 })
        return
    end

    running = true
    cleanupTestStats()
    shot_seq = 0
    if capture_shots then
        shot_dir = getShotDir()
        pcall(rmrf, shot_dir)
        lfs.mkdir(shot_dir)
        logger.warn("Aire/Test: guardando capturas en", shot_dir)
    else
        shot_dir = nil
    end
    local summary_rows, failures, skipped = {}, {}, {}
    local idx = 1

    local function nextTest()
        if idx > #tests then
            running = false
            logger.warn(string.format("Aire/Test: [SUMMARY] %s: %d OK, %d FAIL, %d SKIP, %d capturas",
                title, #summary_rows - #failures - #skipped, #failures, #skipped, shot_seq))
            if on_all_done then on_all_done(summary_rows, failures, skipped) end
            return
        end
        local t = tests[idx]
        idx = idx + 1
        -- Al cerrar el lector, KOReader crea otro gestor de archivos y otro Aire:
        -- cada prueba, con el que esté en uso
        local fm = require("apps/filemanager/filemanager").instance
        aire = fm and fm.aire or aire
        local ok_run, err_run = pcall(runOneTest, t, aire, config, plugin_dir, function(status, err, ms)
            table.insert(summary_rows, { id = t.id, status = status, ms = ms })
            if status == "fail" then
                table.insert(failures, { id = t.id, err = err })
            elseif status == "skip" then
                table.insert(skipped, { id = t.id, err = err })
            end
            UIManager:nextTick(nextTest)
        end)
        if not ok_run then
            -- Fallo del propio runner: no dejar la ejecución colgada
            logger.warn("Aire/Test: error interno ejecutando", t.id, err_run)
            table.insert(summary_rows, { id = t.id, status = "fail", ms = 0 })
            table.insert(failures, { id = t.id, err = "Error interno del runner: " .. tostring(err_run) })
            UIManager:nextTick(nextTest)
        end
    end

    UIManager:nextTick(nextTest)
end

---------------------------------------------------------------------------
-- En el Kindle: hoja para lanzarlas y página con el resultado
---------------------------------------------------------------------------
-- Último resultado de cada prueba: { time, tests = { [id] = { status, err } } }
local function resultsFile()
    return require("luasettings"):open(DataStorage:getSettingsDir() .. "/aire_tests.lua")
end

-- Pruebas por grupos: { { title, tests }, … } y todas seguidas
local function loadGroups(plugin_dir)
    local _all, by_suite = M.loadSuites(plugin_dir)
    local groups, all = {}, {}
    for _i, g in ipairs(GROUPS) do
        local tests = {}
        for _j, suite in ipairs(g) do
            for _k, t in ipairs(by_suite[suite]) do
                table.insert(tests, t)
                table.insert(all, t)
            end
        end
        table.insert(groups, { title = g.title, tests = tests })
    end
    return groups, all
end

-- "57 bien · 2 con fallos · 1 sin pasar"
local function countText(n)
    local parts = { n.ok .. " bien" }
    if n.fail > 0 then table.insert(parts, n.fail .. (n.fail == 1 and " con fallo" or " con fallos")) end
    if n.skip > 0 then table.insert(parts, n.skip .. " sin pasar") end
    return table.concat(parts, " · ")
end

local function count(tests, results)
    local n = { ok = 0, fail = 0, skip = 0 }
    for _i, t in ipairs(tests) do
        local r = results[t.id]
        if r then n[r.status] = n[r.status] + 1 end
    end
    return n
end

local function withStatus(tests, results, status)
    local out = {}
    for _i, t in ipairs(tests) do
        if results[t.id] and results[t.id].status == status then table.insert(out, t) end
    end
    return out
end

local function retryText(n)
    return n == 1 and "Repetir la que falla" or string.format("Repetir las %d con fallos", n)
end

-- Motivo en una frase: la primera línea, sin el paso ni el archivo
local function shortReason(err)
    local line = tostring(err or ""):match("^[^\n]*")
    line = line:gsub("^%[step.-%] ", ""):gsub("^%S-%.lua:%d+: ", "")
    return line ~= "" and line or "Sin detalles"
end

-- tests: las que se acaban de pasar; results: { [id] = { status, err } }
function M.showResults(tests, results, secs, run)
    local AireUI, L, P, Sh = package.loaded.aire_ui, package.loaded.aire_list,
        package.loaded.aire_pages, package.loaded.aire_sheet
    local failed = withStatus(tests, results, "fail")
    local page
    local function start(list)
        page:onClose()
        run(list)
    end
    local function section(ws, text)
        local label = P.label(text)
        label._aire_keep_next = true
        table.insert(ws, label)
    end
    local function cards(ws, title, list, w)
        if #list == 0 then return end
        section(ws, title)
        for _i, t in ipairs(list) do
            local err = results[t.id].err
            local card = L.card({ meta = t.group, title = t.desc or t.name, title_lines = 2,
                sub = shortReason(err), sub_lines = 2, right = { chevron = true }, fit = true }, w)
            table.insert(ws, P.tappable(card, function()
                UIManager:show(require("ui/widget/textviewer"):new{
                    title = t.desc or t.name,
                    text = t.id .. "\n\n" .. tostring(err),
                })
            end))
        end
    end
    page = P.Page:new{
        title = "Resultado",
        subtitle = countText(count(tests, results)) .. " · " .. AireUI.duration(secs, true),
        in_reader = true, -- se abre desde un menú: sin dock
        build = function(_page, w, h)
            local ws = {}
            cards(ws, "Con fallos", failed, w)
            local buttons = {}
            if #failed > 0 then
                table.insert(buttons, { text = retryText(#failed), primary = true,
                    callback = function() start(failed) end })
            end
            table.insert(buttons, { text = "Pasar todas", callback = function() start() end })
            table.insert(ws, Sh.buttons(buttons, w))
            cards(ws, "Sin pasar", withStatus(tests, results, "skip"), w)
            section(ws, "Por partes")
            for _i, g in ipairs(GROUPS) do
                local own = {}
                for _j, t in ipairs(tests) do
                    if t.group == g.title then table.insert(own, t) end
                end
                if #own > 0 then
                    local row = L.row({ key = g.title, key_main = true,
                        value = string.format("%d de %d", count(own, results).ok, #own) }, w)
                    row._aire_gap = 0
                    table.insert(ws, row)
                end
            end
            return P.packPages(ws, h)
        end,
    }
    return page:show()
end

-- "hoy, 13:58" | "ayer, 9:05" | "28 dic, 21:10"
local function whenText(t)
    local day = os.date("%Y%m%d", t)
    local clock = os.date("%H:%M", t)
    if day == os.date("%Y%m%d") then return "hoy, " .. clock end
    if day == os.date("%Y%m%d", os.time() - 86400) then return "ayer, " .. clock end
    return os.date("%d/%m/%Y, ", t) .. clock
end

-- saved: { time, tests } del último resultado (por defecto, el guardado)
function M.showMenu(aire, config, plugin_dir, saved)
    local Sh = package.loaded.aire_sheet
    local groups, all = loadGroups(plugin_dir)
    local file
    if not saved then
        file = resultsFile()
        saved = { time = file:readSetting("time"), tests = file:readSetting("tests") or {} }
    end

    local function run(tests)
        tests = tests or all
        local t0 = time.monotonic()
        M.runList("Pruebas", tests, aire, config, plugin_dir, function(rows, failures, skipped)
            local results = {}
            for _i, row in ipairs(rows) do results[row.id] = { status = row.status } end
            for _i, f in ipairs(failures) do results[f.id].err = f.err end
            for _i, k in ipairs(skipped) do results[k.id].err = k.err end
            for id, res in pairs(results) do saved.tests[id] = res end
            if file then
                file:saveSetting("time", os.time())
                file:saveSetting("tests", saved.tests)
                file:flush()
            end
            M.showResults(tests, results, math.max(1, math.floor(time.to_s(time.since(t0)))), run)
        end)
    end

    local failed = withStatus(all, saved.tests, "fail")
    local last = saved.time and string.format("Última vez: %s · %s", whenText(saved.time), countText(count(all, saved.tests)))
        or "Todavía no se han pasado"
    local sheet
    local function start(tests)
        return function()
            sheet:close()
            run(tests)
        end
    end
    sheet = Sh.Sheet:new{ content = function(w)
        local buttons = { { text = string.format("Pasar todas (%d)", #all), primary = true, callback = start(all) } }
        if #failed > 0 then
            table.insert(buttons, { callback = start(failed),
                text = #failed == 1 and "Solo la que falla" or string.format("Solo las %d con fallos", #failed) })
        end
        local parts = {}
        for _i, g in ipairs(groups) do
            table.insert(parts, { text = g.title, callback = start(g.tests) })
        end
        return require("ui/widget/verticalgroup"):new{
            align = "left",
            Sh.header("Pruebas automáticas", { last }, w),
            Sh.buttons(buttons, w),
            Sh.separator(w),
            Sh.section("Solo una parte", w),
            Sh.choices(parts, w, { columns = 2 }),
        }
    end }
    UIManager:show(sheet)
    return sheet
end

return M
