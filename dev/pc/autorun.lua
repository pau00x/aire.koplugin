--[[
    aire.koplugin/dev/pc/autorun.lua
    Parche de usuario de KOReader: lo copia dev/pc/run.sh en la carpeta patches/
    de los datos del PC. Con AIRE_TESTS lanza la suite al arrancar, guarda el
    informe en AIRE_REPORT y cierra KOReader. Nunca se usa en el Kindle.
      AIRE_TESTS=all            todas las pruebas
      AIRE_TESTS=kindle         las que se ofrecen en el Kindle
      AIRE_TESTS=speed          medir la velocidad (speed.lua)
      AIRE_TESTS=units,grid     las que contengan alguno de esos textos
                                (con ^ delante, las que empiecen por él)
    Con AIRE_INDEX lee portadas y datos de todos los libros y cierra; con
    AIRE_README (la carpeta de los libros) hace las capturas del README.
--]]
local wanted = os.getenv("AIRE_TESTS")
local index = os.getenv("AIRE_INDEX")
local readme = os.getenv("AIRE_README")
if not index and not readme and (not wanted or wanted == "") then return end

-- Como el Kindle: sin teclado físico (KOReader pondría una letra delante de
-- cada fila de las listas y no enseñaría el teclado en pantalla)
local Device = require("device")
local function no() return false end
Device.hasKeyboard, Device.hasDPad, Device.hasKeys = no, no, no

local UIManager = require("ui/uimanager")
local logger = require("logger")
local userpatch = require("userpatch")

local function finish(lines, code)
    local f = io.open(os.getenv("AIRE_REPORT") or "aire-report.txt", "w")
    if f then
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end
    UIManager:quit(code)
end

local function matches(id)
    if wanted == "all" then return true end
    if wanted == "speed" then return false end
    if wanted == "kindle" then return id:sub(1, 8) ~= "screens/" end
    for part in wanted:gmatch("[^,]+") do
        if part:sub(1, 1) == "^" then
            if id:sub(1, #part - 1) == part:sub(2) then return true end
        elseif id:find(part, 1, true) then
            return true
        end
    end
    return false
end

-- Lo mismo que hace KOReader en segundo plano al ver una carpeta, de una vez
local function indexBooks()
    local BIM = require("bookinfomanager")
    local DocumentRegistry = require("document/documentregistry")
    local DocSettings = require("docsettings")
    local util = require("util")
    local dom_version = require("document/credocument"):engineInit().getLatestDomVersion()
    local ok_count, bad = 0, {}
    util.findFiles(G_reader_settings:readSetting("home_dir"), function(path)
        if path:find("%.sdr/") or not DocumentRegistry:hasProvider(path) then return end
        local ok, done = pcall(BIM.extractBookInfo, BIM, path, { max_cover_w = 600, max_cover_h = 900 })
        if ok and done then ok_count = ok_count + 1 else table.insert(bad, path:match("[^/]+$")) end
        -- Sin esta versión, KOReader cree que el libro se empezó hace años y
        -- propone actualizarlo al abrirlo
        if path:match("%.epub$") and DocSettings:hasSidecarFile(path) then
            local settings = DocSettings:open(path)
            settings:saveSetting("cre_dom_version", dom_version)
            settings:flush()
        end
    end)
    local lines = { string.format("Portadas y datos: %d libros", ok_count) }
    for _i, name in ipairs(bad) do table.insert(lines, "  sin datos: " .. name) end
    finish(lines, 0)
end

local function start()
    if index then return indexBooks() end
    local fm = require("apps/filemanager/filemanager").instance
    local aire = fm and fm.aire
    if not aire then return finish({ "ERROR: Aire no se ha cargado" }, 2) end
    local config = userpatch.getUpValue(aire.isHomeVisible, "config")
        or userpatch.getUpValue(aire.init, "config")
    if not config then return finish({ "ERROR: no encuentro los ajustes de Aire" }, 2) end

    -- Avisos del primer arranque de KOReader: fuera antes de empezar
    local notices = {}
    for _i, w in ipairs(UIManager._window_stack) do
        if w.widget ~= fm then table.insert(notices, w.widget) end
    end
    for _i, widget in ipairs(notices) do UIManager:close(widget) end

    local dir = aire.path
    if readme then
        local out = require("datastorage"):getFullDataDir() .. "/screenshots/aire_readme"
        require("util").makePath(out)
        return dofile(dir .. "/dev/pc/readme_shots.lua")(aire, config, readme, out, function(err)
            finish({ err and "ERROR: " .. err or "Capturas hechas" }, err and 2 or 0)
        end)
    end
    local runner = dofile(dir .. "/dev/test_runner.lua")
    local tests = {}
    if wanted == "speed" then
        table.insert(tests, dofile(dir .. "/dev/speed.lua").test())
    end
    for _i, t in ipairs((runner.loadSuites(dir))) do
        if matches(t.id) then table.insert(tests, t) end
    end
    if #tests == 0 then return finish({ "ERROR: ninguna prueba coincide con " .. wanted }, 2) end

    if wanted == "kindle" then
        -- Allí se lanzan desde la hoja, abierta con el menú de arriba
        fm.menu:onShowMenu()
        local sheet = runner.showMenu(aire, config, dir, { tests = {} })
        fm.menu:onCloseFileManagerMenu()
        sheet:close()
    end
    runner.runList("Aire", tests, aire, config, dir, function(rows, failures, skipped)
        local lines = { string.format("%d OK, %d FAIL, %d SKIP",
            #rows - #failures - #skipped, #failures, #skipped) }
        for _i, f in ipairs(failures) do
            table.insert(lines, "\nFAIL " .. f.id .. "\n" .. tostring(f.err))
        end
        for _i, s in ipairs(skipped) do
            table.insert(lines, "\nSKIP " .. s.id .. ": " .. tostring(s.err))
        end
        finish(lines, #failures > 0 and 1 or 0)
    end)
end

UIManager:scheduleIn(2, function()
    local ok, err = xpcall(start, debug.traceback)
    if not ok then
        logger.warn("Aire/Test: error al arrancar la suite", err)
        finish({ "ERROR: " .. tostring(err) }, 2)
    end
end)
