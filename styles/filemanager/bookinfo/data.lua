--[[
    aire.koplugin/styles/filemanager/bookinfo/data.lua
    Información del libro: datos (metadatos, estado, tiempo de lectura) y filas en
    secciones. Lo de la cabecera va en _bi_header (header.lua la dibuja).
    Lo carga styles/filemanager/bookinfo/init.lua.
--]]

-- stylua: ignore start
local MERGE_SERIES        = true   -- "Serie #2.5" en una sola fila
local HIDE_EMPTY_ROWS     = true   -- ocultar filas "N/D" y la reseña vacía
local HIDE_RATING         = true   -- sin fila de valoración (va en una tarjeta de la cabecera)
local ITEMS_PER_PAGE      = 24     -- filas por página en esta pantalla (más = filas más bajas)
local COMPACT_FILE_ROWS   = true   -- "EPUB · 2,4 MB · 18 feb 2026" en una sola fila
local HIDE_MISSING_NOTEBOOK = true -- ocultar "Archivo de notas" si no se ha creado
local CLEAN_VALUES        = true   -- tamaño sin bytes y fecha corta
local READING_ROWS        = true   -- estado/progreso, última lectura, subrayados, tiempo
local COVER_HEADER        = true   -- cabecera con portada, título, autor y serie
-- stylua: ignore end

local BookInfo = require("apps/filemanager/filemanagerbookinfo")
local BookList = require("ui/widget/booklist")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local KeyValuePage = require("ui/widget/keyvaluepage")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local N_ = _.ngettext
local C_ = _.pgettext
local T = require("ffi/util").template
local AireUI = package.loaded.aire_ui
local safeWrap = AireUI.safeWrap
local TAG = "Aire/BookInfo"

local SEPARATOR = " · "
local shortDate = package.loaded.aire_ui.shortDate

local LANGUAGES = {
    es = _("Spanish"), en = _("English"), ca = _("Catalan"), gl = _("Galician"), eu = _("Basque"),
    fr = _("French"), de = _("German"), it = _("Italian"), pt = _("Portuguese"), nl = _("Dutch"),
    ru = _("Russian"), ja = _("Japanese"), zh = _("Chinese"), ko = _("Korean"), la = _("Latin"),
}

-- "es", "es-ES", "spa"… -> "Español"; si no se conoce, se deja tal cual
local function languageName(code)
    code = tostring(code)
    local base = code:lower():match("^(%a%a%a?)")
    local three = { spa = "es", eng = "en", cat = "ca", fra = "fr", fre = "fr", ger = "de", deu = "de",
                    ita = "it", por = "pt", glg = "gl", eus = "eu", baq = "eu" }
    base = base and (three[base] or base)
    return (base and LANGUAGES[base]) or code
end


local function relativeDate(t)
    local now = os.time()
    local today = os.date("*t", now)
    today.hour, today.min, today.sec = 0, 0, 0
    local midnight = os.time(today)
    if t >= midnight then return C_("aire", "today") end
    if t >= midnight - 86400 then return C_("aire", "yesterday") end
    local days = math.floor((midnight - t) / 86400) + 1
    if days < 7 then return T(N_("%1 day ago", "%1 days ago", days), days) end
    if days < 30 then
        local n = math.floor(days / 7)
        return T(N_("%1 week ago", "%1 weeks ago", n), n)
    end
    if days < 365 then
        local n = math.floor(days / 30)
        return T(N_("%1 month ago", "%1 months ago", n), n)
    end
    return shortDate(t)
end

local function formatDuration(secs)
    secs = math.floor(secs or 0)
    if secs < 60 then return nil end
    return package.loaded.aire_ui.duration(secs)
end

-- Datos de lectura de un libro (sidecar, historial y estadísticas) ----------
local function getDocSettings(book_info_module, file)
    local ui = book_info_module.ui
    if ui and ui.document and ui.document.file == file and ui.doc_settings then
        return ui.doc_settings, true
    end
    if BookList.hasBookBeenOpened(file) then
        return BookList.getDocSettings(file), false
    end
end

local STATUS_TEXT = {
    reading = C_("aire", "Reading"),
    abandoned = C_("aire", "On hold"),
    complete = C_("aire", "Finished"),
    new = _("Not started"),
}

