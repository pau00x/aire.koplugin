--[[
    aire.koplugin/dev/tests/pilot.lua
    Tests piloto para validar el runner con sandbox y flujos básicos.
--]]

local UIManager = require("ui/uimanager")

return {
    {
        name = "fake_books_history_and_sheet",
        desc = "Historial ordenado por título, con tildes y ñ",
        run = function(T)
            local aire = T.aire
            local ReadHistory = require("readhistory")
            local fake_books = T.fakeBooks(6)
            -- Las rutas demo no existen en disco.
            T.patch(aire, "startGridExtraction", function() end)
            ReadHistory.hist = {}
            for i, title in ipairs({ "Zapato", "Árbol", "Año", "Bote", "Ano", "Aorta" }) do
                local book = fake_books[i]
                book.path = "demo://" .. title .. ".epub"
                ReadHistory.hist[i] = { file = book.path, time = book.time }
            end
            local build, titles = aire.buildGrid
            T.patch(aire, "buildGrid", function(self, w, h, entries, ...)
                titles = {}
                for i, book in ipairs(entries) do titles[i] = book.title end
                return build(self, w, h, entries, ...)
            end)

            local base_windows = T.windowCount()
            return {
                {
                    name = "show_history_with_fakes",
                    fn = function()
                        T.config.demo = false
                        T.config.hist_filter, T.config.hist_sort_rev = "all", false
                        aire:showGridView("history")
                        aire:setGridOption("hist_sort", "title")
                        T.eq(T.config.hist_sort, "title")
                        T.eq(table.concat(titles, ","), "Ano,Año,Aorta,Árbol,Bote,Zapato")
                        T.eq(aire.view, "history", "Vista debe ser history")
                        T.widgetVisible(aire.ui and aire.ui[1], "Historial con libros falsos debe renderizar")
                    end,
                },
                {
                    name = "open_book_hold_sheet",
                    fn = function()
                        aire:onGridBookHold(fake_books[1])
                        T.ok(T.windowCount() > base_windows, "onGridBookHold debe abrir una hoja/diálogo")
                        local top = T.topWindow("Debe haber una ventana superior")
                        T.widgetVisible(top, "La ficha del libro debe tener tamaño > 0")
                    end,
                },
                {
                    name = "close_sheet",
                    no_shot = true,
                    fn = function()
                        local top = T.topWindow()
                        UIManager:close(top)
                        T.eq(T.windowCount(), base_windows, "La ficha debe cerrarse limpiamente")
                    end,
                },
            }
        end,
    },
    {
        name = "widget_cache_invalidation",
        desc = "Los widgets se ponen al día al volver a Inicio",
        run = function(T)
            local aire = T.aire
            aire._w_cache = { _probe = { ts = os.time() } }
            aire:invalidateWidgetData()
            T.ok(next(aire._w_cache or {}) == nil, "invalidateWidgetData debe vaciar _w_cache")

            return {
                {
                    name = "go_library_and_seed_cache",
                    no_shot = true,
                    fn = function()
                        aire:showGridView("library")
                        aire._w_cache = { _probe = { ts = os.time() } }
                    end,
                },
                {
                    name = "return_home_invalidates",
                    no_shot = true,
                    fn = function()
                        aire:showHome()
                        T.ok(not (aire._w_cache and aire._w_cache._probe),
                            "Volver a Inicio desde otra pestaña debe invalidar la entrada previa de _w_cache")
                    end,
                },
            }
        end,
    },
}
