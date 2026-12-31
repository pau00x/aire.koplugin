--[[
    aire.koplugin/dev/tests/screens.lua
    Recorrido para la revisión visual: abre las pantallas, menús y diálogos que
    las demás suites no enseñan (también los de KOReader sin rediseñar) y hace
    una captura de cada uno. Solo en el PC, con las bibliotecas de prueba.
--]]

local Event = require("ui/event")
local UIManager = require("ui/uimanager")

local function fm() return require("apps/filemanager/filemanager").instance end
local function noop() end

-- Cierra lo que haya quedado por encima de "keep" (nº de ventanas)
local function closeExtra(keep)
    for _i = 1, 12 do
        local st = UIManager._window_stack
        if #st <= keep then return end
        UIManager:close(st[#st].widget)
    end
end

-- Un paso por pantalla. Si una falla se anota y se sigue con las demás; al
-- final, la prueba falla con la lista completa.
local function tour(T, list)
    local steps, errors, base = {}, {}, nil
    for _i, s in ipairs(list) do
        table.insert(steps, { name = s[1], wait = 0.02, no_shot = true, fn = function()
            base = base or #UIManager._window_stack
            package.loaded.aire_screen.newAction()
            local ok, err = xpcall(s[2], debug.traceback)
            if not ok then table.insert(errors, s[1] .. ": " .. tostring(err):sub(1, 400)) end
        end })
        table.insert(steps, { name = s[1], wait = s.wait or 0.08, no_shot = true, fn = function()
            if not s.window or #UIManager._window_stack > base then
                T.shot(s[1])
            else
                table.insert(errors, s[1] .. ": no ha abierto ninguna ventana")
            end
            if s.after then pcall(s.after) end
            if not s.keep then closeExtra(base) end
        end })
    end
    table.insert(steps, { name = "fin", no_shot = true, fn = function()
        if #errors > 0 then error(#errors .. " pantallas con problemas:\n" .. table.concat(errors, "\n"), 0) end
    end })
    return steps
end

local function onlyPC(T)
    if not os.getenv("AIRE_TMP") then T.skip("Solo con las bibliotecas de prueba del PC") end
    T.config.demo, T.config.demo_stats, T.config.demo_widgets = false, false, false
end

-- Lo que hay en la cuadrícula abierta (elementos, filtros y órdenes), tomado
-- al montarla
local function watchGrid(T)
    local aire = T.aire
    local seen = {}
    local cls = getmetatable(aire).__index
    T.patch(aire, "gridFilterSortLabel", function(self, filters, sorts)
        seen.filters, seen.sorts = filters, sorts
        return cls.gridFilterSortLabel(self, filters, sorts)
    end)
    T.patch(aire, "buildGrid", function(self, w, h, entries, ...)
        seen.entries = entries
        return cls.buildGrid(self, w, h, entries, ...)
    end)
    return seen
end

-- Página de un día: se abre tocando una casilla de la vista Libros
local function openDay()
    local cv = UIManager._window_stack[#UIManager._window_stack].widget
    local best
    for _i, week in ipairs(cv.weeks) do
        for _j, day in ipairs(week.calday_widgets) do
            if day.callback and (not best or #day.read_books > #best.read_books) then best = day end
        end
    end
    best.callback()
end

-- Toca el botón de la derecha de la cabecera (texto con flecha)
local function tapHeaderButton(root)
    local seen, button = {}, nil
    local function find(w, depth)
        if type(w) ~= "table" or seen[w] or button or depth > 30 then return end
        seen[w] = true
        if w.onAireRightTap then button = w return end
        for _i, child in ipairs(w) do find(child, depth + 1) end
    end
    find(root, 0)
    button:onAireRightTap()
end

local function win(name, fn, wait) return { name, fn, window = true, wait = wait } end

-- Teclado abierto sobre una ventana para escribir
local function openKeyboard()
    local d = require("ui/widget/inputdialog"):new{ title = "Nueva colección", input = "", buttons = { { { text = "Cancelar", id = "close" }, { text = "Crear", is_enter_default = true } } } }
    UIManager:show(d)
    d:onShowKeyboard()
    return d._input_widget.keyboard
end

-- Ajustes del teclado durante la prueba; al acabar, los de antes
local function keyboardSettings(T, values)
    for k, v in pairs(values) do
        local old = G_reader_settings:readSetting(k)
        T.cleanup(function()
            if old == nil then G_reader_settings:delSetting(k) else G_reader_settings:saveSetting(k, old) end
        end)
        G_reader_settings:saveSetting(k, v)
    end
end

-- Menú superior: una captura por pestaña y, de la de Aire, una por submenú
local function menuShots(T, get_menu, prefix, close)
    local function touch()
        local m = get_menu()
        return m.menu_container and m.menu_container[1]
    end
    local steps = {
        { name = "abrir", no_shot = true, fn = function() get_menu():onShowMenu(1) end },
        { name = "pestañas", wait = 0.1, no_shot = true, fn = function()
            local tm = touch()
            T.ok(tm and #tm.tab_item_table > 0, "Menú superior con pestañas")
            for i, tab in ipairs(tm.tab_item_table) do
                -- (la pestaña que vuelve al explorador cierra el libro)
                if tab.callback then goto continue end
                tm:switchMenuTab(i)
                if tm.bar and tm.bar.switchToTab then pcall(tm.bar.switchToTab, tm.bar, i) end
                T.shot(prefix .. "_tab" .. i)
                ::continue::
            end
        end },
        { name = "submenús", wait = 0.05, no_shot = true, fn = function()
            local tm = touch()
            for i = 1, #tm.tab_item_table do
                for k, item in ipairs(tm.tab_item_table[i]) do
                    local sub = item.sub_item_table or (item.sub_item_table_func and item.sub_item_table_func())
                    if sub and #sub > 0 then
                        tm:switchMenuTab(i)
                        if tm.bar and tm.bar.switchToTab then pcall(tm.bar.switchToTab, tm.bar, i) end
                        tm:onMenuSelect(item)
                        local shot = string.format("%s_tab%d_%02d", prefix, i, k)
                        -- (el nombre, para rotular las capturas)
                        require("logger").info("Aire/Test: submenú", shot, "=", item.text or item.text_func and item.text_func())
                        T.shot(shot)
                    end
                end
            end
            close(get_menu())
        end },
    }
    return steps
end

return {
    {
        name = "library_states",
        desc = "Serie y colección abiertas, filtros, órdenes, hojas de grupo y vistas sin resultados",
        run = function(T)
            onlyPC(T)
            local aire, config = T.aire, T.config
            local function grid(kind, opts)
                return function()
                    for k, v in pairs(opts or {}) do config[k] = v end
                    aire:showGridView(kind)
                    T.eq(aire.view, kind)
                    T.widgetVisible(aire.ui[1], kind)
                end
            end
            local seen = watchGrid(T)
            grid("library")()
            local function firstGroup()
                for _i, e in ipairs(seen.entries or {}) do
                    if e.is_group and #e.books > 1 then return e end
                end
            end
            local list = {
                { "library_filter_reading", grid("library", { lib_filter = "reading" }) },
                { "library_filter_none", grid("library", { lib_filter = "abandoned" }) },
                { "library_title_order", grid("library", { lib_filter = "all", lib_sort = "title" }) },
                { "history_paused", grid("history", { hist_filter = "abandoned" }) },
                { "finished_all", grid("finished", { fin_filter = "all" }) },
                { "finished_month", grid("finished", { fin_filter = "month" }) },
                { "collections_auto_all", grid("collections", { coll_auto_genre = true, coll_auto_lang = true }) },
                { "collection_open", function() aire:openGridGroup("Todo") end },
                { "collection_empty", function() aire:showGridView("collections"); aire:openGridGroup("Colección vacía") end },
            }
            local group = firstGroup()
            if group then
                table.insert(list, 1, { "series_open", function()
                    aire:openGridGroup(group.key)
                    T.eq(aire._gv.library.open, group.key)
                end })
            end
            return tour(T, list)
        end,
    },
    {
        name = "aire_sheets",
        desc = "Hojas propias de Aire: orden, objetivos, modo, tarjeta de Inicio, energía",
        run = function(T)
            onlyPC(T)
            local aire = T.aire
            local seen = watchGrid(T)
            local function order(kind)
                return function()
                    aire:showGridView(kind)
                    aire:showGridFilterSortMenu(seen.filters, seen.sorts)
                end
            end
            return tour(T, {
                win("library_order", order("library")),
                win("collections_order", order("collections")),
                win("history_order", order("history")),
                win("goals", function() aire:showStatsView(); aire:openGoalsMenu() end),
                win("mode_selector", function() aire:showHome(); aire:showModeSelector() end),
                win("card_options", function() aire:showCardOptions() end),
                win("power", function() aire:showPowerSheet() end),
                win("new_version", function()
                    aire:showUpdateSheet{ version = "1.0.0", date = "2027-01-15", size = 812000, prerelease = false, notes =
                        "### Added\n- Nine new widgets for the home screen.\n- Test libraries.\n\n### Changed\n- Statistics are faster and easier to read.\n\n### Fixed\n- Cards in Bookmarks no longer overlap.\n- A long line that needs more than one row so we can see how it wraps inside of the card." }
                end),
                win("collection_options", function()
                    aire:showGridView("collections")
                    for _i, e in ipairs(seen.entries or {}) do
                        if e.title == "Para el verano" then return aire:showCollectionOptions(e) end
                    end
                    aire:showCollectionOptions(seen.entries[#seen.entries]) -- (biblioteca vacía: Favoritos)
                end),
                { "home_card_white", function() T.config.card_white = true; aire:showHome(); aire:apply(); UIManager:setDirty("all", "full") end },
                { "home_no_synopsis", function() T.config.card_white = false; T.config.card_synopsis = false; aire:apply(); UIManager:setDirty("all", "full") end },
                { "home_widgets_edit", function() T.config.card_synopsis = true; aire:setWidgetsEdit(true) end },
                { "stats_recap_page2", function()
                    aire:setWidgetsEdit(false); aire:showRecapView("month")
                    aire._recap.page = 2; aire:apply()
                end },
                { "stats_recap_empty", function()
                    local now = os.date("*t")
                    aire:showRecapView("month", { mode = "month", year = now.year - 2, month = now.month })
                end },
            })
        end,
    },
    {
        name = "landscape",
        desc = "Pantallas principales con el dispositivo en horizontal",
        run = function(T)
            onlyPC(T)
            local aire = T.aire
            local Screen = require("device").screen
            -- (en la biblioteca vacía no hay libro: vale cualquier archivo que exista)
            local openable = G_reader_settings:readSetting("lastfile")
                or require("datastorage"):getDataDir() .. "/settings.reader.lua"
            local steps = tour(T, {
                { "landscape_home", function() fm():onSetRotationMode(Screen.DEVICE_ROTATED_CLOCKWISE); aire:showHome(); UIManager:setDirty("all", "full") end, wait = 0.5 },
                { "landscape_home_no_clock", function() T.patch(T.config, "big_clock", false); aire:apply(); UIManager:setDirty("all", "ui") end, wait = 0.12 },
                { "landscape_home_edit", function() T.config.big_clock = true; aire:setWidgetsEdit(true) end, wait = 0.12 },
                { "landscape_library", function() aire:setWidgetsEdit(false); aire:showGridView("library") end, wait = 0.12 },
                { "landscape_collections", function() aire:showGridView("collections") end, wait = 0.12 },
                { "landscape_history", function() aire:showGridView("history") end, wait = 0.12 },
                { "landscape_library_3cols", function() T.patch(T.config, "grid_cols", 3); aire:showGridView("library") end, wait = 0.12 },
                { "landscape_collections_3cols", function() aire:showGridView("collections") end, wait = 0.12 },
                { "landscape_habits", function() T.config.grid_cols = 4; aire:showHabitsView() end, wait = 0.12 },
                { "landscape_in_progress", function() aire:showInProgressView() end, wait = 0.12 },
                { "landscape_explorer", function()
                    -- Mosaico con 4 columnas elegidas: 6 en horizontal, como la Librería
                    local BIM = require("bookinfomanager")
                    local get, mode = BIM.getSetting, BIM:getSetting("filemanager_display_mode")
                    T.patch(BIM, "saveSetting", function() end)
                    T.patch(BIM, "getSetting", function(b, k) if k == "nb_cols_portrait" then return 4 end return get(b, k) end)
                    T.cleanup(function() pcall(fm().coverbrowser.setupFileManagerDisplayMode, fm().coverbrowser, mode) end)
                    aire:showExplorer()
                    fm().coverbrowser:setupFileManagerDisplayMode("mosaic_image")
                    aire:apply()
                    T.eq(fm().file_chooser.nb_cols, 6, "Columnas del explorador en horizontal")
                end, wait = 0.5 },
                { "landscape_stats", function() aire:showStatsView() end, wait = 0.12 },
                { "landscape_calendar", function() aire:showCalendarView() end, wait = 0.3 },
                win("landscape_calendar_books", function() aire:showBooksCalendar() end),
                win("landscape_calendar_day", function() aire:showBooksCalendar(); openDay() end),
                win("landscape_calendar_books_menu", function() fm().menu:onShowMenu(); fm().statistics:onShowCalendarView() end),
                { "landscape_recap", function() aire:showRecapView("month") end, wait = 0.12 },
                { "landscape_recap_2", function() aire._recap.page = 2; aire:apply(); UIManager:setDirty("all", "ui") end, wait = 0.12 },
                { "landscape_recap_4", function() aire._recap.page = 4; aire:apply(); UIManager:setDirty("all", "ui") end, wait = 0.12 },
                win("landscape_menu", function() fm().menu:onShowMenu() end),
                -- El menú dice las columnas que se ven en horizontal (6), no las de vertical (4)
                win("landscape_grid_columns", function()
                    fm().menu:onShowMenu()
                    local tm = fm().menu.menu_container[1]
                    local title = require("ffi/util").template(require("gettext")("Grid: %1 columns"), 6)
                    for i, tab in ipairs(tm.tab_item_table) do
                        for _j, item in ipairs(tab) do
                            for _k, sub in ipairs(item.sub_item_table or {}) do
                                if sub.text_func and sub.text_func() == title then
                                    tm:switchMenuTab(i)
                                    tm:onMenuSelect(item)
                                    tm:onMenuSelect(sub)
                                    return
                                end
                            end
                        end
                    end
                    T.ok(false, "«" .. title .. "» en el menú")
                end),
                -- Listas y casillas con su alto: que quepan en horizontal
                win("landscape_open_with", function() fm():showOpenWithDialog(openable) end),
                win("landscape_fonts", function()
                    UIManager:show(require("ui/widget/fontchooser"):new{ title = "Letra", callback = function() end })
                end),
                win("landscape_battery", function() fm().batterystat:onShowBatteryStatistics() end),
                win("landscape_system", function() fm().systemstat:onShowSysStatistics() end),
                win("landscape_keyboard", function() openKeyboard() end),
                win("landscape_file_search", function() fm().filesearcher:onShowFileSearch("") end),
                win("landscape_plus", function() fm():onShowPlusMenu() end),
                win("landscape_order", function() aire:showGridView("library"); aire:showGridFilterSortMenu(nil, { key = "x", list = { { id = 1, label = "Uno" }, { id = 2, label = "Dos" } } }) end),
                win("landscape_light", function() require("device"):showLightDialog() end),
            })
            table.insert(steps, #steps, { no_shot = true, wait = 0.3, fn = function() fm():onSetRotationMode(Screen.DEVICE_ROTATED_UPRIGHT) end })
            return steps
        end,
    },
    {
        name = "menu_filemanager",
        desc = "Menú superior del explorador: pestañas y submenús",
        run = function(T) onlyPC(T); return menuShots(T, function() return fm().menu end, "FMMenu", function(menu) menu:onCloseFileManagerMenu() end) end,
    },
    {
        name = "filemanager",
        desc = "Diálogos y listas de KOReader desde el explorador",
        run = function(T)
            onlyPC(T)
            local home = G_reader_settings:readSetting("home_dir")
            local last = G_reader_settings:readSetting("lastfile")
            if not last then T.skip("Biblioteca vacía") end
            local folder = home .. "/Documentos"
            return tour(T, {
                win("plus_menu", function() fm():onShowPlusMenu() end),
                win("file_hold", function() fm().file_chooser:showFileDialog({ path = last, is_file = true, text = "x" }) end),
                win("folder_hold", function() fm().file_chooser:showFileDialog({ path = folder, is_file = false, text = "x" }) end),
                win("rename", function() fm():showRenameFileDialog(last, true) end),
                win("delete", function() fm():showDeleteFileDialog(last) end),
                win("open_with", function() fm():showOpenWithDialog(last) end),
                win("path_chooser", function()
                    UIManager:show(require("ui/widget/pathchooser"):new{ path = home, select_directory = true, onConfirm = noop })
                end, 0.3),
                win("path_chooser_files", function()
                    UIManager:show(require("ui/widget/pathchooser"):new{ path = folder, select_directory = false, onConfirm = noop })
                end, 0.3),
                win("file_search", function() fm().filesearcher:onShowFileSearch("") end),
                win("file_search_results", function()
                    local fs = fm().filesearcher
                    local FS = require("apps/filemanager/filemanagerfilesearcher")
                    FS.search_string, FS.search_path = "Lobo", home
                    fs.include_subfolders, fs.include_metadata = true, true
                    require("ui/trapper"):wrap(function() fs:doSearch() end)
                end, 3),
                win("file_book_info", function() fm().bookinfo:show(last) end),
                win("book_info_series", function() fm().bookinfo:showCustomDialog(last, { series = "Las mareas", title = "X" }, "series") end),
                win("coll_list", function() fm().collections:onShowCollList() end),
                win("coll_search", function() fm().collections:onShowCollectionsSearchDialog() end),
                win("bookmark_browser_source", function() fm().collections:onShowBookmarkBrowser() end),
                win("bookmark_browser", function()
                    local files = {}
                    for _i, h in ipairs(require("readhistory").hist) do files[h.file] = true end
                    require("ui/widget/bookmarkbrowser"):show(files, fm())
                end, 0.5),
                win("dictionary_input", function() fm().dictionary:onShowDictionaryLookup() end),
                win("dictionary_list", function() fm().dictionary:showDictionariesMenu() end),
                win("wikipedia_input", function() fm().wikipedia:onShowWikipediaLookup() end),
                win("metadata_archive", function()
                    require("ui/widget/bookmetadataarchive"):showBookList(fm())
                end),
                win("menu_results", function()
                    fm().menu:onShowMenu()
                    fm().menu.menu_container[1]:onShowMenuSearch()
                    local d = UIManager:getTopmostVisibleWidget()
                    if not (d and d.setInputText) then d = UIManager._window_stack[#UIManager._window_stack - 1].widget end
                    d:setInputText("pantalla")
                    for _i, row in ipairs(d.buttons) do
                        for _j, b in ipairs(row) do if b.is_enter_default then b.callback() end end
                    end
                end, 0.3),
                win("dictionary_download", function() fm().dictionary:showDownload("es", require("ui/data/dictionaries")) end),
                win("archive_viewer", function() fm().archiveviewer:openFile(last) end),
                win("calibre_search", function() fm().calibre:onCalibreSearch() end),
                win("wallabag_server", function() fm().wallabag:editServerSettings() end),
                win("menu_search", function()
                    fm().menu:onShowMenu(1)
                    fm().menu.menu_container[1]:onShowMenuSearch()
                end),
                win("advanced_settings", function()
                    local SD = require("apps/filemanager/filemanagersetdefaults")
                    SD:ConfirmEdit()
                end),
                win("network_list", function()
                    local list = {}
                    for i, n in ipairs({ "Casa", "Vecinos 5G", "Biblioteca municipal de Punta Sal", "Abierta" }) do
                        list[i] = { ssid = n, signal_level = -40 - i * 10, signal_quality = 95 - i * 18, flags = i < 4 and "[WPA2-PSK]" or "",
                            connected = i == 1, password = i == 1 and "x" or nil }
                    end
                    UIManager:show(require("ui/widget/networksetting"):new{ network_list = list })
                end),
            })
        end,
    },
    {
        name = "plugins",
        desc = "Pantallas de los plugins de KOReader",
        run = function(T)
            onlyPC(T)
            return tour(T, {
                win("opds", function() fm().opds:onShowOPDSCatalog() end),
                win("opds_add", function() fm().opds:onShowOPDSCatalog(); fm().opds.opds_browser:addEditCatalog() end),
                win("cloud", function() UIManager:sendEvent(Event:new("ShowCloudStorageList")) end),
                win("text_editor", function()
                    local te = fm().texteditor
                    te:loadSettings()
                    te:checkEditFile(G_reader_settings:readSetting("home_dir") .. "/Documentos/Notas sueltas.txt", true)
                end, 0.3),
                win("battery", function() fm().batterystat:onShowBatteryStatistics() end),
                win("battery_data", function()
                    -- Con datos: 5 h despierto, 30 h en suspensión, carga de 2 h
                    local stat = fm().batterystat:stat()
                    local time = require("ui/time")
                    local function set(name, h, pct)
                        local u = stat[name]
                        T.patch(u, "time", time.s(h * 3600))
                        T.patch(u, "percentage", pct)
                    end
                    T.patch(stat, "accumulate", function() end)
                    T.patch(stat.awake_state, "percentage", 62)
                    T.patch(require("device"):getPowerDevice(), "getCapacityHW", function() return 62 end)
                    set("awake", 5.4, 31.25); set("sleeping", 30.2, 6.75); set("charging", 2.1, 83); set("discharging", 35.6, 38)
                    stat:showStatistics()
                    T.ok(stat.kv_page and stat.kv_page.goPage, "Batería con las tarjetas de Aire")
                end),
                win("system", function() fm().systemstat:onShowSysStatistics() end),
                win("system_2", function()
                    fm().systemstat:onShowSysStatistics()
                    local top = UIManager._window_stack[#UIManager._window_stack].widget
                    T.ok(top.goPage, "Sistema con las tarjetas de Aire")
                    top:goPage(2)
                end),
                win("read_timer", function() fm().readtimer:onShowTimer() end),
                win("vocab", function() fm().vocabbuilder:onShowVocabBuilder() end),
                win("gestures", function() fm().gestures:onShowGestureOverview() end),
                win("stats_calendar", function()
                    fm().statistics:onShowCalendarView()
                end),
                -- Desde el menú: Libros y sin dock
                win("menu_calendar", function() fm().menu:onShowMenu(); fm().statistics:onShowCalendarView() end),
                win("menu_battery", function() fm().menu:onShowMenu(); fm().batterystat:onShowBatteryStatistics() end),
                win("calendar_views_sheet", function()
                    T.aire:showCalendarView()
                    tapHeaderButton(T.aire.ui[1])
                end),
                win("stats_calendar_day", function() T.aire:showBooksCalendar(); openDay() end),
                -- Mes de 6 semanas (agosto de 2026)
                win("stats_calendar_6_weeks", function() T.aire:showBooksCalendar("2026-08") end),
                win("stats_day", function() fm().statistics:onShowCalendarDayView() end),
                win("stats_progress", function() fm().statistics:onShowReaderProgress() end),
                win("stats_range", function() fm().statistics:onShowTimeRange() end),
                win("stats_range_books", function()
                    fm().statistics:onShowTimeRange()
                    UIManager._window_stack[#UIManager._window_stack].widget.pages[1][1]:onAireTap()
                end),
            })
        end,
    },
    {
        name = "widgets",
        desc = "Avisos y diálogos comunes de KOReader",
        run = function(T)
            onlyPC(T)
            local function show(module, args)
                return function() UIManager:show(require("ui/widget/" .. module):new(args)) end
            end
            return tour(T, {
                win("info", show("infomessage", { text = "No hay conexión a Internet." })),
                win("info_long", show("infomessage", { text = ("Mensaje largo que ocupa varias líneas para ver cómo se ajusta. "):rep(8) })),
                win("notification", show("notification", { text = "Miniaturas borradas" })),
                win("confirm", show("confirmbox", { text = "¿Eliminar este libro?\n\nNo se puede deshacer.", ok_text = "Eliminar" })),
                win("confirm_buttons", show("confirmbox", { text = "Hay una versión nueva.", ok_text = "Instalar",
                    other_buttons = { { { text = "Ver cambios" }, { text = "Más tarde" } } } })),
                win("multiconfirm", show("multiconfirmbox", { text = "¿Qué copia quieres conservar?", choice1_text = "Este dispositivo", choice2_text = "La nube" })),
                win("qr", show("qrmessage", { text = "https://koreader.rocks", width = 700, height = 700 })),
                win("progress", function()
                    require("ui/widget/progressbardialog"):new{ title = "Descargando…", subtitle = "libro.epub", progress_max = 100 }:show()
                end),
                win("keyboard_layouts", function()
                    local d = require("ui/widget/inputdialog"):new{ title = "Escribe", input = "Hola", buttons = { { { text = "Cancelar", id = "close" }, { text = "Aceptar", is_enter_default = true } } } }
                    UIManager:show(d)
                    d:onShowKeyboard()
                    UIManager:show(require("ui/widget/keyboardlayoutdialog"):new{ parent = d._input_widget, keyboard_state = {} })
                end),
                win("input_keyboard", function()
                    local d = require("ui/widget/inputdialog"):new{ title = "Nueva colección", input = "", input_hint = "Nombre", buttons = { { { text = "Cancelar", id = "close" }, { text = "Crear", is_enter_default = true } } } }
                    UIManager:show(d)
                    d:onShowKeyboard()
                end),
                win("keyboard_shift", function() openKeyboard():setLayer("Shift") end),
                win("keyboard_symbols", function() openKeyboard():setLayer("Sym") end),
                win("keyboard_popup", function()
                    local kb = openKeyboard()
                    UIManager:forceRePaint()
                    local key = kb.layout[3][1]
                    key:invert(true); key:invert(false)
                    T.eq(key._aire_rest, nil, "La tecla vuelve a su color")
                    key.hold_callback()
                end),
                win("keyboard_plain", function()
                    -- Ajustes de KOReader: sin bordes, compacto, negrita, letra pequeña
                    keyboardSettings(T, { keyboard_key_border = false, keyboard_key_compact = true, keyboard_key_bold = true, keyboard_key_font_size = 16 })
                    openKeyboard()
                end),
                win("keyboard_ru", function()
                    keyboardSettings(T, { keyboard_key_border = true, keyboard_key_compact = false, keyboard_key_bold = false, keyboard_key_font_size = 22, keyboard_layout = "ru" })
                    openKeyboard()
                end),
                win("keyboard_all_layouts", function()
                    -- Todas las distribuciones, en todas sus capas
                    local kb = openKeyboard()
                    for lang in pairs(kb.lang_to_keyboard_layout) do
                        kb:setKeyboardLayout(lang)
                        for layer = kb.min_layer, kb.max_layer do kb:initLayer(layer) end
                        T.ok(#kb.layout > 0, "Teclado " .. lang)
                    end
                    -- (al cambiar de alto, la ventana monta otro teclado: abrir uno nuevo)
                    closeExtra(#UIManager._window_stack - 2)
                    G_reader_settings:saveSetting("keyboard_layout", "ja")
                    openKeyboard()
                end),
                win("multi_input", function()
                    local d = require("ui/widget/multiinputdialog"):new{ title = "Añadir catálogo", fields = {
                        { description = "Nombre", text = "Mi biblioteca" }, { description = "Dirección", text = "", hint = "https://" },
                        { description = "Contraseña", text = "secreto", text_type = "password" } },
                        buttons = { { { text = "Cancelar", id = "close" }, { text = "Guardar", is_enter_default = true } } } }
                    UIManager:show(d)
                    d:onShowKeyboard()
                end),
                win("menu_plain", show("menu", { title = "Lista clásica", item_table = {
                    { text = "Elemento normal" }, { text = "Con valor", mandatory = "12" }, { text = "En negrita", bold = true }, { text = "Desactivado", dim = true } } })),
                win("keyvalue", show("keyvaluepage", { title = "Clave y valor", kv_pairs = { { "Versión", "2026.07" }, { "Páginas", 312 }, "----", { "Ver más", "", callback = noop } } })),
                win("night", function()
                    require("device").screen:toggleNightMode()
                    UIManager:show(require("ui/widget/confirmbox"):new{ text = "Modo noche" })
                end),
                { "night_off", function() require("device").screen:toggleNightMode() end },
            })
        end,
    },
    {
        name = "reader_epub",
        desc = "Lector con un EPUB: menús, buscar, ir a, notas, índice, panel inferior",
        run = function(T)
            onlyPC(T)
            local last = G_reader_settings:readSetting("lastfile")
            if not last then T.skip("Biblioteca vacía") end
            local ReaderUI = require("apps/reader/readerui")
            ReaderUI:showReader(last)
            local function r() return ReaderUI.instance end
            local list = {
                { "page", function() assert(r() and r().document) end },
                win("goto", function() r().gotopage:onShowGotoDialog() end),
                win("skim", function() r().gotopage:onShowSkimtoDialog() end),
                win("search_input", function() r().search:onShowFulltextSearchInput("mapa") end),
                win("search_bar", function() r().search:onShowSearchDialog("mapa", 0, { regex = false }, true) end, 0.5),
                win("search_all", function() r().search:findAllText("mapa") end, 1.2),
                win("toc", function() r().toc:onShowToc() end),
                win("bookmarks", function()
                    r().bookmark:onShowBookmark()
                    T.ok(r().bookmark.bookmark_menu, "Lista de marcadores abierta")
                end),
                win("bookmark_menu", function() r().bookmark:onShowBookmark(); r().bookmark.bookmark_menu[1]:onLeftButtonTap() end),
                win("highlight_existing", function() r().highlight:showHighlightDialog(1) end),
                win("highlight_note", function() r().highlight:showHighlightNoteOrDialog(2) end),
                win("book_status", function() r().status:onShowBookStatus() end),
                win("book_info", function() r().bookinfo:onShowBookInfo() end),
                win("book_map", function() r().thumbnail:onShowBookMap() end, 0.5),
                win("page_browser", function() r().thumbnail:onShowPageBrowser() end, 2),
                win("book_stats", function()
                    r().statistics.settings.is_enabled = true
                    r().statistics.data = r().statistics.data or { performance_in_pages = {} }
                    r().statistics.doc_md5 = r().doc_settings:readSetting("partial_md5_checksum")
                    r().statistics.data.title, r().statistics.data.authors = "Cartografía del agua", "Irene Valcárcel"
                    r().statistics.data.pages = 312
                    r().statistics:initData()
                    r().statistics:onShowBookStats()
                end),
                win("calendar", function()
                    -- En el lector, siempre Libros
                    r().statistics:onShowCalendarView()
                end),
                win("calendar_day", function() r().statistics:onShowCalendarView(); openDay() end),
                win("external_link", function() r().link:onGoToExternalLink("https://koreader.rocks") end),
                win("no_dict", function() r().dictionary:showDict("faro", { { dict = require("gettext")("Not available"), word = "faro", definition = require("gettext")("No results."), no_result = true } }) end),
                win("footnote", function()
                    UIManager:show(require("ui/widget/footnotewidget"):new{ html = "<p>1. Nota al pie con <i>cursiva</i> y texto suficiente para ocupar dos o tres líneas en la pantalla del lector.</p>",
                        doc_font_name = "Noto Serif", doc_font_size = 40, doc_margins = { left = 40, right = 40, top = 20, bottom = 20 }, dialog = r().dialog })
                end),
            }
            local steps = tour(T, list)
            for i = 1, 4 do table.insert(steps, 1, { wait = 0.2, no_shot = true, fn = noop }) end
            return steps
        end,
    },
    {
        name = "menu_reader",
        desc = "Menú superior del lector: pestañas y submenús",
        run = function(T)
            onlyPC(T)
            local last = G_reader_settings:readSetting("lastfile")
            if not last then T.skip("Biblioteca vacía") end
            local ReaderUI = require("apps/reader/readerui")
            ReaderUI:showReader(last)
            local steps = menuShots(T, function() return ReaderUI.instance.menu end, "ReaderMenu",
                function(menu) menu:onCloseReaderMenu() end)
            table.insert(steps, 1, { wait = 1, no_shot = true, fn = noop })
            -- Con el solapamiento activado, su valor sí se ve en la pestaña Documento
            table.insert(steps, { name = "solapamiento", wait = 0.1, no_shot = true, fn = function()
                local ui = ReaderUI.instance
                local before = ui.view.page_overlap_enable
                ui.view.page_overlap_enable = true
                -- (KOReader solo lo permite en modo desplazamiento)
                ui.view.isOverlapAllowed = function() return true end
                ui.menu:onShowMenu(2)
                T.shot("ReaderMenu_overlap_on")
                ui.menu:onCloseReaderMenu()
                ui.view.page_overlap_enable = before
                ui.view.isOverlapAllowed = nil
            end })
            return steps
        end,
    },
    {
        name = "reader_pdf",
        desc = "Lector con un PDF: panel inferior completo, recorte e índice vacío",
        run = function(T)
            onlyPC(T)
            local path = G_reader_settings:readSetting("home_dir") .. "/Guía del observador de nubes - Julia Ferrán.pdf"
            if not require("libs/libkoreader-lfs").attributes(path) then T.skip("Biblioteca sin PDF") end
            local ReaderUI = require("apps/reader/readerui")
            ReaderUI:showReader(path)
            local function r() return ReaderUI.instance end
            return {
                { name = "page", wait = 1, fn = function() T.ok(r() and r().document) end },
                { name = "panel", wait = 0.1, no_shot = true, fn = function()
                    r().config:onShowConfigMenu()
                    local dlg = r().config.config_dialog
                    for i = 1, #dlg.config_options do
                        dlg:onShowConfigPanel(i)
                        T.shot("KoptConfig_tab" .. i)
                    end
                    UIManager:close(dlg)
                end },
                { name = "toc_empty", wait = 0.1, fn = function() r().toc:onShowToc() end },
                { name = "crop", wait = 0.1, fn = function()
                    closeExtra(1)
                    r().cropping:onPageCrop("manual")
                end },
            }
        end,
    },
}