local function lastReadText(file, is_current)
    if is_current then return _("now") end
    local ok, ReadHistory = pcall(require, "readhistory")
    if not ok or not ReadHistory.hist then return nil end
    for _, v in ipairs(ReadHistory.hist) do
        if v.file == file and v.time then
            return relativeDate(v.time)
        end
    end
end

-- Tiempo total de lectura según el plugin Estadísticas (solo lectura de la BD)
local function readingTimeText(file, ds)
    local db = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
    if lfs.attributes(db, "mode") ~= "file" then return nil end
    local md5 = ds and ds:readSetting("partial_md5_checksum")
    if not md5 then
        local ok, res = pcall(util.partialMD5, file)
        md5 = ok and res or nil
    end
    if not md5 then return nil end
    local SQ3 = require("lua-ljsqlite3/init")
    local ok_open, conn = pcall(SQ3.open, db, "ro")
    if not ok_open or not conn then
        logger.warn("Aire/BookInfo: no se pudo abrir statistics.sqlite3:", conn)
        return nil
    end
    local ok, secs = pcall(function()
        local stmt = conn:prepare("SELECT id FROM book WHERE md5 = ? ORDER BY last_open DESC LIMIT 1;")
        local row = stmt:reset():bind(md5):step()
        if stmt.close then stmt:close() end
        local id_book = row and tonumber(row[1])
        if not id_book then return nil end
        local _pages, total = conn:rowexec(string.format(
            "SELECT count(DISTINCT page), sum(duration) FROM page_stat WHERE id_book = %d;", id_book))
        return tonumber(total)
    end)
    pcall(conn.close, conn)
    if not ok then
        logger.warn("Aire/BookInfo: no se pudo leer el tiempo de lectura:", secs)
        return nil
    end
    return formatDuration(secs)
end

-- Identificar cada fila por su etiqueta original ---------------------------
local CUSTOM_MARK = "\u{F040} " -- lápiz que KOReader antepone a los metadatos editados

local function buildKeyIds()
    local ids = {
        [_("Filename:")] = "filename",
        [_("Format:")] = "format",
        [_("Size:")] = "size",
        [_("File date:")] = "file_date",
        [_("Folder:")] = "folder",
        [_("Metadata:")] = "metadata",
        [_("Current page:")] = "current_page",
        [_("Rating:")] = "rating",
        [_("Review:")] = "review",
        [_("Notebook file:")] = "notebook",
    }
    for prop_key, text in pairs(BookInfo.prop_text) do
        ids[text] = prop_key
    end
    return ids
end

local SECTION_OF = {
    title = "book", authors = "book", series = "book", series_index = "book",
    language = "book", keywords = "book", description = "book", cover = "book",
    pages = "reading", current_page = "reading", rating = "reading", review = "reading",
    filename = "file", format = "file", size = "file", file_date = "file",
    folder = "file", metadata = "file", notebook = "file",
}

local SECTIONS = {
    { id = "book", title = _("BOOK") },
    { id = "reading", title = _("READING") },
    { id = "file", title = _("FILE") },
}

