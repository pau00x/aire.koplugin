--[[
    aire.koplugin/views/grid/providers.lua
    Datos de cada pestaña: Librería, Colecciones, Historial y Terminados.
    Lo carga views/grid/init.lua (G: lo que comparten los tres archivos).
    OJO: no usar "_" como variable de bucle (tapa a gettext).
--]]

return function(Aire, ctx, G)
    local BookList = require("ui/widget/booklist")
    local lfs = require("libs/libkoreader-lfs")
    local _ = require("gettext")
    local N_ = _.ngettext
    local T = require("ffi/util").template
    local C_ = _.pgettext

    local config = ctx.config
    local Library, libRoot = G.Library, G.libRoot
    local Books, LISTS = G.Books, G.LISTS
    local getBIM, loadMetadataUnder = Books.getBIM, Books.loadMetadataUnder
    local metaIn, makeBook, isAutoKey, groupRank = Books.metaIn, Books.makeBook, Books.isAutoKey, Books.groupRank
    local lowerKey, byTitle, sortEntries, filterBooks = Books.lowerKey, Books.byTitle, Books.sortEntries, Books.filterBooks
    local countDone, booksAndDone = Books.countDone, Books.booksAndDone

    -------------------------------------------------------------------------
    -- Proveedores: datos, nivel actual (lista / grupo abierto), acciones
    -- level() devuelve:
    --   entries, group (si hay uno abierto), counts (texto),
    --   filters = { list, key } o nil, sorts = { list, key } o nil, empty (texto)
    -------------------------------------------------------------------------
    local P = {}

    P.library = {
        load = function(self, L)
            local root = libRoot()
            local BIM = getBIM()
            local files, meta = Library.get(root, BIM)
            local books, by_series, missing = {}, {}, {}
            for _i, f in ipairs(files) do
                local m = meta[f.path]
                if not m then table.insert(missing, f.path) end
                local book = makeBook(f.path, m, f.mtime)
                table.insert(books, book)
                if book.series then
                    by_series[book.series] = by_series[book.series] or {}
                    table.insert(by_series[book.series], book)
                end
            end
            -- Series con 2 o más libros: una pila
            local groups = {}
            for name, list in pairs(by_series) do
                if #list >= 2 then
                    table.sort(list, function(a, b)
                        local ia, ib = a.series_index or math.huge, b.series_index or math.huge
                        if ia ~= ib then return ia < ib end
                        return byTitle(a, b)
                    end)
                    local mtime = 0
                    for _j, b in ipairs(list) do
                        b.in_group = true
                        if b.mtime > mtime then mtime = b.mtime end
                    end
                    table.insert(groups, {
                        is_group = true, key = name, title = name, sort_title = name,
                        author = list[1].author, books = list, mtime = mtime, rank = groupRank(list),
                    })
                end
            end
            L.books, L.groups = books, groups
            return missing
        end,
        level = function(self, L)
            if L.open then
                for _i, g in ipairs(L.groups) do
                    if g.key == L.open then
                        -- Serie: por número, sin filtros ni orden
                        return { entries = g.books, group = g, counts = booksAndDone(g.books),
                                 empty = _("Empty series") }
                    end
                end
                L.open = nil
            end
            local filter = config.lib_filter or "all"
            local entries
            if filter == "all" then
                entries = {}
                for _i, b in ipairs(L.books) do
                    if not b.in_group then table.insert(entries, b) end
                end
                for _i, g in ipairs(L.groups) do table.insert(entries, g) end
            else
                entries = filterBooks(L.books, filter)
            end
            sortEntries(entries, config.lib_sort or "smart", config.lib_sort_rev == true,
                filter == "all" and config.lib_mixed == false)
            local counts
            if filter == "all" then
                local parts = { T(N_("%1 book", "%1 books", #L.books), #L.books) }
                if #L.groups > 0 then table.insert(parts, T(N_("%1 series", "%1 series", #L.groups), #L.groups)) end
                do local done = countDone(L.books); table.insert(parts, T(N_("%1 finished", "%1 finished", done), done)) end
                counts = table.concat(parts, " · ")
            else
                counts = T(N_("%1 book", "%1 books", #entries), #entries)
            end
            return {
                entries = entries, counts = counts,
                filters = { list = LISTS.FILTERS_BOOKS, key = "lib_filter" },
                sorts = { list = LISTS.SORTS_LIBRARY, key = "lib_sort", default = "smart",
                          mixed_key = (filter == "all") and "lib_mixed" or nil },
                empty = filter == "all" and _("No books in home folder") or _("No books with this filter"),
            }
        end,
    }

    P.collections = {
        load = function(self, L)
            local ReadCollection = require("readcollection")
            pcall(ReadCollection._read, ReadCollection)
            local BIM = getBIM()
            local meta = loadMetadataUnder(BIM, nil)
            local missing, groups = {}, {}
            local default_title = (self.ui.collections and self.ui.collections.default_collection_title) or _("Favorites")
            for name, coll in pairs(ReadCollection.coll or {}) do
                local books = {}
                for path, item in pairs(coll) do
                    if lfs.attributes(path, "mode") == "file" then
                        local m = metaIn(meta, BIM, path)
                        if not m then table.insert(missing, path) end
                        local b = makeBook(path, m, lfs.attributes(path, "modification"))
                        b.order = item.order
                        table.insert(books, b)
                    end
                end
                sortEntries(books, "manual")
                local settings = ReadCollection.coll_settings and ReadCollection.coll_settings[name] or {}
                local title = name == ReadCollection.default_collection_name and default_title or name
                table.insert(groups, {
                    is_group = true, key = name, title = title, sort_title = title,
                    books = books, order = settings.order, mtime = 0, rank = groupRank(books),
                })
            end
            sortEntries(groups, "manual") -- mismo orden que la lista de colecciones de KOReader
            -- Automáticas por autor y por género (palabra clave): se calculan
            -- cada vez desde la Librería y no se guardan en KOReader.
            if config.coll_auto_author ~= false or config.coll_auto_genre or config.coll_auto_lang then
                local lib_books, lib_groups = self:getLibraryBooks()
                local all_books, seen_all = {}, {}
                local function collectBook(b)
                    if b.fake or seen_all[b.path] then return end
                    seen_all[b.path] = true
                    table.insert(all_books, b)
                end
                for _i, b in ipairs(lib_books or {}) do collectBook(b) end
                for _i, g in ipairs(lib_groups or {}) do
                    for _j, b in ipairs(g.books or {}) do collectBook(b) end
                end

                local function copyBook(b)
                    local copy = {}
                    for k, v in pairs(b) do copy[k] = v end
                    copy.order = nil
                    return copy
                end

                local Genres = package.loaded.aire_genres

                if config.coll_auto_author ~= false then
                    local by, labels, keys = {}, {}, {}
                    for _i, b in ipairs(all_books) do
                        if b.author and b.author ~= "" then
                            local ak = Genres and Genres.authorKey(b.author) or b.author
                            if ak ~= "" then
                                if not by[ak] then
                                    by[ak] = {}
                                    labels[ak] = b.author
                                    table.insert(keys, ak)
                                elseif Genres then
                                    labels[ak] = Genres.betterLabel(labels[ak], b.author)
                                end
                                table.insert(by[ak], copyBook(b))
                            end
                        end
                    end
                    table.sort(keys, function(a, b) return lowerKey(labels[a]) < lowerKey(labels[b]) end)
                    local n = 0
                    for _i, ak in ipairs(keys) do
                        local books = by[ak]
                        if #books >= LISTS.AUTO.MIN then
                            n = n + 1
                            local author = labels[ak]
                            sortEntries(books, "title")
                            table.insert(groups, {
                                is_group = true, auto = true, key = LISTS.AUTO.AUTHOR .. ak, title = author,
                                sort_title = author, books = books, order = 100000 + n, mtime = 0,
                                rank = groupRank(books),
                            })
                        end
                    end
                end

                if config.coll_auto_genre then
                    local by, labels, keys = {}, {}, {}
                    for _i, b in ipairs(all_books) do
                        if b.keywords and b.keywords ~= "" then
                            local extracted = Genres and Genres.extractGenres(b.keywords) or nil
                            if extracted then
                                for _j, g in ipairs(extracted) do
                                    if not by[g.key] then
                                        by[g.key] = {}
                                        labels[g.key] = g.label
                                        table.insert(keys, g.key)
                                    elseif not g.canonical then
                                        labels[g.key] = Genres.betterLabel(labels[g.key], g.label)
                                    end
                                    table.insert(by[g.key], copyBook(b))
                                end
                            else
                                local book_seen = {}
                                local sep = b.keywords:find("\n", 1, true) and "[^\n]+" or "[^,;]+"
                                for raw in b.keywords:gmatch(sep) do
                                    local kw = raw:match("^%s*(.-)%s*$")
                                    kw = kw and (kw:match("^(.-)%s*%-%-") or kw)
                                    if kw and kw ~= "" then
                                        local lk = kw:lower()
                                        if not book_seen[lk] then
                                            book_seen[lk] = true
                                            if not by[lk] then
                                                by[lk] = {}
                                                labels[lk] = kw
                                                table.insert(keys, lk)
                                            end
                                            table.insert(by[lk], copyBook(b))
                                        end
                                    end
                                end
                            end
                        end
                    end
                    table.sort(keys, function(a, b) return lowerKey(labels[a]) < lowerKey(labels[b]) end)
                    local n = 0
                    for _i, lk in ipairs(keys) do
                        local books = by[lk]
                        if #books >= LISTS.AUTO.MIN then
                            n = n + 1
                            local genre = labels[lk]
                            sortEntries(books, "title")
                            table.insert(groups, {
                                is_group = true, auto = true, key = LISTS.AUTO.GENRE .. lk, title = genre,
                                sort_title = genre, books = books, order = 200000 + n, mtime = 0,
                                rank = groupRank(books),
                            })
                        end
                    end
                end

                if config.coll_auto_lang and Genres and Genres.extractLanguages then
                    local by, labels, keys = {}, {}, {}
                    for _i, b in ipairs(all_books) do
                        if b.language and b.language ~= "" then
                            for _j, lang in ipairs(Genres.extractLanguages(b.language)) do
                                if not by[lang.key] then
                                    by[lang.key] = {}
                                    labels[lang.key] = lang.label
                                    table.insert(keys, lang.key)
                                end
                                table.insert(by[lang.key], copyBook(b))
                            end
                        end
                    end
                    table.sort(keys, function(a, b) return lowerKey(labels[a]) < lowerKey(labels[b]) end)
                    local n = 0
                    for _i, lk in ipairs(keys) do
                        local books = by[lk]
                        if #books >= LISTS.AUTO.MIN then
                            n = n + 1
                            local lang_label = labels[lk]
                            sortEntries(books, "title")
                            table.insert(groups, {
                                is_group = true, auto = true, key = LISTS.AUTO.LANG .. lk, title = lang_label,
                                sort_title = lang_label, books = books, order = 300000 + n, mtime = 0,
                                rank = groupRank(books),
                            })
                        end
                    end
                end
            end
            L.groups = groups
            return missing
        end,
        level = function(self, L)
            if L.open then
                for _i, g in ipairs(L.groups) do
                    if g.key == L.open then
                        local filter = config.coll_filter or "all"
                        local entries = filterBooks(g.books, filter)
                        sortEntries(entries, config.coll_sort or "manual", config.coll_sort_rev == true)
                        return {
                            entries = entries, group = g,
                            counts = filter == "all" and booksAndDone(g.books) or T(N_("%1 book", "%1 books", #entries), #entries),
                            filters = { list = LISTS.FILTERS_BOOKS, key = "coll_filter" },
                            sorts = { list = LISTS.SORTS_COLLECTION, key = "coll_sort", default = "manual" },
                            empty = filter == "all" and _("Empty collection") or _("No books with this filter"),
                        }
                    end
                end
                L.open = nil
            end
            -- Filtros por estado de la colección: Leyendo = empezada (algún
            -- libro leyéndose, o terminados algunos pero no todos); Nuevos = sin
            -- empezar; Terminados = todos terminados. Las vacías solo en Todos.
            local filter = config.coll_list_filter or "all"
            local want = ({ reading = 0, new = 2, complete = 3 })[filter]
            local entries, total = {}, 0
            for _i, g in ipairs(L.groups) do
                total = total + #g.books
                if filter == "all" or (#g.books > 0 and g.rank == want) then
                    table.insert(entries, g)
                end
            end
            sortEntries(entries, config.coll_list_sort or "manual", config.coll_list_sort_rev == true)
            local n_entries = #entries
            if filter == "all" or n_entries > 0 then
                table.insert(entries, 1, { is_action = true, action = "new_collection", title = _("New collection") })
            end
            return {
                entries = entries,
                counts = filter == "all"
                    and (T(N_("%1 collection", "%1 collections", #L.groups), #L.groups) .. " · " .. T(N_("%1 book", "%1 books", total), total))
                    or T(N_("%1 collection", "%1 collections", n_entries), n_entries),
                filters = { list = LISTS.FILTERS_BOOKS, key = "coll_list_filter" },
                sorts = { list = LISTS.SORTS_COLL_LIST, key = "coll_list_sort", default = "manual" },
                empty = filter == "all" and _("No collections") or _("No collections with this filter"),
            }
        end,
        remove = function(self, L, book)
            if isAutoKey(L.open) then return nil end -- automática: los libros se calculan
            return {
                text = C_("aire", "Remove from collection"),
                callback = function()
                    require("readcollection"):removeItem(book.path, L.open)
                    self:reloadGridView("collections")
                end,
            }
        end,
    }

    -- Terminados (se abre desde la casilla de Estadísticas): libros del
    -- historial marcados como terminados; fecha = summary.modified
    P.finished = {
        load = function(self, L)
            local ReadHistory = require("readhistory")
            local BIM = getBIM()
            local meta = loadMetadataUnder(BIM, nil)
            local missing, books = {}, {}
            -- Candidatos: el historial y también la Librería (libros marcados como
            -- terminados sin haberlos abierto no están en el historial)
            local candidates, seen = {}, {}
            -- Clave = ruta con /mnt/base-us -> /mnt/us (en el Kindle son la misma
            -- carpeta). Antes era solo el nombre del archivo: dos libros con el
            -- mismo nombre en carpetas distintas contaban como uno.
            local function add(path, time)
                local key = path and path:gsub("^/mnt/base%-us/", "/mnt/us/")
                if path and key and not seen[key] then
                    seen[key] = true
                    table.insert(candidates, { file = path, time = time })
                end
            end
            for _i, item in ipairs(ReadHistory.hist or {}) do
                if not item.dim then add(item.file, item.time) end
            end
            for _i, b in ipairs(self:getLibraryBooks()) do
                if not b.fake then add(b.path, b.mtime) end
            end
            for _i, item in ipairs(candidates) do
                if lfs.attributes(item.file, "mode") == "file" and BookList.getBookStatus(item.file) == "complete" then
                    local m = metaIn(meta, BIM, item.file)
                    if not m then table.insert(missing, item.file) end
                    local b = makeBook(item.file, m, item.time)
                    local ok_ds, ds = pcall(BookList.getDocSettings, item.file)
                    local summary = ok_ds and ds and ds:readSetting("summary")
                    local mod = summary and summary.modified
                    if type(mod) == "string" then
                        local y, mo, d = mod:match("^(%d+)-(%d+)-(%d+)")
                        if y then
                            b.mtime = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 }
                            b.finished_year = y
                            b.finished_month = tonumber(mo)
                        end
                    end
                    table.insert(books, b)
                end
            end
            L.books = books
            return missing
        end,
        level = function(self, L)
            local p = L.period
            local year = p and tostring(p.year or os.date("%Y")) or os.date("%Y")
            local month = (p and tonumber(p.month)) or tonumber(os.date("%m"))
            local filter = p and (p.mode == "month" and "month" or (p.mode == "all" and "all" or "year"))
                or (config.fin_filter or "year")
            local entries = {}
            for _i, b in ipairs(L.books) do
                if filter == "all" or (b.finished_year == year
                        and (filter == "year" or b.finished_month == month)) then
                    table.insert(entries, b)
                end
            end
            sortEntries(entries, config.fin_sort or "recent", config.fin_sort_rev == true)
            local month_name = require("datetime").longMonthTranslation[({ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" })[month]]
            local back_title = _("Finished books")
            if p then
                local period_label = filter == "month" and T(C_("aire", "%1 %2"), month_name, year)
                    or (filter == "year" and year or _("All time"))
                back_title = T(_("Finished books · %1"), period_label)
            end
            return {
                entries = entries,
                back = { title = back_title, action = function() self:goBack(function() self:showStatsView() end) end },
                counts = T(N_("%1 finished book", "%1 finished books", #entries), #entries),
                filters = not p and { list = { { id = "month", label = month_name }, { id = "year", label = year },
                                     { id = "all", label = _("Always") } },
                            key = "fin_filter", default = "year" } or nil,
                sorts = { list = LISTS.SORTS_FINISHED, key = "fin_sort", default = "recent" },
                empty = filter == "all" and _("You haven't finished any books yet")
                    or (filter == "month" and _("No books finished this month") or _("No books finished this year")),
            }
        end,
    }

    P.history = {
        load = function(self, L)
            local ReadHistory = require("readhistory")
            local BIM = getBIM()
            local meta = loadMetadataUnder(BIM, nil)
            local missing, books = {}, {}
            for _i, item in ipairs(ReadHistory.hist or {}) do
                if not item.dim and item.file then
                    local m = metaIn(meta, BIM, item.file)
                    if not m then table.insert(missing, item.file) end
                    local b = makeBook(item.file, m, item.time)
                    b.hist_item = item
                    table.insert(books, b)
                end
            end
            L.books = books
            return missing
        end,
        level = function(self, L)
            local filter = config.hist_filter or "all"
            local entries = filterBooks(L.books, filter)
            sortEntries(entries, config.hist_sort or "recent", config.hist_sort_rev == true)
            return {
                entries = entries,
                counts = filter == "all" and booksAndDone(L.books) or T(N_("%1 book", "%1 books", #entries), #entries),
                filters = { list = LISTS.FILTERS_HISTORY, key = "hist_filter" },
                sorts = { list = LISTS.SORTS_HISTORY, key = "hist_sort", default = "recent" },
                empty = filter == "all" and _("History is empty") or _("No books with this filter"),
            }
        end,
        remove = function(self, L, book)
            return {
                text = _("Remove from history"),
                callback = function()
                    -- Con el índice exacto: sin él, KOReader lo busca por hora y,
                    -- si no lo encuentra, table.remove(hist, nil) quita el ÚLTIMO
                    local item = book.hist_item
                    local RH = require("readhistory")
                    for idx, h in ipairs(RH.hist or {}) do
                        if h == item then RH:removeItem(item, idx) break end
                    end
                    self:reloadGridView("history")
                end,
            }
        end,
    }

    return P
end
