--[[
    aire.koplugin/dev/tests/stats_views.lua
    Tests de Estadísticas, Calendario y Resumen mensual/anual con demo_stats.
--]]

local UIManager = require("ui/uimanager")

local function topWidget() return UIManager._window_stack[#UIManager._window_stack].widget end

-- Cambia de vista con el botón de la cabecera (Días ▾ / Libros ▾)
local function switchView(T, root)
    local seen, button = {}, nil
    local function find(w, depth)
        if type(w) ~= "table" or seen[w] or button or depth > 30 then return end
        seen[w] = true
        if w.onAireRightTap then button = w return end
        for _i, child in ipairs(w) do find(child, depth + 1) end
    end
    find(root, 0)
    T.ok(button, "la cabecera tiene el botón de vistas")
    local sheet, spec = package.loaded.aire_sheet, nil
    local orig = sheet.showChoices
    sheet.showChoices = function(o) spec = o end
    button:onAireRightTap()
    sheet.showChoices = orig
    T.ok(spec, "abre la hoja de vistas")
    for _i, it in ipairs(spec.groups[1].items) do
        if not it.active then return it.callback() end
    end
end

return {
    {
        name = "calendar_two_views",
        desc = "Calendario: Días, Libros y la página de un día",
        run = function(T)
            local aire = T.aire
            local stat = aire.ui and aire.ui.statistics
            if not stat then T.skip("Plugin Statistics no disponible") end
            T.config.demo_stats = false
            local newAction = package.loaded.aire_screen.newAction -- como otro toque
            local base, days_cell = T.windowCount(), nil
            local function grid()
                local found
                local function walk(w, d)
                    if type(w) ~= "table" or found or d > 14 then return end
                    if w.cellPos then found = w return end
                    for _i, c in ipairs(w) do walk(c, d + 1) end
                end
                walk(aire.ui[1], 0)
                return found
            end
            -- root(): el dock, si lo hay, es lo segundo que se pinta
            -- (en el calendario de KOReader, sin dock, ahí va su pie)
            local function hasDock(w)
                if w.weeks then return w._aire_dock ~= nil end
                return w[1][1][2] ~= nil
            end
            local function month() return ("%04d-%02d"):format(aire._cal.year, aire._cal.month) end
            return {
                { name = "days", fn = function()
                    aire:showStatsView()
                    aire:showCalendarView()
                    T.eq(aire.view, "calendar")
                    T.ok(hasDock(aire.ui), "desde Estadísticas, con dock")
                    aire:calendarMonth(-1)
                    days_cell = grid()
                end },
                { name = "books", fn = function()
                    switchView(T, aire.ui[1])
                    T.eq(T.windowCount(), base + 1)
                    local cv = topWidget()
                    T.ok(hasDock(cv), "Libros desde Días, con dock")
                    T.eq(cv.cur_month, month())
                    T.eq(cv.day_width, days_cell.cell, "mismo ancho de casilla")
                    T.eq(cv.week_height, days_cell.cell_h, "mismo alto de casilla")
                    T.eq(cv.inner_padding, days_cell.gap, "mismo hueco")
                end },
                { name = "same_place", no_shot = true, fn = function()
                    -- (ya pintadas las dos: la primera semana, a la misma altura)
                    local cv = topWidget()
                    T.eq(cv.weeks[1].calday_widgets[7].dimen.y, days_cell.dimen.y, "misma altura")
                    cv:prevMonth()
                    local m = cv.cur_month
                    switchView(T, cv)
                    T.eq(T.windowCount(), base)
                    T.eq(month(), m)
                    switchView(T, aire.ui[1])
                    topWidget():onClose() -- vuelve a Estadísticas, no a Días
                    T.eq(T.windowCount(), base)
                    T.eq(aire.view, "stats")
                end },
                { name = "day", no_shot = true, fn = function()
                    aire:showCalendarView()
                    aire:showBooksCalendar()
                    topWidget().weeks[2].calday_widgets[1].callback()
                    T.eq(T.windowCount(), base + 2)
                    local day = topWidget()
                    T.ok(day.goPage, "la página de un día es la de Aire")
                    T.ok(day._aire_from_menu == false, "el día, con dock")
                    local tapped
                    T.patch(aire, "onNavTap", function(_s, id) tapped = id end)
                    local seen = {}
                    local function tapDock(w, d)
                        if type(w) ~= "table" or seen[w] or d > 30 or tapped then return end
                        seen[w] = true
                        if w.onAireTap then w:onAireTap() return end
                        for _i, c in ipairs(w) do tapDock(c, d + 1) end
                    end
                    tapDock(day[1][1][2], 0)
                    T.ok(tapped, "el dock de la página del día responde")
                    T.eq(T.windowCount(), base, "se cierran el día y el calendario")
                end },
                { name = "from_menu", no_shot = true, fn = function()
                    newAction()
                    aire:showHome()
                    aire.ui.menu:onShowMenu()
                    stat:onShowCalendarView()
                    local cv = topWidget()
                    T.ok(cv.weeks, "desde el menú, Libros")
                    T.ok(not hasDock(cv), "desde el menú, sin dock")
                    cv.weeks[2].calday_widgets[1].callback()
                    T.ok(not hasDock(topWidget()), "lo que se abre desde ahí, tampoco")
                    topWidget():onClose()
                    switchView(T, cv)
                    T.eq(T.windowCount(), base, "Días cierra el menú")
                    T.eq(aire.view, "calendar")
                    T.ok(not hasDock(aire.ui), "Días desde el menú, sin dock")
                    aire:goBack()
                    T.eq(aire.view, "home")
                end },
                { name = "from_page_after_menu", no_shot = true, fn = function()
                    newAction()
                    stat:onShowTimeRange()
                    T.ok(hasDock(topWidget()), "desde una página, con dock")
                    topWidget().pages[1][1]:onAireTap() -- una lista, desde esa página
                    T.ok(topWidget()._aire_from_menu == false, "lo que se abre desde ahí, con dock")
                    while T.windowCount() > base do UIManager:close(topWidget()) end
                    newAction()
                    aire.ui.menu:onShowMenu()
                    stat:onShowTimeRange()
                    T.ok(not hasDock(topWidget()), "la misma, desde el menú, sin dock")
                    topWidget():onClose()
                    aire.ui.menu:onCloseFileManagerMenu()
                end },
                { name = "from_explorer", no_shot = true, fn = function()
                    newAction()
                    aire:showExplorer()
                    aire.ui.menu:onShowMenu()
                    stat:onShowCalendarView()
                    switchView(T, topWidget())
                    T.eq(aire.view, "calendar")
                    aire:goBack()
                    T.eq(T.config.mode, "explorer")
                    T.eq(aire.view, "files")
                    aire:showHome()
                end },
            }
        end,
    },
    {
        name = "stats_and_calendar_navigation",
        desc = "Estadísticas y Calendario, cambiando de mes",
        run = function(T)
            local aire = T.aire
            T.config.demo_stats = true
            local current
            return {
                {
                    name = "open_stats",
                    fn = function()
                        aire:showStatsView()
                        T.eq(aire.view, "stats")
                        T.widgetVisible(aire.ui and aire.ui[1], "Estadísticas debe renderizar")
                    end,
                },
                {
                    name = "open_calendar",
                    fn = function()
                        aire:showCalendarView()
                        current = aire._cal.year * 12 + aire._cal.month
                        T.eq(aire.view, "calendar")
                        T.widgetVisible(aire.ui and aire.ui[1], "Calendario debe renderizar")
                    end,
                },
                {
                    name = "calendar_prev_month",
                    fn = function()
                        aire:calendarMonth(-1)
                        T.eq(aire._cal.year * 12 + aire._cal.month, current - 1)
                        T.widgetVisible(aire.ui and aire.ui[1], "Calendario mes anterior debe renderizar")
                    end,
                },
                {
                    name = "calendar_next_month",
                    no_shot = true,
                    fn = function()
                        aire:calendarMonth(1)
                        T.eq(aire._cal.year * 12 + aire._cal.month, current)
                        T.widgetVisible(aire.ui and aire.ui[1], "Calendario mes actual debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "recap_month_and_year",
        desc = "Resumen del mes y del año",
        run = function(T)
            local aire = T.aire
            T.config.demo_stats = true
            local current
            return {
                {
                    name = "open_recap_month",
                    fn = function()
                        aire:showRecapView("month")
                        current = aire._recap.year * 12 + aire._recap.month
                        T.eq(aire.view, "recap")
                        T.widgetVisible(aire.ui and aire.ui[1], "Resumen mensual debe renderizar")
                    end,
                },
                {
                    name = "recap_prev_month",
                    fn = function()
                        aire:recapStep(-1)
                        T.eq(aire._recap.year * 12 + aire._recap.month, current - 1)
                        T.widgetVisible(aire.ui and aire.ui[1], "Resumen mes anterior debe renderizar")
                    end,
                },
                {
                    name = "open_recap_year",
                    fn = function()
                        aire:showRecapView("year")
                        T.eq(aire._recap.mode, "year")
                        T.eq(aire.view, "recap")
                        T.widgetVisible(aire.ui and aire.ui[1], "Resumen anual debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "recap_landscape_back",
        desc = "Resumen en horizontal y volver desde Terminados",
        run = function(T)
            if not os.getenv("AIRE_TMP") then T.skip("Rotación solo en el PC") end
            local aire, screen = T.aire, require("device").screen
            local rotation = screen:getRotationMode()
            T.cleanup(function() aire.ui:onSetRotationMode(rotation) end)
            T.patch(aire, "_back_stack", nil)
            T.config.demo_stats = true
            aire.ui:onSetRotationMode(screen.DEVICE_ROTATED_CLOCKWISE)
            local function swipe(dir)
                return aire.ui[1]:onAireSwipe(nil, { direction = dir })
            end
            return {
                { name = "volver", wait = 0.5, no_shot = true, fn = function()
                    T.ok(screen:getWidth() > screen:getHeight(), "Orientación horizontal")
                    aire:showRecapView("month")
                    aire:recapStep(-1)
                    local year, month = aire._recap.year, aire._recap.month
                    T.ok(swipe("west"), "Pasar a la segunda página")
                    T.ok(swipe("west"), "Pasar a la tercera página")
                    T.eq(aire._recap.page, 3)
                    aire:showGridView("finished", { period = { mode = "month", year = year, month = month } })
                    T.eq(aire.view, "finished")
                    aire:goBack()
                    T.eq(aire.view, "recap")
                    T.eq(aire._recap.page, 3, "Atrás recupera la tercera página")
                    T.eq(aire._recap.mode, "month")
                    T.eq(aire._recap.year, year)
                    T.eq(aire._recap.month, month)
                    T.widgetVisible(aire.ui[1], "Resumen restaurado")
                    T.shot("recap_landscape_back_page3")
                    T.ok(swipe("east"), "Retroceder desde la página restaurada")
                    T.eq(aire._recap.page, 2)
                end },
                { name = "limites", no_shot = true, fn = function()
                    -- La vista limita la página al pintar, sin cambiar el estado guardado.
                    aire:showRecapView("year", { mode = "year", page = -2 })
                    T.eq(swipe("east"), false, "No retrocede antes de la primera")
                    T.ok(swipe("west"))
                    T.eq(aire._recap.page, 2)
                    local last = 2
                    while swipe("west") do
                        last = last + 1
                        T.ok(last < 100, "El resumen debe tener fin")
                    end
                    aire:showRecapView("year", { mode = "year", page = 999 })
                    T.widgetVisible(aire.ui[1], "Resumen con página fuera de rango")
                    T.eq(swipe("west"), false, "No avanza tras la última")
                    T.ok(swipe("east"))
                    T.eq(aire._recap.page, last - 1, "Retrocede desde la última página real")
                end },
            }
        end,
    },
}
