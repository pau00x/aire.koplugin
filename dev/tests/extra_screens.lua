--[[
    aire.koplugin/dev/tests/extra_screens.lua
    Tests de variantes de configuración de Inicio y pantallas adicionales de styles/.
--]]

local UIManager = require("ui/uimanager")

local function checkModal(T, label, base_windows)
    T.checkModal(label, base_windows)
end

return {
    {
        name = "home_config_variants",
        desc = "Inicio con reloj grande, iconos de estado y Librería mezclada",
        run = function(T)
            local aire = T.aire
            return {
                {
                    name = "big_clock_off",
                    fn = function()
                        T.config.big_clock = false
                        aire:showHome()
                        T.widgetVisible(aire.ui and aire.ui[1], "Home sin reloj grande debe renderizar")
                    end,
                },
                {
                    name = "big_clock_on",
                    fn = function()
                        T.config.big_clock = true
                        aire:showHome()
                        T.widgetVisible(aire.ui and aire.ui[1], "Home con reloj grande debe renderizar")
                    end,
                },
                {
                    name = "library_mixed_false",
                    fn = function()
                        T.config.demo = true
                        T.config.lib_mixed = false
                        aire:showGridView("library")
                        T.widgetVisible(aire.ui and aire.ui[1], "Librería con lib_mixed=false debe renderizar")
                    end,
                },
                {
                    name = "topbar_all_status",
                    fn = function()
                        T.config.status = { ssh = true, memory = true, wifi = true, frontlight = true, battery = true, update = true }
                        aire:showHome()
                        T.widgetVisible(aire.ui and aire.ui[1], "Home con todos los indicadores de barra superior")
                    end,
                },
            }
        end,
    },
    {
        name = "textviewer_long_synopsis",
        desc = "Una sinopsis muy larga cabe en la pantalla",
        run = function(T)
            local base = T.windowCount()
            local long_text = string.rep("Sinopsis de prueba para verificar el TextViewer restilizado por Aire. ", 25)
            UIManager:show(require("ui/widget/textviewer"):new{
                title = "Sinopsis de prueba",
                text = long_text,
            })
            checkModal(T, "TextViewer", base)
        end,
    },
    {
        name = "top_touchmenu_open_close",
        desc = "Abrir y cerrar el menú de arriba",
        run = function(T)
            local aire = T.aire
            local fm = aire.ui
            if not (fm and fm.menu and fm.menu.onShowMenu) then
                T.skip("FileManager menu no disponible")
            end
            local base = T.windowCount()
            fm.menu:onShowMenu()
            T.checkModal("TouchMenu (FileManager)", base, os.getenv("AIRE_TMP"))
        end,
    },
    {
        name = "folder_shortcuts_dialog",
        desc = "Abrir y cerrar los atajos de carpetas",
        run = function(T)
            local fm = T.aire.ui
            if not (fm and fm.folder_shortcuts and fm.folder_shortcuts.onShowFolderShortcutsDialog) then
                T.skip("FolderShortcuts no disponible")
            end
            local base = T.windowCount()
            fm.folder_shortcuts:onShowFolderShortcutsDialog()
            checkModal(T, "FolderShortcuts", base)
        end,
    },
    {
        name = "sort_widget",
        desc = "Ordenar una lista (colecciones, por ejemplo)",
        run = function(T)
            local SortWidget = require("ui/widget/sortwidget")
            local items = {}
            for i = 1, 14 do table.insert(items, { text = "Colección de prueba " .. i }) end
            local base = T.windowCount()
            local sw = SortWidget:new{ title = "Ordenar colecciones", item_table = items, callback = function() end }
            UIManager:show(sw)
            T.ok(sw.pages and sw.pages >= 1, "SortWidget calcula sus páginas")
            sw.marked = 2
            sw:_populateItems()
            checkModal(T, "SortWidget", base)
        end,
    },
    {
        name = "statistics_plugin_calendar_and_progress",
        desc = "Calendario y progreso de lectura de KOReader",
        run = function(T)
            local fm = T.aire.ui
            local stats = fm and fm.statistics
            if not stats then T.skip("Plugin Statistics no disponible") end
            local base = T.windowCount()

            T.ok(stats.onShowCalendarView and stats.onShowReaderProgress, "Calendario y progreso disponibles")
            if stats.onShowCalendarView then
                T.patch(stats, "getReadBookByDay", function() return {} end)
                stats:onShowCalendarView()
                checkModal(T, "Statistics_Calendar_empty", base)

                local ym = os.date("%Y-%m")
                T.patch(stats, "getReadBookByDay", function()
                    return {
                        [ym .. "-03"] = { { id = 1, duration = 1800, pages = 24, title = "Libro A" } },
                        [ym .. "-07"] = { { id = 2, duration = 4200, pages = 55, title = "Libro B" } },
                        [ym .. "-12"] = { { id = 1, duration = 900, pages = 12, title = "Libro A" } },
                        [ym .. "-15"] = { { id = 3, duration = 5400, pages = 72, title = "Libro C" } },
                    }
                end)
                stats:onShowCalendarView()
                checkModal(T, "Statistics_Calendar_filled", base)
            end
            if stats.onShowReaderProgress then
                T.patch(stats, "getReadingProgressStats", function() return nil end)
                stats:onShowReaderProgress()
                T.eq(T.topWindow().dates, nil, "Aviso sin lecturas")
                checkModal(T, "ReaderProgress_empty", base)

                local dates = { { 48, 4500, os.date("%Y-%m-%d") } }
                T.patch(stats, "getReadingProgressStats", function() return dates end)
                T.patch(stats, "getTodayBookStats", function() return 4500, 48 end)
                stats:onShowReaderProgress()
                T.eq(T.topWindow().dates, dates, "Progreso con lecturas")
                T.eq(tonumber(T.topWindow().today_pages), 48)
                checkModal(T, "ReaderProgress_filled", base)
            end
        end,
    },
    {
        name = "collections_select_list",
        desc = "Elegir las colecciones de un libro",
        run = function(T)
            local fm = T.aire.ui
            local coll = fm and fm.collections
            if not (coll and coll.onShowCollList) then T.skip("FileManagerCollection no disponible") end
            local base = T.windowCount()
            -- Un archivo que no está en ninguna colección: no se guarda nada (no se confirma)
            coll:onShowCollList("/tmp/aire_test_books/no_existe.epub", function() end)
            checkModal(T, "Collections_select", base)
            coll.selected_collections = nil
        end,
    },
    {
        name = "keyvaluepage_styles",
        desc = "Pantallas de datos: estadísticas, gestos…",
        run = function(T)
            local KeyValuePage = require("ui/widget/keyvaluepage")
            local base = T.windowCount()
            UIManager:show(KeyValuePage:new{
                title = "Estadísticas de prueba",
                value_align = "right",
                kv_pairs = {
                    { "Lectura", "" },
                    { "Tiempo leído", "3 h 25 min" },
                    { "Páginas leídas", "212" },
                    { "Velocidad media", "1 min 05 s / pág.", separator = true },
                    { "Por periodos", "" },
                    { "Libros por semana", "", callback = function() end },
                    { "Libros por mes", "", callback = function() end },
                },
            })
            checkModal(T, "KeyValuePage_styles", base)
        end,
    },
    {
        name = "statistics_time_range_and_timeline",
        desc = "Intervalo de tiempo y línea de tiempo de hoy",
        run = function(T)
            local fm = T.aire.ui
            local stats = fm and fm.statistics
            if not stats then T.skip("Plugin Statistics no disponible") end
            local base = T.windowCount()
            T.ok(stats.onShowTimeRange, "Intervalo disponible")
            if stats.onShowTimeRange then
                stats:onShowTimeRange()
                T.checkModal("Statistics_TimeRange", base, os.getenv("AIRE_TMP"))
            end
            local ok_cv, CalendarView = pcall(require, "calendarview")
            if ok_cv and CalendarView.showCalendarDayView then
                T.patch(stats, "getBooksFromPeriod", function()
                    return {
                        { "El archivo de las tormentas", "1:05:00 (62 pages)", book_id = 1, duration = 3900 },
                        { "Libro de prueba", "25:00 (24 pages)", book_id = 2, duration = 1500 },
                    }
                end)
                T.patch(stats, "getReadingDurationBySecond", function()
                    return {
                        [1] = { periods = { { start = 8 * 3600 + 600, finish = 9 * 3600 + 1200 },
                                            { start = 21 * 3600, finish = 21 * 3600 + 1800 } } },
                        [2] = { periods = { { start = 13 * 3600 + 300, finish = 13 * 3600 + 1800 } } },
                    }
                end)
                CalendarView:showCalendarDayView(stats)
                checkModal(T, "Statistics_TodayTimeline", base)
            end
        end,
    },
    {
        name = "gesture_overview",
        desc = "Resumen de gestos",
        run = function(T)
            local fm = T.aire.ui
            local ges = fm and fm.gestures
            if not (ges and ges.onShowGestureOverview) then T.skip("Plugin Gestures no disponible") end
            local base = T.windowCount()
            ges:onShowGestureOverview()
            T.checkModal("GestureOverview", base, os.getenv("AIRE_TMP"))
        end,
    },
    {
        name = "vocab_builder_screen",
        desc = "Vocabulario, vacío y con palabras",
        run = function(T)
            local fm = T.aire.ui
            local vocab = fm and fm.vocabbuilder
            if not (vocab and vocab.onShowVocabBuilder) then
                T.skip("VocabularyBuilder no disponible")
            end
            local userpatch = require("userpatch")
            local fn = type(vocab._aire_orig_onShowVocabBuilder) == "function" and vocab._aire_orig_onShowVocabBuilder
                or (type(vocab.onShowVocabBuilder) == "function" and vocab.onShowVocabBuilder)
            local VBW = fn and userpatch.getUpValue(fn, "VocabularyBuilderWidget") or nil
            local base = T.windowCount()

            if not VBW then
                vocab:onShowVocabBuilder()
                local mt = vocab.widget and getmetatable(vocab.widget)
                VBW = mt and mt.__index
                if T.windowCount() > base then
                    require("ui/uimanager"):close(T.topWindow())
                end
            end

            if VBW and VBW.getVocabItems then
                T.patch(VBW, "getVocabItems", function() return {} end)
            end
            vocab:onShowVocabBuilder()
            checkModal(T, "VocabularyBuilder_empty", base)

            if VBW and VBW.getVocabItems then
                local now = os.time()
                local words = {
                    "efímero", "resiliencia", "serendipia", "inefable", "melancolía",
                    "alba", "crepúsculo", "bruma", "vértigo", "sosiego",
                    "quimera", "umbral", "alborada", "cadencia",
                }
                T.patch(VBW, "getVocabItems", function()
                    local all = {}
                    for i, word in ipairs(words) do
                        table.insert(all, {
                            id = i,
                            word = word,
                            book_title = "Libro de prueba",
                            review_count = (i % 4) + 1,
                            streak_count = i % 3,
                            due_time = now - i * 120,
                            prev_review_time = now - 3600 * i,
                            callback = function() end,
                            got_it_callback = function() end,
                            forgot_callback = function() end,
                            remove_callback = function() end,
                        })
                    end
                    return all
                end)
                vocab:onShowVocabBuilder()
                checkModal(T, "VocabularyBuilder_filled", base)
            end
        end,
    },
    {
        name = "tests_menu",
        desc = "Este menú de pruebas, su hoja y el resultado",
        run = function(T)
            local dev = dofile(T.plugin_dir .. "/dev/menu.lua")(T.aire, T.aire, {
                config = T.config, saveConfig = function() end, PLUGIN_DIR = T.plugin_dir })
            local menu = T.aire.ui.menu
            local base = T.windowCount()
            menu:onShowMenu()
            menu.menu_container[1]:onMenuSelect(dev)
            checkModal(T, "tests_menu", base)

            local runner = dofile(T.plugin_dir .. "/dev/test_runner.lua")
            local all = runner.loadSuites(T.plugin_dir)
            local results, tests = {}, {}
            for _i, t in ipairs(all) do
                if t.suite ~= "screens" then
                    results[t.id] = { status = "ok" }
                    table.insert(tests, t)
                end
            end
            results["stats_views/recap_month_and_year"] = { status = "fail",
                err = "[step 2: atrás] /mnt/us/koreader/plugins/aire.koplugin/dev/tests/stats_views.lua:220: Esperaba la página 3 y salió la 1\nstack traceback:" }
            results["reader_flows/bookmarks_search_and_menus"] = { status = "fail", err = "La ventana de búsqueda no se abrió" }
            results["ui_styles/light_dialog"] = { status = "skip", err = "Este dispositivo no tiene luz" }
            runner.showMenu(T.aire, T.config, T.plugin_dir, { time = os.time(), tests = results })
            checkModal(T, "tests_sheet", base)
            local ran
            local page = runner.showResults(tests, results, 72, function(list) ran = list end)
            T.shot("tests_result")
            T.ok(#page.pages >= 1, "La página de resultado tiene contenido")
            for i = 2, #page.pages do
                page:goPage(i)
                T.shot("tests_result_" .. i)
            end
            page:onClose()
            T.eq(T.windowCount(), base, "El resultado se cierra")
            T.eq(ran, nil)

            local speed = dofile(T.plugin_dir .. "/dev/speed.lua").showResults({
                { title = "Inicio y pestañas", rows = { { "Inicio", "0,36 s · 0,11 s" }, { "Librería", "0,25 s · 0,16 s" },
                    { "Librería: pasar página", "0,13 s · 0,13 s" }, { "Colecciones", "0,16 s · 0,08 s" },
                    { "Historial", "0,38 s · 0,30 s" }, { "Terminados", "0,46 s · 0,39 s" } } },
                { title = "Estadísticas", rows = { { "Estadísticas", "0,31 s · 0,08 s" }, { "Resumen del año", "0,31 s · 0,07 s" } } },
                { title = "General", rows = { { "Memoria tras 10 vueltas", "+0,7 MB" } } },
            })
            T.shot("tests_speed")
            speed:onClose()
            T.eq(T.windowCount(), base, "La página de velocidad se cierra")
        end,
    },
}
