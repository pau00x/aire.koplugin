--[[
    aire.koplugin/dev/tests/regressions.lua
    Tests de estados vacíos, regresiones de lógica, l10n, iconos y paginación.
--]]

local lfs = require("libs/libkoreader-lfs")
local RenderImage = require("ui/renderimage")
local _ = require("gettext")
local N_ = _.ngettext
local C_ = _.pgettext

return {
    {
        name = "cover_thumbnail_cache",
        desc = "Las portadas guardadas se ven igual que las originales",
        run = function(T)
            local Blitbuffer = require("ffi/blitbuffer")
            local Thumbs = dofile(T.plugin_dir .. "/views/grid/thumbs.lua")
            local src = T.plugin_dir .. "/dev/fixtures/aire_test.epub"
            T.ok(lfs.attributes(src, "mode") == "file", "Existe el libro de prueba")
            local bb = Blitbuffer.new(30, 45, Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            bb:paintRect(5, 5, 10, 10, Blitbuffer.COLOR_BLACK)
            Thumbs.put(src, 30, 45, bb)
            local got = Thumbs.get(src, 30, 45)
            T.ok(got ~= nil, "Se lee la miniatura guardada")
            if got then
                T.ok(got:getWidth() == 30 and got:getHeight() == 45, "Mismo tamaño")
                T.ok(got:getPixel(7, 7):getColor8().a == bb:getPixel(7, 7):getColor8().a, "Mismo píxel (negro)")
                T.ok(got:getPixel(25, 40):getColor8().a == bb:getPixel(25, 40):getColor8().a, "Mismo píxel (blanco)")
                got:free()
            end
            T.ok(Thumbs.get(src, 31, 45) == nil, "Otro tamaño de celda: otra miniatura (no existe)")
            bb:free()
        end,
    },
    {
        name = "cover_lru_cache_and_pins",
        desc = "Las portadas en pantalla no se borran de la memoria",
        run = function(T)
            local freed = {}
            local function fakeBB(id)
                local b = { id = id, freed = false, getWidth = function() return 40 end, getHeight = function() return 60 end }
                function b:free() self.freed = true; freed[id] = (freed[id] or 0) + 1 end
                return b
            end
            local fake_thumbs = {
                get = function(path) return fakeBB(path) end,
                put = function() end,
            }
            local Covers = dofile(T.plugin_dir .. "/views/grid/covers.lua")({
                getBIM = function() return nil end,
                Thumbs = fake_thumbs,
                RenderImage = RenderImage,
            })
            local cache = Covers.new(4)
            -- Página 1 fijada (2 portadas)
            cache:clearPins()
            local p1 = cache:get("book1", 40, 60, false, true)
            local p2 = cache:get("book2", 40, 60, false, true)
            -- Insertar 6 portadas no fijadas (supera max=4)
            for i = 3, 8 do
                cache:get("book" .. i, 40, 60, false, false)
            end
            T.eq(cache:count(), 4, "La caché mantiene el límite max=4")
            T.ok(not p1.freed and not p2.freed, "Las portadas fijadas de la página visible no se desalojan")
            T.ok(freed["book3"] == 1 and freed["book4"] == 1, "Las no fijadas más antiguas se liberan exactamente una vez")
            -- Al cambiar de página, se sueltan los pins y se desalojan las más viejas (book1, book2)
            cache:clearPins()
            cache:get("book9", 40, 60, false, true)
            T.ok(p1.freed, "Sin pin, la entrada más antigua se desaloja")
            cache:freeAll()
            T.eq(cache:count(), 0, "freeAll deja el contador en 0")
            for _id, n in pairs(freed) do
                T.eq(n, 1, "Ningún buffer se libera dos veces")
            end
        end,
    },
    {
        name = "library_session_cache",
        desc = "La Librería no se vuelve a leer sin motivo",
        run = function(T)
            local scans, cur_now, cur_mtime = 0, 1000, 10
            local Library = dofile(T.plugin_dir .. "/views/grid/library.lua")({
                scanBooks = function(root, out)
                    scans = scans + 1
                    table.insert(out, { path = root .. "/a.epub", mtime = cur_mtime })
                end,
                loadMetadataUnder = function() return {} end,
                now = function() return cur_now end,
                mtime = function() return cur_mtime end,
            })
            local f1, _m1, hit1 = Library.get("/books", nil)
            T.eq(scans, 1, "Primera carga escanea")
            T.ok(not hit1 and #f1 == 1, "Primera carga no viene de caché")
            local _f2, _m2, hit2 = Library.get("/books", nil)
            T.eq(scans, 1, "Segunda carga reutiliza caché")
            T.ok(hit2, "Segunda carga viene de caché")
            -- Cambio de mtime en la raíz
            cur_mtime = 20
            local _f3, _m3, hit3 = Library.get("/books", nil)
            T.eq(scans, 2, "Cambio de mtime reescanea")
            T.ok(not hit3, "No viene de caché tras cambiar mtime")
            -- Caducidad por TTL
            cur_now = cur_now + Library.TTL + 1
            Library.get("/books", nil)
            T.eq(scans, 3, "Al vencer TTL reescanea")
            -- Cambio de carpeta raíz
            Library.get("/other", nil)
            T.eq(scans, 4, "Al cambiar root reescanea")
            -- Invalidación explícita
            Library.invalidate()
            Library.get("/other", nil)
            T.eq(scans, 5, "invalidate() fuerza reescaneo")
        end,
    },
    {
        name = "library_invalidation_events",
        desc = "La Librería se pone al día al cambiar un libro o un archivo",
        run = function(T)
            local aire = T.aire
            local FileManager = require("apps/filemanager/filemanager")
            T.ok(FileManager._aire_library_hooked == true, "FileManager envuelto (borrar / renombrar / pegar)")
            aire:getLibraryBooks()
            local L = aire._gv and aire._gv.library
            T.ok(L and L.loaded, "Librería cargada")
            aire:onBookMetadataChanged()
            T.ok(not L.loaded, "BookMetadataChanged marca Librería para volver a leerla")
            aire:getLibraryBooks()
            T.ok(L.loaded, "getLibraryBooks vuelve a cargarla")
        end,
    },
    {
        name = "finished_invalidation_events",
        desc = "Terminados se pone al día al cambiar un libro",
        run = function(T)
            local aire = T.aire
            local BookList = require("ui/widget/booklist")
            T.ok(BookList._aire_status_hooked == true, "BookList envuelto (cambio de estado)")
            -- Solo cambia la caché en memoria de un libro que no existe
            T.patch(BookList, "setBookInfoCacheProperty", T.setBookInfoCacheProperty)
            local fake = "/aire_test/no_existe.epub"
            T.cleanup(function() BookList.resetBookInfoCache(fake) end)
            local function check(label, fn, reload)
                aire:getFinishedBooks()
                local F = aire._gv and aire._gv.finished
                T.ok(F and F.loaded, label .. ": Terminados cargado antes")
                fn()
                T.eq(F and F.loaded, not reload, label .. (reload and ": vuelve a leerse" or ": no se vuelve a leer"))
            end
            check("Estado", function() BookList.setBookInfoCacheProperty(fake, "status", "complete") end, true)
            T.eq(BookList.book_info_cache[fake] and BookList.book_info_cache[fake].status, "complete",
                "El original de KOReader sigue guardando el estado")
            check("Restablecer", function() BookList.setBookInfoCacheProperty(fake, "been_opened", false) end, true)
            check("Páginas", function() BookList.setBookInfoCacheProperty(fake, "pages", 10) end, false)
            check("Metadatos", function() aire:onBookMetadataChanged() end, true)
            check("Ficheros", function() aire:invalidateLibraryCache() end, true)
        end,
    },
    {
        name = "thumbs_trim_first_call",
        desc = "Las portadas guardadas no crecen sin límite",
        run = function(T)
            local Th = dofile(T.plugin_dir .. "/views/grid/thumbs.lua")
            local trims = 0
            T.patch(Th, "trim", function() trims = trims + 1 end)
            Th.maybeTrim()
            T.eq(trims, 1, "Primera llamada recorta")
            Th.maybeTrim()
            T.eq(trims, 1, "Sin escrituras nuevas no vuelve a recortar")
        end,
    },
    {
        name = "empty_states_views",
        desc = "Colecciones, Historial y Terminados sin ningún libro",
        run = function(T)
            local aire = T.aire
            local ReadHistory = require("readhistory")
            local ReadCollection = require("readcollection")
            ReadHistory.hist = {}
            T.patch(ReadCollection, "_read", function() end)
            ReadCollection.coll = {}
            ReadCollection.coll_settings = {}
            T.config.demo = false
            T.config.coll_auto_author = false
            T.config.coll_auto_genre = false
            T.config.coll_auto_lang = false
            -- Terminados también busca fuera del historial.
            T.patch(aire, "getLibraryBooks", function() return {} end)
            T.patch(aire, "_gv", {})

            return {
                {
                    name = "empty_collections",
                    fn = function()
                        aire:showGridView("collections")
                        T.eq(aire.view, "collections")
                        T.eq(#aire._gv.collections.groups, 0)
                        T.widgetVisible(aire.ui and aire.ui[1], "Colecciones vacío debe renderizar")
                    end,
                },
                {
                    name = "empty_history",
                    fn = function()
                        aire:showGridView("history")
                        T.eq(aire.view, "history")
                        T.eq(#aire._gv.history.books, 0)
                        T.widgetVisible(aire.ui and aire.ui[1], "Historial vacío debe renderizar")
                    end,
                },
                {
                    name = "empty_finished",
                    fn = function()
                        aire:showGridView("finished")
                        T.eq(aire.view, "finished")
                        T.eq(#aire._gv.finished.books, 0)
                        T.widgetVisible(aire.ui and aire.ui[1], "Terminados vacío debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "empty_home_no_lastfile",
        desc = "Inicio sin ningún libro empezado",
        run = function(T)
            local aire = T.aire
            local orig_read = G_reader_settings.readSetting
            T.patch(G_reader_settings, "readSetting", function(self, key)
                if key == "lastfile" then return nil end
                return orig_read(self, key)
            end)
            aire:invalidateWidgetData()
            aire:showHome()
            T.ok(aire:isHomeVisible(), "Home debe estar visible")
            T.widgetVisible(aire.ui and aire.ui[1], "Home sin lastfile debe renderizar")
        end,
    },
    {
        name = "history_remove_item_by_idx",
        desc = "Quitar un libro del historial quita ese y no otro",
        run = function(T)
            local ReadHistory = require("readhistory")
            local books = T.fakeBooks(3)
            ReadHistory.hist = {
                { file = books[1].path, time = 300 },
                { file = books[2].path, time = 200 },
                { file = books[3].path, time = 100 },
            }
            ReadHistory:removeItem(ReadHistory.hist[2], 2, true)
            T.eq(#ReadHistory.hist, 2, "Deben quedar 2 elementos en hist")
            T.eq(ReadHistory.hist[1].file, books[1].path, "Debe conservarse el 1")
            T.eq(ReadHistory.hist[2].file, books[3].path, "Debe conservarse el 3 (no borrar el último)")
        end,
    },
    {
        name = "collection_add_and_remove_in_memory",
        desc = "Añadir y quitar un libro de una colección",
        run = function(T)
            local ReadCollection = require("readcollection")
            local tmp_epub = T.prepareTempEpub("aire_coll_test.epub")
            ReadCollection.coll = {}
            ReadCollection.coll_settings = {}
            ReadCollection:addCollection("AireSandboxColl")
            ReadCollection:addItem(tmp_epub, "AireSandboxColl")
            T.ok(ReadCollection:isFileInCollection(tmp_epub, "AireSandboxColl"),
                "El libro debe estar en la colección")
            ReadCollection:removeItem(tmp_epub, "AireSandboxColl", true)
            T.ok(not ReadCollection:isFileInCollection(tmp_epub, "AireSandboxColl"),
                "El libro debe haberse quitado de la colección")
        end,
    },
    {
        name = "l10n_koreader_preserved",
        desc = "Aire no cambia las traducciones de KOReader",
        run = function(T)
            local ok_str = _("OK")
            T.ok(type(ok_str) == "string" and #ok_str > 0, "_('OK') debe devolver texto válido")
            local p1 = N_("%d book", "%d books", 1)
            local p2 = N_("%d book", "%d books", 2)
            T.ok(type(p1) == "string" and type(p2) == "string", "N_() debe devolver strings válidos")
            local aire_ctx = C_("aire", "Reading")
            T.ok(type(aire_ctx) == "string" and #aire_ctx > 0, "C_('aire', 'Reading') debe devolver texto válido")
            local ok_l10n, aire_l10n = pcall(dofile, T.plugin_dir .. "/core/l10n.lua")
            T.ok(ok_l10n and type(aire_l10n) == "table", "core/l10n.lua debe cargar sin errores")
        end,
    },
    {
        name = "icons_resolve_aire_svg",
        desc = "Todos los iconos de Aire existen y se ven",
        run = function(T)
            local icons_dir = T.plugin_dir .. "/icons"
            local count = 0
            for entry in lfs.dir(icons_dir) do
                if entry:match("%.svg$") then
                    count = count + 1
                    local path = icons_dir .. "/" .. entry
                    local bb = RenderImage:renderImageFile(path, false, 48, 48)
                    T.ok(bb ~= nil, "Falla SVG: " .. entry)
                    bb:free()
                end
            end
            T.ok(count >= 40, "Se esperaban al menos 40 iconos SVG en icons/, encontrados: " .. count)
        end,
    },
}
