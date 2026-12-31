--[[
    aire.koplugin/dev/tests/grid_views.lua
    Tests for Library, Collections, Finished, filters, sorting, and group sheets.
--]]

local UIManager = require("ui/uimanager")

return {
    {
        name = "library_filters_and_sorts",
        desc = "Librería: páginas, filtros, orden y columnas",
        run = function(T)
            local aire = T.aire
            T.config.demo = true
            T.config.lib_filter = "all"
            return {
                {
                    name = "open_library_demo",
                    fn = function()
                        aire:showGridView("library")
                        T.eq(aire.view, "library")
                        T.widgetVisible(aire.ui and aire.ui[1], "Librería demo debe renderizar")
                    end,
                },
                {
                    name = "next_page",
                    fn = function()
                        T.eq(aire._gv.library.page, 1)
                        aire:gridPageTurn(1)
                        T.eq(aire._gv.library.page, 2)
                        T.widgetVisible(aire.ui[1], "Segunda página")
                    end,
                },
                {
                    name = "filter_reading",
                    fn = function()
                        aire:gridPageTurn(-1)
                        T.eq(aire._gv.library.page, 1)
                        T.widgetVisible(aire.ui[1], "Vuelta a la primera página")
                        aire:gridPageTurn(-1)
                        T.eq(aire._gv.library.page, 1, "Límite inferior")
                        aire:setGridOption("lib_filter", "reading")
                        T.eq(T.config.lib_filter, "reading", "lib_filter debe cambiar a reading")
                        T.widgetVisible(aire.ui and aire.ui[1], "Filtro 'reading' debe renderizar")
                    end,
                },
                {
                    name = "sort_title_3_cols",
                    fn = function()
                        T.config.grid_cols = 3
                        T.eq(aire:gridColumns(), T.screen.w > T.screen.h and 5 or 3)
                        aire:setGridOption("lib_filter", "all")
                        aire:setGridOption("lib_sort", "title")
                        T.eq(T.config.lib_sort, "title", "lib_sort debe cambiar a title")
                        T.widgetVisible(aire.ui and aire.ui[1], "Librería 3 cols orden título debe renderizar")
                    end,
                },
                {
                    name = "restore_4_cols",
                    fn = function()
                        T.config.grid_cols = 4
                        T.eq(aire:gridColumns(), T.screen.w > T.screen.h and 6 or 4)
                        aire:refreshGridView()
                        T.widgetVisible(aire.ui and aire.ui[1], "Librería 4 cols debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "collections_group_open_close",
        desc = "Entrar en una colección y volver",
        run = function(T)
            local aire = T.aire
            local ReadCollection = require("readcollection")
            local coll_items = {}
            for i = 1, 4 do
                local path = T.prepareTempEpub("coleccion_" .. i .. ".epub")
                coll_items[path] = { file = path, order = i }
            end
            -- Without a collections file, KOReader would recreate Favorites on read.
            T.patch(ReadCollection, "_read", function() end)
            T.patch(aire, "startGridExtraction", function() end)
            T.patch(ReadCollection, "coll", { ["Aire Test Coll"] = coll_items })
            T.patch(ReadCollection, "coll_settings", { ["Aire Test Coll"] = { order = 1 } })
            T.config.demo = false

            return {
                {
                    name = "open_collections",
                    fn = function()
                        aire:showGridView("collections")
                        T.eq(aire.view, "collections")
                        T.widgetVisible(aire.ui and aire.ui[1], "Colecciones debe renderizar")
                    end,
                },
                {
                    name = "open_group",
                    fn = function()
                        aire:openGridGroup("Aire Test Coll")
                        T.eq(aire._gv.collections.open, "Aire Test Coll")
                        local count
                        for _i, group in ipairs(aire._gv.collections.groups) do
                            if group.key == "Aire Test Coll" then count = #group.books end
                        end
                        T.eq(count, 4, "Libros de la colección")
                        T.widgetVisible(aire.ui and aire.ui[1], "Grupo de colección abierto debe renderizar")
                    end,
                },
                {
                    name = "close_group",
                    no_shot = true,
                    fn = function()
                        aire:closeGridGroup()
                        T.eq(aire._gv.collections.open, nil)
                        T.eq(aire.view, "collections")
                        T.widgetVisible(aire.ui and aire.ui[1], "Al cerrar grupo debe volver a Colecciones")
                    end,
                },
            }
        end,
    },
    {
        name = "finished_view_and_group_sheet",
        desc = "Terminados y la ficha de una serie",
        run = function(T)
            local aire = T.aire
            T.config.demo = true
            local base_windows = T.windowCount()
            local fake_group = {
                is_group = true,
                fake = true,
                key = "demo:Saga Test",
                title = "Saga Test",
                books = T.fakeBooks(3),
            }

            return {
                {
                    name = "open_finished",
                    fn = function()
                        aire:showGridView("finished")
                        T.eq(aire.view, "finished")
                        T.widgetVisible(aire.ui and aire.ui[1], "Vista Terminados debe renderizar")
                    end,
                },
                {
                    name = "open_group_sheet",
                    fn = function()
                        aire:onGridGroupHold(fake_group)
                        T.ok(T.windowCount() > base_windows, "onGridGroupHold debe abrir ficha de grupo")
                        T.widgetVisible(T.topWindow(), "La ficha de grupo debe tener tamaño > 0")
                    end,
                },
                {
                    name = "close_group_sheet",
                    no_shot = true,
                    fn = function()
                        UIManager:close(T.topWindow())
                        T.eq(T.windowCount(), base_windows, "La ficha de grupo debe cerrarse")
                    end,
                },
            }
        end,
    },
    {
        name = "collections_auto_author_and_genre",
        desc = "Colecciones automáticas por autor y género",
        run = function(T)
            local aire = T.aire
            local books = T.fakeBooks(2)
            for _i, book in ipairs(books) do
                book.fake, book.author, book.keywords = nil, "Autora de prueba", "Thriller"
            end
            T.patch(aire, "getLibraryBooks", function() return books, {} end)
            T.config.coll_auto_lang = false
            T.config.coll_auto_author = true
            T.config.coll_auto_genre = true
            return {
                {
                    name = "open_auto_collections",
                    fn = function()
                        aire:showGridView("collections")
                        T.eq(aire.view, "collections")
                        local auto = {}
                        for _i, group in ipairs(aire._gv.collections.groups) do
                            if group.auto then
                                T.eq(#group.books, 2)
                                auto[group.title] = true
                            end
                        end
                        T.ok(auto["Autora de prueba"], "Grupo de autora")
                        auto["Autora de prueba"] = nil
                        T.ok(next(auto), "Grupo de género")
                        T.widgetVisible(aire.ui and aire.ui[1], "Colecciones automáticas debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "book_sheet_real_epub",
        desc = "Abrir y cerrar la ficha de un libro",
        run = function(T)
            local aire = T.aire
            local tmp_epub = T.prepareTempEpub("aire_sheet_test.epub")
            local base = T.windowCount()
            aire:showBookMenu(tmp_epub)
            T.checkModal("BookSheet_epub", base)
        end,
    },
}
