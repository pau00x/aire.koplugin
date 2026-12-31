--[[
    aire.koplugin/dev/tests/reader_flows.lua
    Flujo real de lector usando un EPUB temporal en /tmp/aire_test_books/.
    No toca los libros reales del usuario ni sus .sdr ni statistics.sqlite3.
--]]

local UIManager = require("ui/uimanager")
local logger = require("logger")

return {
    {
        name = "open_fake_epub_and_screens",
        desc = "Abrir un libro: índice, mapa, páginas, estado y ficha",
        run = function(T)
            local ReaderUI = require("apps/reader/readerui")
            local tmp_epub = T.prepareTempEpub("aire_test.epub")
            local opened = false

            ReaderUI:showReader(tmp_epub, nil, false, false, function()
                opened = true
            end)

            local function getRui()
                local rui = ReaderUI.instance
                T.ok(rui ~= nil, "ReaderUI.instance debe existir")
                T.ok(rui.document ~= nil, "El documento EPUB falso debe estar cargado")
                if rui.statistics then
                    rui.statistics.is_enabled = false
                end
                return rui
            end

            local function checkAndCloseTop(label)
                local top = T.topWindow(label .. " debe abrir una ventana")
                T.neq(top, ReaderUI.instance, label .. " debe abrir otra ventana")
                T.widgetVisible(top, label .. " debe tener tamaño > 0")
                T.shot(label)
                UIManager:close(top)
            end

            return {
                {
                    name = "verify_reader_opened",
                    wait = 0.6,
                    fn = function()
                        T.ok(opened or (ReaderUI.instance and ReaderUI.instance.document),
                            "El EPUB falso debe haberse abierto en ReaderUI")
                        local rui = getRui()
                        rui:handleEvent(require("ui/event"):new("GotoPage", 12))
                    end,
                },
                {
                    name = "open_and_close_toc",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.toc and rui.toc.onShowToc, "toc.onShowToc disponible")
                        rui.toc:onShowToc()
                        checkAndCloseTop("TOC")
                    end,
                },
                {
                    name = "open_and_close_bookmap",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.thumbnail and rui.thumbnail.onShowBookMap, "thumbnail.onShowBookMap disponible")
                        rui.thumbnail:onShowBookMap()
                        checkAndCloseTop("BookMap_no_scroll")

                        if rui.toc and rui.document then
                            local fake_toc = {}
                            for i = 1, 40 do
                                table.insert(fake_toc, { page = (i - 1) * 10 + 1, depth = 1, title = "Chapter " .. i })
                            end
                            T.patch(rui.document, "getPageCount", function() return 400 end)
                            T.patch(rui.toc, "toc", fake_toc)
                            rui.thumbnail:onShowBookMap()
                            checkAndCloseTop("BookMap_with_scroll")
                        end
                    end,
                },
                {
                    name = "open_pagebrowser",
                    wait = 0.1,
                    no_shot = true,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.thumbnail and rui.thumbnail.onShowPageBrowser, "thumbnail.onShowPageBrowser disponible")
                        rui.thumbnail:onShowPageBrowser()
                        pcall(function() UIManager:forceRePaint() end)
                    end,
                },
                {
                    name = "close_pagebrowser",
                    wait = 1.5,
                    fn = function()
                        checkAndCloseTop("PageBrowser")
                    end,
                },
                {
                    name = "open_and_close_bookstatus",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.status and rui.status.onShowBookStatus, "status.onShowBookStatus disponible")
                        local ds = rui.doc_settings
                        if ds and ds.readSetting and ds.saveSetting then
                            local orig_sum = ds:readSetting("summary")
                            T.cleanup(function() ds:saveSetting("summary", orig_sum) end)
                            ds:saveSetting("summary", {
                                status = "reading",
                                rating = 4,
                                note = "Reseña de prueba para verificar valoración y notas.",
                                modified = "2026-11-17",
                            })
                        end
                        rui.status:onShowBookStatus()
                        checkAndCloseTop("BookStatus")
                    end,
                },
                {
                    name = "open_and_close_bookinfo",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.bookinfo and rui.bookinfo.onShowBookInfo, "bookinfo.onShowBookInfo disponible")
                        rui.bookinfo:onShowBookInfo()
                        checkAndCloseTop("BookInfo")
                    end,
                },
                {
                    name = "close_reader_and_restore_fm",
                    wait = 0.1,
                    no_shot = true,
                    fn = function()
                        local rui = getRui()
                        rui:onClose(false)
                        local FM = require("apps/filemanager/filemanager")
                        if not FM.instance then
                            FM:showFiles()
                        end
                    end,
                },
            }
        end,
    },
    {
        name = "bookmarks_search_and_menus",
        desc = "Marcadores, búsqueda y menús de un libro",
        run = function(T)
            local ReaderUI = require("apps/reader/readerui")
            local tmp_epub = T.prepareTempEpub("aire_test_menus.epub")
            local opened = false

            ReaderUI:showReader(tmp_epub, nil, false, false, function()
                opened = true
            end)

            local function getRui()
                local rui = ReaderUI.instance
                T.ok(rui ~= nil and rui.document ~= nil, "ReaderUI y documento deben estar abiertos")
                if rui.statistics then rui.statistics.is_enabled = false end
                return rui
            end

            local function checkAndCloseTop(label)
                local top = T.topWindow(label .. " debe abrir una ventana")
                T.neq(top, ReaderUI.instance, label .. " debe abrir otra ventana")
                T.widgetVisible(top, label .. " debe tener tamaño > 0")
                T.shot(label)
                UIManager:close(top)
            end

            return {
                {
                    name = "verify_reader_opened",
                    wait = 0.6,
                    no_shot = true,
                    fn = function()
                        T.ok(opened or (ReaderUI.instance and ReaderUI.instance.document),
                            "El EPUB falso debe haberse abierto")
                        getRui()
                    end,
                },
                {
                    name = "bookmarks_with_data_and_empty",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        local ann = rui.annotation
                        T.ok(ann ~= nil and rui.bookmark and rui.bookmark.onShowBookmark, "Bookmark disponible")
                        T.patch(ann, "annotations", {
                            -- Contenido del libro de prueba (como lo escribiría el lector): en
                            -- español, con los capítulos de dev/fixtures/aire_test.epub
                            { page = 1, pageno = 1, drawer = "lighten", chapter = "Capítulo 1: El despertar", datetime = "2026-11-17 10:00:00",
                              text = "La luz del alba entraba por la ventana cuando abrió los ojos por primera vez en días.",
                              note = "Nota personal larga para comprobar cómo se ajusta el texto dentro de la tarjeta y si se corta bien con puntos suspensivos al pasar de dos líneas." },
                            { page = 5, pageno = 5, drawer = "lighten", chapter = "Capítulo 2: La torre gris", datetime = "2026-11-17 10:05:00",
                              text = "Subrayado sin nota." },
                            { page = 9, pageno = 9, chapter = "Capítulo 3: El archivo", datetime = "2026-11-17 10:10:00",
                              text = "Marcador en la página 9" },
                        })
                        rui.bookmark:onShowBookmark()
                        T.shot("Bookmarks_with_data")
                        local bm_menu = rui.bookmark.bookmark_menu and rui.bookmark.bookmark_menu[1]
                        T.ok(bm_menu ~= nil, "Lista de marcadores abierta")
                        -- Mini menú de las tres rayas (ButtonDialog en modo lista)
                        if bm_menu.onLeftButtonTap then
                            bm_menu:onLeftButtonTap()
                            checkAndCloseTop("Bookmarks_menu")
                        end
                        -- Mantener pulsado un marcador: detalles
                        local first = bm_menu.item_table and bm_menu.item_table[1]
                        -- Igual que con el dedo: gesto "hold" sobre la primera tarjeta,
                        -- por el camino normal de KOReader (UIManager -> MenuItem)
                        local item1
                        for _k, child in ipairs(bm_menu.item_group or {}) do
                            if child.entry and child.dimen then item1 = child break end
                        end
                        T.ok(first and item1, "Primera tarjeta de marcadores")
                        if item1 then
                            local Event = require("ui/event")
                            local Geom = require("ui/geometry")
                            local d = item1.dimen
                            local held = false
                            local orig_hold = item1.onHoldSelect
                            item1.onHoldSelect = function(...) held = true return orig_hold(...) end
                            local hold_ges = item1.ges_events and item1.ges_events.HoldSelect
                                and item1.ges_events.HoldSelect[1] and item1.ges_events.HoldSelect[1].ges or "hold"
                            local st0 = #UIManager._window_stack
                            UIManager:sendEvent(Event:new("Gesture", {
                                ges = hold_ges, pos = Geom:new{ x = d.x + math.floor(d.w / 2), y = d.y + math.floor(d.h / 2), w = 0, h = 0 },
                                time = require("ui/time").now(),
                            }))
                            item1.onHoldSelect = rawget(item1, "_aire_bm_card") and orig_hold or nil
                            local held_open = #UIManager._window_stack > st0
                            if not held_open then
                                logger.warn("Aire/Test: mantener pulsado marcador: gesto", hold_ges, "dimen", d,
                                    "llega al item:", held)
                            end
                            T.ok(held_open, "Mantener pulsado un marcador abre los detalles")
                            if held_open then checkAndCloseTop("Bookmark_details_by_hold") end
                        end
                        if first then
                            rui.bookmark:showBookmarkDetails(first)
                            checkAndCloseTop("Bookmark_details")
                            -- Nota: caja de ~6 líneas con el teclado
                            rui.bookmark:setBookmarkNote(first)
                            T.shot("Bookmark_note")
                            -- Encima va el teclado: cerrar el teclado y la ventana de la nota
                            for _k = 1, 2 do
                                local st = UIManager._window_stack
                                local top = st[#st] and st[#st].widget
                                if top and (top.getInputText or top.is_keyboard or (top.name or ""):find("Keyboard")) then
                                    UIManager:close(top)
                                end
                            end
                        end
                        UIManager:close(rui.bookmark.bookmark_menu)
                        ann.annotations = {}
                        rui.bookmark:onShowBookmark()
                        checkAndCloseTop("Bookmarks_empty")
                    end,
                },
                {
                    name = "search_results",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        local rs = rui.search
                        T.ok(rs ~= nil and rs.onShowFindAllResults, "ReaderSearch disponible")
                        T.patch(rs, "last_search_hash", "aire_test_hash")
                        T.patch(rs, "last_search_text", "Oscuridad")
                        T.patch(rs, "findall_results", {
                            { idx = 1, start = 1, mandatory = "1", text = "…la búsqueda de Oscuridad y la paginación…" },
                            { idx = 2, start = 4, mandatory = "4", text = "…entre la Oscuridad de la noche…" },
                        })
                        rs:onShowFindAllResults()
                        checkAndCloseTop("Search_results")
                    end,
                },
                {
                    name = "reader_top_menu",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.menu and rui.menu.onShowMenu, "ReaderMenu disponible")
                        rui.menu:onShowMenu(1)
                        checkAndCloseTop("ReaderMenu")
                    end,
                },
                {
                    name = "current_book_statistics",
                    wait = 0.1,
                    fn = function()
                        local KeyValuePage = require("ui/widget/keyvaluepage")
                        local _t = require("gettext")
                        -- Mismo título y forma de filas que ReaderStatistics:getCurrentStat()
                        local page = KeyValuePage:new{
                            title = _t("Current statistics"),
                            kv_pairs = {
                                { _t("Time spent reading this session"), "0:25:10" },
                                { _t("Pages read this session"), 18, separator = true },
                                { _t("Time spent reading today") .. " ▸", "1:05:00", callback = function() end },
                                { _t("Pages read today"), 48, separator = true },
                                { _t("Total time spent on this book"), "15:02:00" },
                                { _t("Time spent reading"), "14:20:00" },
                                { _t("Estimated reading time left") .. " ⓘ", "7:50:00", callback = function() end },
                                { _t("Days reading this book") .. " ▸", 9, callback = function() end },
                                { _t("Average time per day"), "1:35:00", separator = true },
                                { _t("Book start date"), "(9 days ago) 9 Nov 2026" },
                                { _t("Estimated finish date") .. " ⓘ", "(in 6 days) 24 Nov 2026", callback = function() end },
                                { _t("Current page/Total pages"), "712 / 1150 (62%)" },
                                { _t("Pages read"), "712 (62%)" },
                                { _t("Average time per page"), "1:05", separator = true },
                                { _t("Book highlights"), 12 },
                                { _t("Book notes"), 3 },
                            },
                        }
                        T.ok(page and page.build ~= nil, "Debe ser la pantalla de Aire (ui/pages.lua)")
                        UIManager:show(page)
                        checkAndCloseTop("CurrentBookStatistics")
                    end,
                },
                {
                    name = "highlight_menu",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        local hl = rui.highlight
                        T.ok(hl and hl.onShowHighlightMenu, "ReaderHighlight disponible")
                        local xp = rui.document.getXPointer and rui.document:getXPointer() or nil
                        T.patch(hl, "selected_text", { text = "bruma", pos0 = xp, pos1 = xp })
                        hl:onShowHighlightMenu()
                        checkAndCloseTop("HighlightMenu")
                        pcall(hl.clear, hl)
                    end,
                },
                {
                    name = "dictionary_popup",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        local DictQuickLookup = require("ui/widget/dictquicklookup")
                        local win = DictQuickLookup:new{
                            ui = rui,
                            highlight = rui.highlight,
                            word = "bruma",
                            results = { {
                                dict = "Diccionario de prueba",
                                word = "bruma",
                                definition = "Niebla, y especialmente la que se forma sobre el mar.\nMezcla de nubes bajas y vapor.",
                            } },
                            is_wiki = false,
                        }
                        UIManager:show(win)
                        checkAndCloseTop("DictionaryPopup")
                    end,
                },
                {
                    -- Varios resultados: puntos, sin flechas y el alto de cada definición
                    name = "dictionary_multi",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        local DictQuickLookup = require("ui/widget/dictquicklookup")
                        local function res(dict, definition, is_html)
                            return { dict = dict, word = "bruma", definition = definition, is_html = is_html }
                        end
                        local results = {
                            res("Diccionario de prueba", "Niebla, y especialmente la que se forma sobre el mar.\nMezcla de nubes bajas y vapor."),
                            res("Diccionario largo", string.rep("Niebla que se forma sobre el mar y tarda en levantarse. ", 60)),
                            res("Diccionario HTML", "<b>bruma</b><ol><li>Niebla ligera.</li><li>Oscuridad.</li></ol>", true),
                        }
                        for i = 4, 12 do results[i] = res("Diccionario " .. i, "Definición " .. i) end
                        local win = DictQuickLookup:new{ ui = rui, highlight = rui.highlight, word = "bruma",
                            results = results, is_wiki = false }
                        UIManager:show(win)
                        UIManager:forceRePaint()
                        local function height() return win.dict_frame:getSize().h end
                        local h1 = height()
                        T.shot("DictionaryMulti_1")
                        T.ok(not win.button_table:getButtonById("next_dict"), "Sin flechas")
                        local Geom = require("ui/geometry")
                        local function swipe(dir)
                            local d = win.dict_frame.dimen
                            win:onSwipe(nil, { ges = "swipe", direction = dir, pos = Geom:new{ x = d.x + 20, y = d.y + 20, w = 0, h = 0 } })
                            UIManager:forceRePaint()
                            d = win.dict_frame.dimen
                            local bottom = require("device").screen:getHeight() - package.loaded.aire_screen.sheetBottom()
                            T.eq(d.y + d.h, bottom, "La ventana sigue pegada abajo")
                        end
                        swipe("west")
                        T.eq(win.dict_index, 2, "Deslizar pasa al siguiente")
                        T.ok(height() > h1, "La definición larga agranda la ventana")
                        T.shot("DictionaryMulti_2")
                        swipe("west")
                        T.shot("DictionaryMulti_3")
                        swipe("east"); swipe("east")
                        T.eq(win.dict_index, 1, "Deslizar vuelve al anterior")
                        T.eq(height(), h1, "Mismo alto al volver")
                        win:changeDictionary(12)
                        UIManager:forceRePaint()
                        T.shot("DictionaryMulti_12")
                        UIManager:close(win)
                    end,
                },
                {
                    name = "skim_document",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.gotopage and rui.gotopage.onShowSkimtoDialog, "Vista rápida disponible")
                        rui.gotopage:onShowSkimtoDialog()
                        checkAndCloseTop("SkimDocument")
                    end,
                },
                {
                    name = "reader_bottom_menu",
                    wait = 0.1,
                    fn = function()
                        local rui = getRui()
                        T.ok(rui.config and rui.config.onShowConfigMenu, "ReaderConfig disponible")
                        rui.config:onShowConfigMenu()
                        local dlg = rui.config.config_dialog
                        local n = dlg and dlg.config_options and #dlg.config_options or 1
                        -- Una captura por pestaña (Orientación, Márgenes, Diseño, Texto, Contraste, Más)
                        for i = 1, n do
                            dlg:onShowConfigPanel(i)
                            UIManager:forceRePaint()
                            T.shot("ReaderConfig_tab" .. i)
                        end
                        UIManager:close(dlg)
                    end,
                    no_shot = true,
                },
                {
                    name = "close_reader_and_restore_fm",
                    wait = 0.1,
                    no_shot = true,
                    fn = function()
                        local rui = getRui()
                        rui:onClose(false)
                        local FM = require("apps/filemanager/filemanager")
                        if not FM.instance then
                            FM:showFiles()
                        end
                    end,
                },
            }
        end,
    },
}
