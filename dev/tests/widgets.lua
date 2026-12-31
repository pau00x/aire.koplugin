--[[
    aire.koplugin/dev/tests/widgets.lua
    Tests de widgets de Inicio: tandas demo en Inicio (todos los widgets con
    datos), presets, modo edición, picker y opciones.
--]]


return {
    {
        name = "reading_widgets",
        desc = "Los widgets de lectura y de nube, con datos y sin ellos",
        run = function(T)
            local Device = require("device")
            local BookList = require("ui/widget/booklist")
            local file = T.plugin_dir .. "/dev/fixtures/aire_test.epub"
            local ui = { statistics = {}, vocabbuilder = {} }
            local action, level, word, closed
            local function mark(name) return function() action = name end end
            local fake = {
                ui = ui, showStatsView = mark("stats"), editDailyGoal = mark("daily"), editYearlyGoal = mark("yearly"),
                showCalendarView = mark("calendar"), showInProgressView = mark("started"),
                showGridView = function(self, view) action = view end,
                showRecapView = function(self, period) action = period end,
                getStartedBooks = function() return {} end,
                getCurrentMonthStats = function() return { read_days = 0 }, "December" end,
                getQuickStats = function() return {} end,
            }
            local cfg = { stats_goal_daily_min = 0, stats_goal_yearly_books = 0 }
            local power = { frontlightWarmth = function() return level end, fl_warmth_max = 24,
                toNativeWarmth = function(self, v) return v * 24 / 100 end }
            local W = dofile(T.plugin_dir .. "/views/widgets/catalog.lua")({
                config = cfg, saveConfig = function() end, refreshSoon = mark("refresh"),
                openBook = mark("open"), bookSheet = mark("sheet"),
                docProps = function() return { title = "Aire" } end,
                Parts = { fmtDuration = package.loaded.aire_ui.duration, powerd = function() return power end,
                    fire = function(name) action = name end, fileExists = function(path) return path == file end },
            }).W
            local settings = { lastfile = file }
            T.patch(G_reader_settings, "saveSetting", function(self, k, v) settings[k] = v end)
            T.patch(G_reader_settings, "readSetting", function(self, k, default) return settings[k] or default end)
            local hist = {}
            T.patch(require("readhistory"), "hist", hist)
            T.patch(BookList, "getBookStatus", function() return "abandoned" end)
            T.patch(BookList, "getBookInfo", function() return { pages = 400, percent_finished = 0.5 } end)
            T.patch(Device, "hasNaturalLight", function() return level ~= nil end)
            T.patch(require("lua-ljsqlite3/init"), "open", function(path, mode)
                local stmt = { bind = function() end, step = function() return word end, close = function() end }
                return { prepare = function() return stmt end, close = function() closed = mode end }
            end)
            for _i, id in ipairs({ "started", "time_left", "on_hold", "calendar", "warmth", "word", "cloud" }) do
                local d = W[id].data(fake, {})
                T.eq(d.value, "—", id)
                T.ok(d.sub, id)
                W[id].tap(fake, d, {})
                T.eq(action, id == "calendar" and id or nil, id)
                action = nil
            end
            T.eq(closed, "ro")
            T.ok(not W.cloud.cond(fake))
            local function check(id, value, tap, hold, opts)
                local w = W[id]
                opts = opts or {}
                T.ok(not w.cond or w.cond(fake), id)
                local d = w.data(fake, opts)
                -- (sin las marcas de dirección de los tiempos en árabe, hebreo y persa)
                if value then T.eq((d.value:gsub("\226\129[\166-\169]", "")), value, id) end
                action = nil
                w.tap(fake, d, opts)
                T.eq(action, tap, id)
                if hold then
                    action = nil
                    w.hold(fake, d, opts)
                    T.eq(action, hold, id)
                end
                return d
            end
            local year = {}
            W.goal.options(year, function(k, v) year[k] = v end)[2].callback()
            T.eq(year.goal, "yearly")
            check("goal", nil, "daily", "daily")
            check("goal", nil, "yearly", "yearly", year)
            cfg.stats_goal_daily_min, cfg.stats_goal_yearly_books = 30, 24
            fake.getFinishedBooks = function() return { { finished_year = os.date("%Y") } } end
            fake.getQuickStats = function()
                return { today_secs = 1320, streak = 23, week_total = 16800,
                    current = { file = file, read_secs = 6000, read_pages = 100 } }
            end
            fake.getStartedBooks = function() return { { file = file }, { file = file }, { file = file } } end
            fake.getCurrentMonthStats = function() return { read_days = 25, secs = 85260 }, "December" end
            hist[1] = { file = file, time = os.time() - 21 * 86400 }
            level, word = 50, { "efímero", "Aire" }
            ui.vocabbuilder.onShowVocabBuilder = mark("vocab")
            ui.cloudstorage = { servers = { { type = "dropbox", name = "Dropbox", url = "/Books" } },
                providers = { dropbox = {} } }
            T.patch(package.loaded, "cloudstorage", { new = function()
                return { paths = {}, openCloudServer = mark("cloud") }
            end })
            ui.opds = { servers = { { title = "Standard Ebooks", url = "test" } }, onShowOPDSCatalog = function() end,
                opds_browser = { item_table = { {}, { text = "Standard Ebooks" } },
                    onMenuSelect = function(self, item) action = item.text end } }
            local data = {}
            data.started = check("started", "3", "started", "sheet")
            T.eq(#data.started.covers, 2)
            data.goal = check("goal", "22 min", "stats", "daily")
            data.year = check("goal", nil, "finished", "yearly", year)
            T.eq(cfg.fin_filter, "year")
            data.time_left = check("time_left", "3 h 20 min", "open", "sheet")
            data.on_hold = check("on_hold", nil, "open", "sheet")
            data.calendar = check("calendar", "23 h 41 min", "calendar", "month")
            data.warmth = check("warmth", "12", "ShowFlDialog", "ShowFlDialog")
            data.word = check("word", word[1], "refresh", "vocab")
            data.cloud = check("cloud", nil, "cloud")
            local source = {}
            T.patch(require("apps/filemanager/filemanager"), "instance", ui)
            local rows = W.cloud.options(source, function(k, v) source[k] = v end)
            T.ok(rows[1].checked)
            rows[2].callback()
            T.eq(source.source, "opds:Standard Ebooks")
            data.opds = check("cloud", nil, "Standard Ebooks", nil, source)
            T.eq(data.opds.title, "Standard Ebooks")
            ui.statistics, ui.vocabbuilder, ui.opds, ui.cloudstorage, level = nil, nil, nil, nil, nil
            for _i, id in ipairs({ "goal", "time_left", "calendar", "word", "cloud", "warmth" }) do
                T.ok(not W[id].cond(fake), id)
            end

            -- Comparar los dos tamaños con los mismos datos, sin abrir libros.
            local manager = require("ui/uimanager")
            local screen = Device.screen
            local width, height = math.floor(screen:getWidth() * 0.23), math.floor(screen:getHeight() / 6)
            local bb = require("ffi/blitbuffer")
            local cover = bb.new(60, 90, bb.TYPE_BB8)
            cover:fill(bb.COLOR_GRAY)
            fake.getWidgetCover = function() return cover end
            T.cleanup(function() cover:free() end)
            for page, ids in ipairs({ { "started", "goal", "year", "time_left", "on_hold" },
                    { "calendar", "warmth", "word", "cloud", "opds" } }) do
                local group = require("ui/widget/verticalgroup"):new{}
                for _i, key in ipairs(ids) do
                    local id = key == "year" and "goal" or key == "opds" and "cloud" or key
                    fake._demo_widget_data = function() return data[key] end
                    table.insert(group, require("ui/widget/horizontalgroup"):new{
                        T.aire.buildWidgetCell(fake, { id = id }, "L", width * 2, height),
                        T.aire.buildWidgetCell(fake, { id = id }, "S", width, height),
                    })
                end
                local panel = require("ui/widget/container/framecontainer"):new{ background = bb.COLOR_WHITE, group }
                manager:show(panel)
                T.shot("reading_widgets_" .. page)
                manager:close(panel)
            end

            G_reader_settings:saveSetting("aire", { home_widgets = {
                ["1:1"] = { id = "goal", goal = year.goal }, ["1:2"] = { id = "cloud", source = source.source },
            } })
            local saved = dofile(T.plugin_dir .. "/core/config.lua").load().home_widgets
            T.eq(saved["1:1"].goal, year.goal)
            T.eq(saved["1:2"].source, source.source)
        end,
    },
    {
        name = "home_demo_widgets",
        desc = "Inicio con todos los widgets",
        run = function(T)
            local aire = T.aire
            T.config.demo_widgets = true
            T.config.big_clock = false
            T.config.home_widgets = {}
            local tools = aire:getTestTools()
            local fake, count = tools.fakeWidgetData, 0
            T.patch(tools, "fakeWidgetData", function(...)
                count = count + 1
                return fake(...)
            end)
            aire:showHome()
            T.ok(aire:isHomeVisible(), "Inicio debe estar visible")
            T.ok(count > 0, "Carga datos de los widgets de prueba")
            T.widgetVisible(aire.ui[1], "Inicio con widgets")
            T.shot("home_demo_widgets")
        end,
    },
    {
        name = "widget_presets",
        desc = "Cada conjunto de widgets ya preparado",
        run = function(T)
            local aire = T.aire
            if not (aire.getWidgetPresets and aire.applyWidgetPreset) then T.skip("Presets no disponibles") end
            local presets = aire:getWidgetPresets()
            local previous = T.config.home_widgets
            T.eq(aire:applyWidgetPreset("inexistente"), false)
            T.eq(T.config.home_widgets, previous, "Un preset desconocido conserva los widgets")
            T.ok(#presets >= 4, "Debe haber al menos 4 presets")
            T.config.demo_widgets = false
            T.config.big_clock = false
            local steps = {
                {
                    name = "fresh_install_default",
                    no_shot = true,
                    wait = 0.08,
                    fn = function()
                        T.config.home_widgets = nil -- como una instalación nueva
                        aire.view = "home"
                        aire:apply()
                        require("ui/uimanager"):setDirty("all", "ui")
                        local hw = T.config.home_widgets
                        T.ok(type(hw) == "table" and hw["1:1"] and hw["1:1"].id == "next_series",
                            "La primera instalación debe usar el preset Lector")
                    end,
                },
            }
            for _i, p in ipairs(presets) do
                table.insert(steps, {
                    name = "preset_" .. p.id,
                    wait = 0.08,
                    fn = function()
                        T.ok(aire:applyWidgetPreset(p.id), "applyWidgetPreset(" .. p.id .. ")")
                        aire.view = "home"
                        aire:apply()
                        local hw = T.config.home_widgets
                        if p.id == "empty" then
                            T.eq(next(hw), nil)
                        else
                            T.ok(next(hw), "El preset contiene widgets")
                        end
                        T.widgetVisible(aire.ui and aire.ui[1], "Inicio con el preset " .. p.id)
                    end,
                })
            end
            return steps
        end,
    },
    {
        name = "edit_mode_picker_and_options",
        desc = "Editar Inicio: añadir un widget y cambiar sus opciones",
        run = function(T)
            local aire = T.aire
            local base = T.windowCount()
            T.config.home_widgets = T.config.home_widgets or {}
            local first_key = nil
            for k, v in pairs(T.config.home_widgets) do
                if type(k) == "string" and k:match("^%d+:%d+$") and type(v) == "table" and v.id
                        and (not first_key or k < first_key) then -- (siempre la misma celda)
                    first_key = k
                end
            end
            if not first_key then
                first_key = "1:1"
                T.config.home_widgets[first_key] = { id = "today", span = 1 }
            end

            return {
                {
                    name = "enable_edit_mode",
                    fn = function()
                        aire:setWidgetsEdit(true)
                        T.ok(aire._widgets_edit == true, "_widgets_edit debe ser true")
                        T.widgetVisible(aire.ui and aire.ui[1], "Home en modo edición debe renderizar")
                    end,
                },
                {
                    name = "open_and_close_widget_picker",
                    fn = function()
                        aire:showWidgetPicker(first_key)
                        T.checkModal("widgets_picker", base)
                    end,
                },
                {
                    name = "open_and_close_widget_options",
                    fn = function()
                        aire:showWidgetOptions(first_key)
                        T.checkModal("widgets_options", base)
                    end,
                },
                {
                    name = "open_and_close_card_options",
                    fn = function()
                        if aire.showCardOptions then
                            aire:showCardOptions()
                            T.checkModal("widgets_card_options", base)
                        else
                            T.noShot()
                        end
                    end,
                },
                {
                    name = "disable_edit_mode",
                    no_shot = true,
                    fn = function()
                        aire:setWidgetsEdit(false)
                        T.ok(not aire._widgets_edit, "_widgets_edit debe volver a nil/false")
                    end,
                },
            }
        end,
    },
}
