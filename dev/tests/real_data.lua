--[[
    aire.koplugin/dev/tests/real_data.lua
    Recorre las pantallas con los datos que haya de verdad (sin datos falsos):
    los del dispositivo, o los de una biblioteca de prueba en el PC.
--]]

-- view: la pantalla de Aire en la que se debe acabar
local function step(T, name, view, fn)
    return {
        name = name,
        wait = 0.05,
        fn = function()
            fn()
            T.eq(T.aire.view, view)
            T.ok(T.aire.ui == require("apps/filemanager/filemanager").instance, "Aire debe ser el que está en pantalla")
            T.widgetVisible(T.aire.ui[1], name .. " debe renderizar")
        end,
    }
end

local function realData(T)
    T.config.demo = false
    T.config.demo_stats = false
    T.config.demo_widgets = false
end

return {
    {
        name = "books",
        desc = "Tus libros: Librería, Terminados, Colecciones e Historial",
        run = function(T)
            local aire = T.aire
            realData(T)
            local steps = {
                step(T, "library", "library", function()
                    aire:showGridView("library")
                    T.eq(aire._gv.library.page, 1)
                end),
                step(T, "library_page_2", "library", function()
                    local grid = aire._gv.library
                    aire:gridPageTurn(1)
                    T.eq(grid.page, math.min(2, grid.pages))
                    if grid.pages == 1 then T.noShot() end
                end),
                step(T, "finished", "finished", function() aire:showGridView("finished") end),
                step(T, "collections", "collections", function() aire:showGridView("collections") end),
                step(T, "history", "history", function() aire:showGridView("history") end),
            }
            local last = G_reader_settings:readSetting("lastfile")
            if last and require("libs/libkoreader-lfs").attributes(last, "mode") == "file" then
                table.insert(steps, step(T, "book_menu", "history", function()
                    local base = T.windowCount()
                    aire:showBookMenu(last)
                    T.checkModal("books_book_menu", base)
                end))
            end
            table.insert(steps, step(T, "home", "home", function()
                aire:showHome()
                T.ok(aire:isHomeVisible(), "Vuelta a Inicio")
                T.noShot()
            end))
            return steps
        end,
    },
    {
        name = "statistics",
        desc = "Tus lecturas: estadísticas, calendario, hábitos y resúmenes",
        run = function(T)
            local aire = T.aire
            realData(T)
            return {
                step(T, "stats", "stats", function() aire:showStatsView() end),
                step(T, "in_progress", "in_progress", function() aire:showInProgressView() end),
                step(T, "calendar", "calendar", function() aire:showCalendarView() end),
                step(T, "calendar_prev_month", "calendar", function() aire:calendarMonth(-1) end),
                step(T, "habits", "habits", function() aire:showHabitsView() end),
                step(T, "recap_month", "recap", function() aire:showRecapView("month") end),
                step(T, "recap_year", "recap", function() aire:showRecapView("year") end),
                step(T, "recap_all", "recap", function() aire:showRecapView("all") end),
            }
        end,
    },
}