local function stripMark(key)
    if type(key) ~= "string" then return key, false end
    if key:sub(1, #CUSTOM_MARK) == CUSTOM_MARK then
        return key:sub(#CUSTOM_MARK + 1), true
    end
    return key, false
end

local function showSeriesEditChoice(series_hold, index_hold)
    local dialog
    dialog = ButtonDialog:new{
        title = _("Edit series"),
        title_align = "center",
        buttons = {
            {{ text = _("Series name"), callback = function() UIManager:close(dialog); series_hold() end }},
            {{ text = _("Number in series"), callback = function() UIManager:close(dialog); index_hold() end }},
        },
    }
    UIManager:show(dialog)
end

local function rebuildKvPairs(book_info_module, kv_pairs, file, header_out)
    local key_ids = buildKeyIds()
    local n_a = _("N/A")
    local by_section = { book = {}, reading = {}, file = {} }
    local entries = {}

    for _, entry in ipairs(kv_pairs) do
        if type(entry) == "table" then
            local plain = stripMark(entry[1])
            local id = key_ids[plain]
            entry.separator = nil -- las líneas las ponen las secciones
            entries[id or entry] = entry
            local section = id and SECTION_OF[id] or "book"
            table.insert(by_section[section], { id = id, entry = entry })
        end
    end

    -- Serie + índice en una sola fila
    local series, index = entries.series, entries.series_index
    if MERGE_SERIES and series and series[2] ~= n_a then
        if index and index[2] ~= n_a and index[2] ~= "" then
            series[2] = tostring(series[2]) .. " #" .. tostring(index[2])
            local s_hold, i_hold = series.hold_callback, index.hold_callback
            if s_hold and i_hold then
                series.hold_callback = function() showSeriesEditChoice(s_hold, i_hold) end
            end
        end
        if index then index._hidden = true end
    end

    if CLEAN_VALUES then
        local size = entries.size
        if size and type(size[2]) == "string" then
            size[2] = size[2]:gsub("%s*%(.-%)%s*$", "")
        end
        local fdate = entries.file_date
        if fdate and type(fdate[2]) == "string" then
            local y, mo, d = fdate[2]:match("^(%d+)-(%d+)-(%d+)")
            if y then
                fdate[2] = shortDate(os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
            end
        end
    end

    -- Cabecera: título, autor, serie, sinopsis y portada salen de la lista
    if COVER_HEADER and header_out and entries.title then
        local function val(e)
            if e and not e._hidden and e[2] ~= n_a and e[2] ~= "" then return e[2] end
        end
        local h = header_out
        h.file = file
        h.title = tostring(val(entries.title) or val(entries.filename) or "")
        h.title_hold = entries.title.hold_callback
        local authors = val(entries.authors)
        h.authors = authors and (tostring(authors):gsub("\n+", ", ")) or nil
        h.authors_hold = entries.authors and entries.authors.hold_callback
        h.series = series and val(series)
        h.series_hold = series and series.hold_callback
        local desc = val(entries.description)
        if desc then
            -- Limpiar HTML, entidades y espacios raros (NBSP, ZWSP, tabulaciones, saltos, dobles espacios)
            desc = AireUI.plainHtml(desc):gsub("%.%.%.+$", "…")
        end
        h.description = desc
        h.desc_tap = entries.description and entries.description.callback
        h.desc_hold = entries.description and entries.description.hold_callback
        h.cover_tap = entries.cover and entries.cover.callback
        h.cover_hold = entries.cover and entries.cover.hold_callback
        local lang = val(entries.language)
        h.language = lang and languageName(lang) or nil
        h.language_hold = entries.language and entries.language.hold_callback
        local keywords = val(entries.keywords)
        h.keywords = keywords and (tostring(keywords):gsub("\n+", ", ")) or nil
        h.keywords_hold = entries.keywords and entries.keywords.hold_callback
        -- Si la cabecera fallara, estas filas se vuelven a poner arriba
        h.fallback = {}
        for _, e in ipairs({ entries.title, entries.authors, series, entries.language,
                             entries.keywords, entries.description, entries.cover }) do
            if e and not e._hidden then
                table.insert(h.fallback, e)
                e._hidden = true
            end
        end
        h.ok = true
    end

    -- Valoración y reseña: van en dos tarjetas de la cabecera (como en Estado
    -- del libro), no como filas. Mantener pulsado / tocar abre el editor de
    -- KOReader (estrellas + reseña); desde el lector KOReader no lo ofrece.
    if header_out then
        local summary_cb = (entries.rating and entries.rating.hold_callback)
            or (entries.review and entries.review.hold_callback)
        -- Desde el lector: abrir Estado del libro (ahí se editan) cerrando esta página
        if not summary_cb and book_info_module and book_info_module.ui and book_info_module.ui.document
                and book_info_module.ui.status and book_info_module.ui.status.onShowBookStatus then
            local ui = book_info_module.ui
            summary_cb = function()
                local kvp = book_info_module.kvp_widget
                if kvp and kvp.onClose then kvp:onClose() end
                ui.status:onShowBookStatus()
            end
        end
        header_out.summary_edit = summary_cb
        local ok_s, ds = pcall(getDocSettings, book_info_module, file)
        local summary = ok_s and ds and ds:readSetting("summary") or {}
        header_out.rating = tonumber(summary.rating) or 0
        header_out.review = type(summary.note) == "string" and summary.note ~= "" and summary.note or nil
        header_out.show_summary = true
    end
    if (HIDE_RATING or header_out) and entries.rating then
        entries.rating._hidden = true
    end
    if header_out and entries.review then
        entries.review._hidden = true
    end

    -- Formato, tamaño y fecha en una sola fila
    if COMPACT_FILE_ROWS and entries.format then
        local parts = { tostring(entries.format[2]) }
        for _, id in ipairs({ "size", "file_date" }) do
            local e = entries[id]
            if e and e[2] ~= n_a and e[2] ~= nil and e[2] ~= "" then
                table.insert(parts, tostring(e[2])) -- (decimales según el idioma: styles/ui/base.lua)
                e._hidden = true
            end
        end
        entries.format[2] = table.concat(parts, SEPARATOR)
        -- Etiqueta corta: con "Nombre de archivo:" la columna de valores se iba
        -- muy a la derecha y el nombre quedaba pegado al borde.
        if entries.filename then entries.filename[1] = _("Name:") end
        entries.format[1] = _("Format:")
    end

    -- "Archivo de notas" solo si existe de verdad
    if HIDE_MISSING_NOTEBOOK and entries.notebook and file then
        local ok, path = pcall(function()
            local ds = getDocSettings(book_info_module, file)
            return book_info_module:getNotebookFile(ds or file)
        end)
        if ok and type(path) == "string" and lfs.attributes(path, "mode") ~= "file" then
            entries.notebook._hidden = true
        end
    end

    if HIDE_EMPTY_ROWS then
        for _, list in pairs(by_section) do
            for _, row in ipairs(list) do
                local e = row.entry
                if e[2] == n_a or e[2] == nil or e[2] == "" then
                    e._hidden = true
                end
            end
        end
    end

    -- Tarjeta ARCHIVO en cabecera (Opción A)
    if COVER_HEADER and header_out then
        local l1, l2 = {}, {}
        if entries.format and not entries.format._hidden and entries.format[2] then
            table.insert(l1, tostring(entries.format[2]))
            entries.format._hidden = true
        end
        local real_dir = type(file) == "string" and file:match("^(.*)/[^/]+$") or nil
        if real_dir and real_dir ~= "" then
            table.insert(l2, real_dir)
            if entries.folder then entries.folder._hidden = true end
        elseif entries.folder and not entries.folder._hidden and entries.folder[2] then
            table.insert(l2, tostring(entries.folder[2]))
            entries.folder._hidden = true
        end
        local fname = entries.filename and entries.filename[2]
            or (type(file) == "string" and file:match("([^/]+)$"))
        if fname then
            header_out.subtitle = tostring(fname)
            if entries.filename then entries.filename._hidden = true end
        end
        if #l1 > 0 then header_out.file_line1 = table.concat(l1, SEPARATOR) end
        if #l2 > 0 then header_out.file_line2 = table.concat(l2, SEPARATOR) end
        header_out.file_tap = (entries.folder and entries.folder.callback)
            or (entries.filename and entries.filename.callback)
        header_out.file_hold = (entries.filename and entries.filename.hold_callback)
            or (entries.folder and entries.folder.hold_callback)
    end

    -- Métricas para las 4 tarjetas de la cabecera (Opción A)
    if READING_ROWS and file then
        local ok, err = pcall(function()
            local ds, is_current = getDocSettings(book_info_module, file)
            local summary = ds and ds:readSetting("summary") or {}
            local pf = ds and ds:readSetting("percent_finished")
            local status = summary.status or (pf and "reading") or "new"
            local pct = (status == "complete") and 100 or (pf and math.floor(pf * 100 + 0.5) or 0)
            local pages_num = ds and tonumber(ds:readSetting("doc_pages"))
            if not pages_num and entries.pages and tonumber(entries.pages[2]) then
                pages_num = tonumber(entries.pages[2])
            end
            local cur_page = (pf and pages_num and pages_num > 0) and math.max(1, math.floor(pages_num * pf + 0.5)) or nil
            if header_out then
                header_out.m_pct = pct
                header_out.m_prog_val = (status == "complete") and "100 %" or (pf and (pct .. " %") or C_("aire", "New"))
                if status == "complete" then
                    header_out.m_prog_sub = pages_num and T(_("%1 pp."), pages_num) or C_("aire", "Finished")
                elseif cur_page and pages_num then
                    header_out.m_prog_sub = cur_page .. " / " .. pages_num
                elseif pages_num then
                    header_out.m_prog_sub = T(_("%1 pp."), pages_num)
                else
                    header_out.m_prog_sub = STATUS_TEXT[status] or STATUS_TEXT.new
                end
                header_out.prog_tap = (entries.pages and entries.pages.callback)
                    or (entries.current_page and entries.current_page.callback)
                    or nil
                if entries.current_page then entries.current_page._hidden = true end
                header_out.m_time_val = readingTimeText(file, ds) or "—"
                -- Subrayados y, debajo, cuántos llevan nota; sin ellos, marcadores
                local anns = ds and ds:readSetting("annotations")
                local hl, nt, bm = 0, 0, 0
                if type(anns) == "table" then
                    for _, a in ipairs(anns) do
                        if a.drawer then
                            hl = hl + 1
                            if a.note and a.note ~= "" then nt = nt + 1 end
                        else
                            bm = bm + 1
                        end
                    end
                end
                if hl > 0 or nt > 0 then
                    header_out.m_notes_val = tostring(hl)
                    if nt > 0 then
                        header_out.m_notes_extra = T(N_("%1 with note", "%1 with notes", nt), nt)
                    end
                elseif bm > 0 then
                    header_out.m_notes_val = tostring(bm)
                    header_out.m_notes_sub = _("Bookmarks")
                else
                    header_out.m_notes_val = "0"
                end
                header_out.m_last_val = lastReadText(file, is_current) or "—"
            end
            if entries.pages and not entries.pages._hidden then
                entries.pages._hidden = true
            end
        end)
        if not ok then logger.warn("Aire/BookInfo: métricas de lectura:", err) end
    end

    -- Montar de nuevo: cabecera + filas visibles + línea al final de cada sección.
    -- Desde el lector no va la sección "Lectura" (página, valoración, reseña):
    -- el progreso ya está en las tarjetas de arriba y lo demás en Estado del libro.
    local in_reader = book_info_module and book_info_module.ui and book_info_module.ui.document ~= nil
    local result = {}
    for _, sec in ipairs(SECTIONS) do
        local visible = {}
        if not (in_reader and sec.id == "reading") then
            for _, row in ipairs(by_section[sec.id]) do
                if not row.entry._hidden then table.insert(visible, row.entry) end
            end
        end
        if #visible > 0 then
            table.insert(result, { sec.title, "", key_bold = true })
            for _, e in ipairs(visible) do table.insert(result, e) end
            result[#result].separator = true
        end
    end
    if #result > 0 then result[#result].separator = nil end
    if header_out then header_out.has_extra_rows = (#result > 0) end
    return result
end

safeWrap(BookInfo, "show", function(orig_BookInfo_show, self, doc_settings_or_file, book_props)
    local file = doc_settings_or_file
    if type(file) == "table" then
        file = file.readSetting and file:readSetting("doc_path")
    end
    local book_info_module = self

    -- KeyValuePage se crea dentro de show(): interceptar solo esa creación
    local done = false
    AireUI.withTemporaryNew(KeyValuePage, function(base_new, cls, o)
        if not done and cls == KeyValuePage and type(o) == "table" and type(o.kv_pairs) == "table" then
            done = true
            local header = {}
            local ok, res = pcall(rebuildKvPairs, book_info_module, o.kv_pairs,
                type(file) == "string" and file or nil, header)
            if ok and type(res) == "table" and (#res > 0 or header.ok) then
                o.kv_pairs = res
                if header.ok then o._bi_header = header end
            elseif not ok then
                logger.warn("Aire/BookInfo: no se pudo reorganizar:", res)
            end
            -- Filas más bajas solo en esta pantalla (para que quepa en una página)
            local orig_items = KeyValuePage.getCurrentItemsPerPage
            if ITEMS_PER_PAGE and type(orig_items) == "function" then
                KeyValuePage.getCurrentItemsPerPage = function(...)
                    local landscape, portrait = orig_items(...)
                    return math.max(landscape or 0, ITEMS_PER_PAGE), math.max(portrait or 0, ITEMS_PER_PAGE)
                end
            end
            -- Subtítulo de la cabecera de Aire (ui/screen.lua)
            local ok_new, res_new = pcall(package.loaded.aire_screen.withTitleBar, {
                subtitle = o._bi_header and o._bi_header.subtitle or nil,
            }, base_new, cls, o)
            KeyValuePage.getCurrentItemsPerPage = orig_items
            if not ok_new then error(res_new) end
            return res_new
        end
        return base_new(cls, o)
    end, orig_BookInfo_show, self, doc_settings_or_file, book_props)
end, TAG)
