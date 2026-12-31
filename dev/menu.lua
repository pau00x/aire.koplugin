--[[
    aire.koplugin/dev/menu.lua
    Advanced -> Tests menu. Only included in the dev build; menu.lua
    loads it if test tools are present.
    dofile(...)(self, Aire, ctx) -> menu entry
--]]

return function(self, Aire, ctx)
    local UIManager = require("ui/uimanager")
    local logger = require("logger")
    local _ = require("gettext")
    local config = ctx.config

    -- (once per session: knows if tests are already running)
    local function getRunner()
        local runner = package.loaded.aire_test_runner
        if not runner then
            local ok, res = pcall(dofile, ctx.PLUGIN_DIR .. "/dev/test_runner.lua")
            if not ok then logger.warn("Aire/Dev: error cargando test_runner:", res) return nil end
            runner = res
            package.loaded.aire_test_runner = runner
        end
        return runner
    end

    local function showTests()
        local runner = getRunner()
        if runner then runner.showMenu(self, config, ctx.PLUGIN_DIR) end
    end

    -- Timings for each screen with real books and stats (speed.lua)
    local function measureSpeed()
        local runner = getRunner()
        if not runner then return end
        local speed = dofile(ctx.PLUGIN_DIR .. "/dev/speed.lua")
        local results
        runner.runList("Velocidad", { speed.test(function(res) results = res end) }, self, config, ctx.PLUGIN_DIR,
            function(_rows, failures)
                if results then return speed.showResults(results) end
                UIManager:show(require("ui/widget/textviewer"):new{
                    title = "No se ha podido medir",
                    text = tostring(failures[1] and failures[1].err),
                })
            end)
    end

    -- Fake books, widgets, and stats, all at once
    local function hasDemo() return config.demo or config.demo_widgets or config.demo_stats end
    local function toggleDemo()
        local on = not hasDemo()
        config.demo, config.demo_widgets, config.demo_stats = on, on, on
        ctx.saveConfig()
        if self.closeGridViews then self:closeGridViews() end
        self._gv = nil -- reload views
        self:apply()
        UIManager:setDirty(self.ui, "ui")
    end

    -- Everything Aire draws, with fake data: swipe moves from one to the next
    local function showGalleries()
        local function item(text, fn_name)
            return { text = text, callback = function()
                local tools = Aire.getTestTools(Aire)
                UIManager:nextTick(function() tools[fn_name](self) end)
            end }
        end
        package.loaded.aire_sheet.showChoices{
            title = "Galería de pantallas",
            groups = { { items = {
                item("Widgets de Inicio", "showWidgetGallery"),
                item("Pantallas completas", "showFullscreenGallery"),
                item("Hojas", "showSheetGallery"),
                item("Ventanas flotantes", "showFloatingGallery"),
            } } },
        }
    end

    -- What Aire logged in crash.log (warnings and errors), without having to
    -- copy the file to a computer
    local function showWarnings()
        local lines = {}
        local fh = io.open(require("datastorage"):getDataDir() .. "/crash.log", "r")
        if fh then
            for line in fh:lines() do
                if line:find("Aire/", 1, true) and not line:find("Aire/Test", 1, true)
                        and (line:find(" WARN ", 1, true) or line:find(" ERROR ", 1, true)) then
                    table.insert(lines, line)
                    if #lines > 60 then table.remove(lines, 1) end
                end
            end
            fh:close()
        end
        UIManager:show(require("ui/widget/textviewer"):new{
            title = "Avisos de Aire",
            text = #lines > 0 and table.concat(lines, "\n") or "No hay ningún aviso.",
        })
    end

    return {
        text = _("Tests"),
        sub_item_table = {
            { text = "Pruebas automáticas…", callback = function() UIManager:nextTick(showTests) end },
            { text = "Medir la velocidad", callback = function() UIManager:nextTick(measureSpeed) end },
            { text = "Datos inventados", checked_func = hasDemo, callback = toggleDemo },
            { text = "Galería de pantallas…", callback = function() UIManager:nextTick(showGalleries) end },
            { text = "Avisos de Aire (crash.log)", callback = showWarnings },
            {
                -- Updates (views/update_sheet.lua): makes the published version
                -- count as newer so everything can be tested, including installing it
                text = "Probar una actualización",
                checked_func = function() return ctx.update and ctx.update.fakeVersion() ~= nil end,
                callback = function()
                    if not ctx.update then return end
                    ctx.update.setFakeVersion(not ctx.update.fakeVersion() and "0.0.1" or nil)
                end,
            },
        },
    }
end
