--[[
    aire.koplugin/dev/devtools.lua
    Herramientas SOLO PARA PRUEBAS de las vistas Librería / Colecciones /
    Historial. Si este archivo no está, el plugin funciona igual y las opciones
    de "Pruebas" no aparecen en el menú.

    Datos inventados (Avanzado -> Pruebas): libros, sagas, colecciones, leídos,
    widgets y estadísticas, sin tocar los de verdad. Y las galerías: todas las
    pantallas de Aire, una detrás de otra.
--]]

local Blitbuffer = require("ffi/blitbuffer")

local M = {}

---------------------------------------------------------------------------
-- Datos de prueba
---------------------------------------------------------------------------
local DEMO_STATUS = { "new", "reading", "complete", "new", "abandoned", "complete", "new", "complete" }
local DEMO_AUTHORS = { "Ana García", "Luis Pérez", "Marta Ruiz", "Jorge Sanz", "Elena Vidal" }

-- h = { RANK = tabla de rangos, groupRank = función } (los da grid.lua)
function M.addDemoData(kind, L, h)
    local n = 0
    local function nextBook(title, extra)
        n = n + 1
        local status = DEMO_STATUS[(n - 1) % #DEMO_STATUS + 1]
        local full_title = (title or "Libro de prueba") .. " " .. n
        local b = {
            path = "demo://" .. n,
            fake = true,
            title = full_title,
            sort_title = full_title,
            author = DEMO_AUTHORS[(n - 1) % #DEMO_AUTHORS + 1],
            status = status,
            rank = h.RANK[status] or 2,
            mtime = 100000 - n,
        }
        for k, v in pairs(extra or {}) do b[k] = v end
        return b
    end
    local function group(name, books, extra)
        local g = { is_group = true, fake = true, key = "demo:" .. name, title = name, sort_title = name,
                    author = books[1] and books[1].author, books = books, mtime = 0,
                    rank = h.groupRank(books) }
        for k, v in pairs(extra or {}) do g[k] = v end
        return g
    end

    if kind == "library" then
        for _i = 1, 48 do table.insert(L.books, nextBook()) end
        local sizes = { 3, 5, 2, 7, 4, 6 }
        for k, size in ipairs(sizes) do
            local name = "Saga de prueba " .. k
            local list = {}
            for idx = 1, size do
                local b = nextBook(name .. " ·", { series = name, series_index = idx, in_group = true })
                table.insert(list, b)
                table.insert(L.books, b)
            end
            table.insert(L.groups, group(name, list))
        end
    elseif kind == "collections" then
        local sizes = { 0, 1, 2, 4, 6, 9, 12, 3, 5, 0, 8, 2, 7, 1, 10, 4, 3, 6, 2, 5, 11, 1, 4, 0, 3, 9, 2, 6 }
        for k, size in ipairs(sizes) do
            local list = {}
            for idx = 1, size do
                table.insert(list, nextBook("Libro de colección", { order = idx }))
            end
            table.insert(L.groups, group("Colección de prueba " .. k, list, { order = 1000 + k }))
        end
    elseif kind == "history" then
        for _i = 1, 40 do table.insert(L.books, nextBook("Leído de prueba")) end
    elseif kind == "finished" then
        local now = os.date("*t")
        for i = 1, 12 do
            table.insert(L.books, nextBook("Libro terminado", {
                status = "complete",
                rank = h.RANK.complete or 3,
                finished_year = tostring(now.year),
                finished_month = ((now.month - 1 - (i % 4)) % 12) + 1,
                mtime = os.time() - i * 86400 * 5,
            }))
        end
    end
end

---------------------------------------------------------------------------
-- Estadísticas de prueba (opción "Estadísticas de prueba"): el panel, el
-- calendario y el detalle de cada día usan estos datos en vez de
-- statistics.sqlite3. Son siempre los mismos para el mismo día (no aleatorios).
---------------------------------------------------------------------------
local FAKE_TITLES = {
    "El camino de los reyes", "Palabras radiantes", "Juramentada", "El ritmo de la guerra",
    "Danzante del Filo", "Proyecto Hail Mary", "Dune", "El nombre del viento",
    "La voz de las espadas", "Fundación",
}

-- Número "aleatorio" fijo para una fecha y una semilla (0..1)
local function noise(y, m, d, seed)
    local x = (y * 372 + m * 31 + d) * 9301 + (seed or 0) * 49297
    x = (x * 233280 + 12345) % 2147483647
    return (x % 10000) / 10000
end

local function fakeDaySecs(y, m, d)
    if noise(y, m, d, 1) < 0.18 then return 0 end -- algunos días sin leer
    return math.floor(600 + noise(y, m, d, 2) * 6600) -- de 10 min a ~2 h
end

local function secsToPages(secs) return math.floor(secs / 60 * 0.8 + 0.5) end

local function isToday(y, m, d)
    local now = os.date("*t")
    return now.year == y and now.month == m and now.day == d
end

-- Libros de un día: hoy 6 (para ver el "+N más"), otros días de 1 a 3
function M.fakeDay(y, m, d)
    local total = isToday(y, m, d) and 5400 or fakeDaySecs(y, m, d)
    if total == 0 then return {} end
    local count = isToday(y, m, d) and 6 or (1 + math.floor(noise(y, m, d, 3) * 3))
    local list, left = {}, total
    for i = 1, count do
        local share = (i == count) and left or math.floor(left * (0.35 + noise(y, m, d, 10 + i) * 0.3))
        left = left - share
        local titles = M._fake_titles or FAKE_TITLES
        local title = titles[(d + i * 3 - 1) % #titles + 1]
        table.insert(list, { title = title, secs = share, pages = secsToPages(share) })
    end
    table.sort(list, function(a, b) return a.secs > b.secs end)
    return list
end

-- Un mes: days[d] = { secs, pages } (sin días futuros)
function M.fakeMonth(y, m)
    local res = { days = {}, secs = 0, pages = 0, read_days = 0, max = 0 }
    local now = os.date("*t")
    local t1 = os.time{ year = y, month = m + 1, day = 1, hour = 0 }
    local ndays = tonumber(os.date("%d", t1 - 12 * 3600))
    for d = 1, ndays do
        local future = (y > now.year) or (y == now.year and (m > now.month or (m == now.month and d > now.day)))
        if not future then
            local secs = isToday(y, m, d) and 5400 or fakeDaySecs(y, m, d)
            if secs > 0 then
                local pages = secsToPages(secs)
                res.days[d] = { secs = secs, pages = pages }
                res.secs = res.secs + secs
                res.pages = res.pages + pages
                res.read_days = res.read_days + 1
                if secs > res.max then res.max = secs end
            end
        end
    end
    return res
end

-- Géneros y hábitos de prueba (localizados vía core/genres.lua)
local function fakeTopGenres(scale)
    local Genres = package.loaded.aire_genres
    local raw = {
        { key = "fantasy", fallback = "Fantasy", pct = 42, books = math.max(1, math.floor(6 * scale + 0.5)) },
        { key = "scifi", fallback = "Science fiction", pct = 28, books = math.max(1, math.floor(4 * scale + 0.5)) },
        { key = "mystery", fallback = "Mystery & Thriller", pct = 15, books = math.max(1, math.floor(2 * scale + 0.5)) },
        { key = "history", fallback = "History", pct = 9, books = math.max(1, math.floor(1 * scale + 0.5)) },
        { key = "manga", fallback = "Manga", pct = 6, books = math.max(1, math.floor(2 * scale + 0.5)) },
    }
    local base_secs = math.floor(180 * 3600 * scale)
    local out = {}
    for _i, g in ipairs(raw) do
        local label = (Genres and Genres.canonicalLabel and Genres.canonicalLabel(g.key)) or g.fallback
        local secs = math.floor(base_secs * g.pct / 100)
        table.insert(out, {
            key = g.key, label = label, secs = secs, pages = secsToPages(secs),
            books = g.books, pct = g.pct,
        })
    end
    return out
end

local function fakeTimeSlots(total_secs)
    local dist = {
        { id = "morning", pct = 14 },
        { id = "afternoon", pct = 26 },
        { id = "evening", pct = 48 },
        { id = "night", pct = 12 },
    }
    local out = {}
    for _i, s in ipairs(dist) do
        table.insert(out, { id = s.id, secs = math.floor(total_secs * s.pct / 100), pct = s.pct })
    end
    return out, "evening"
end

local function fakeWeekdays(total_secs)
    local dayLetter = package.loaded.aire_ui and package.loaded.aire_ui.dayLetter
    local pcts = { 12, 13, 11, 14, 15, 19, 16 }
    local out = {}
    for i = 1, 7 do
        local lua_wday = (i % 7) + 1
        table.insert(out, {
            wday = i,
            letter = dayLetter and dayLetter(lua_wday) or tostring(i),
            secs = math.floor(total_secs * pcts[i] / 100),
            pct = pcts[i],
        })
    end
    return out, 6
end

-- Panel: hoy, semana, racha, mes, géneros y hábitos
function M.fakeStats(st)
    local now = os.time()
    local today = os.date("*t", now)
    st.today_secs = 5400
    st.today_pages = secsToPages(5400) + 9
    st.week_total = 0
    for i, day in ipairs(st.week) do
        local t = now - (#st.week - i) * 86400
        local dt = os.date("*t", t)
        day.secs = isToday(dt.year, dt.month, dt.day) and 5400 or fakeDaySecs(dt.year, dt.month, dt.day)
        st.week_total = st.week_total + day.secs
    end
    st.prev_week_total = math.floor(st.week_total * 0.86)
    st.week_delta_pct = 16
    st.streak = 23
    st.best_streak = 41
    local month = M.fakeMonth(today.year, today.month)
    st.month_secs, st.month_pages = month.secs, month.pages
    st.month_read_days = month.read_days
    st.month_avg_secs = month.read_days > 0 and math.floor(month.secs / month.read_days) or 0
    st.month_speed = month.secs >= 60 and math.floor(month.pages / (month.secs / 3600) + 0.5) or 0
    st.prev_month_secs = math.floor(month.secs * 0.89)
    st.month_delta_pct = 12
    st.year_secs, st.year_pages = month.secs * 9, month.pages * 9
    st.all_secs, st.all_pages = st.year_secs * 3, st.year_pages * 3
    st.year_speed = st.year_secs >= 60 and math.floor(st.year_pages / (st.year_secs / 3600) + 0.5) or 0
    st.finished_year = 12
    st.top_genres = fakeTopGenres(1)
    st.time_slots, st.fav_slot = fakeTimeSlots(st.year_secs)
    st.weekdays, st.fav_weekday = fakeWeekdays(st.year_secs)
    st.ok = true
    -- Libro actual: tiempo inventado (el libro es el real, si hay)
    local file = G_reader_settings:readSetting("lastfile")
    if file then
        st.current = { file = file, read_secs = 3 * 3600 + 20 * 60, read_pages = 160 }
    end
    return st
end

function M.fakeRecap(mode, year, month)
    local dt = require("datetime")
    local months = {}
    for i, m_name in ipairs({ "January", "February", "March", "April", "May", "June", "July",
                                "August", "September", "October", "November", "December" }) do
        months[i] = dt.longMonthTranslation[m_name] or m_name
    end
    local now = os.date("*t")
    local scale = mode == "all" and 2.6 or (mode == "year" and 1 or 0.18)
    local top_books_by_mode = {
        month = {
            { title = "El camino de los reyes", authors = "Brandon Sanderson", secs = 11 * 3600 + 20 * 60, pages = 440 },
            { title = "Proyecto Hail Mary", authors = "Andy Weir", secs = 6 * 3600 + 15 * 60, pages = 260 },
            { title = "El nombre del viento", authors = "Patrick Rothfuss", secs = 3 * 3600 + 40 * 60, pages = 155 },
        },
        year = {
            { title = "El camino de los reyes", authors = "Brandon Sanderson", secs = 48 * 3600, pages = 1420 },
            { title = "Proyecto Hail Mary", authors = "Andy Weir", secs = 29 * 3600 + 15 * 60, pages = 980 },
            { title = "Dune", authors = "Frank Herbert", secs = 21 * 3600 + 30 * 60, pages = 760 },
        },
        all = {
            { title = "El camino de los reyes", authors = "Brandon Sanderson", secs = 62 * 3600, pages = 1850 },
            { title = "Palabras radiantes", authors = "Brandon Sanderson", secs = 54 * 3600 + 10 * 60, pages = 1610 },
            { title = "Dune", authors = "Frank Herbert", secs = 38 * 3600 + 45 * 60, pages = 1220 },
        },
    }
    local res = {
        mode = mode, year = year, month = month,
        total_secs = 0, total_pages = 0, read_days = 0, total_days = 0,
        avg_secs = 0, speed = 0, best_streak = mode == "all" and 53 or (mode == "year" and 41 or 14),
        prev_secs = 0, delta_pct = mode == "all" and nil or (mode == "year" and 18 or 12),
        bars = {}, best_day = nil, best_month = nil, best_year = nil,
        top_books = top_books_by_mode[mode] or top_books_by_mode.month,
        top_author = {
            name = "Brandon Sanderson",
            secs = mode == "all" and 148 * 3600 or (mode == "year" and 76 * 3600 or 11 * 3600 + 20 * 60),
            books = mode == "all" and 9 or (mode == "year" and 4 or 1),
        },
        top_genres = fakeTopGenres(scale),
        time_slots = {}, fav_slot = nil,
        weekdays = {}, fav_weekday = nil,
        finished_books = {},
    }
    -- (capturas del README: libros y autor de los libros libres de derechos)
    if M._fake_books and #M._fake_books >= 3 then
        for i = 1, 3 do
            res.top_books[i].title = M._fake_books[i].title
            res.top_books[i].authors = M._fake_books[i].author
        end
        res.top_author.name = M._fake_books[1].author
    end
    local fin_count = mode == "year" and 12 or 3
    for i = 1, fin_count do
        local titles = M._fake_titles or FAKE_TITLES
        table.insert(res.finished_books, { title = titles[(i - 1) % #titles + 1] })
    end
    if mode == "all" then
        res.delta_pct = nil
        local y_list = { now.year - 3, now.year - 2, now.year - 1, now.year }
        local shares = { 0.45, 0.72, 0.88, 1.0 }
        local base_y_secs = 128 * 3600
        res.total_secs, res.total_pages, res.read_days, res.total_days = 0, 0, 0, 0
        for i, y in ipairs(y_list) do
            local ys = math.floor(base_y_secs * shares[i])
            res.total_secs = res.total_secs + ys
            res.total_pages = res.total_pages + secsToPages(ys)
            res.read_days = res.read_days + math.floor(240 * shares[i])
            table.insert(res.bars, { label = tostring(y), secs = ys, highlight = (i == #y_list) })
        end
        res.best_year = { year = now.year, secs = base_y_secs }
        res.best_day = { year = now.year, month = 8, day = 14, secs = 3 * 3600 + 25 * 60 }
        res.best_streak = 41
        res.top_genres = fakeTopGenres(2.6)
        res.finished_books = {}
        for i = 1, 36 do
            local titles = M._fake_titles or FAKE_TITLES
            table.insert(res.finished_books, { title = titles[(i - 1) % #titles + 1] })
        end
    elseif mode == "month" then
        local fm = M.fakeMonth(year, month)
        local t1 = os.time{ year = year, month = month + 1, day = 1, hour = 0 }
        local ndays = tonumber(os.date("%d", t1 - 12 * 3600))
        res.total_secs, res.total_pages, res.read_days, res.total_days = fm.secs, fm.pages, fm.read_days, ndays
        local best_d, best_s = nil, 0
        local cur_start, cur_end, cur_secs = 1, 1, 0
        local bw_start, bw_end, bw_secs = nil, nil, 0
        for d = 1, ndays do
            local s = fm.days[d] and fm.days[d].secs or 0
            if s > best_s then best_d, best_s = d, s end
            local wday = tonumber(os.date("%w", os.time{ year = year, month = month, day = d, hour = 12 }))
            if d > 1 and wday == 1 then
                if cur_secs > bw_secs then bw_start, bw_end, bw_secs = cur_start, cur_end, cur_secs end
                cur_start, cur_end, cur_secs = d, d, s
            else
                cur_end = d
                cur_secs = cur_secs + s
            end
        end
        if cur_secs > bw_secs then bw_start, bw_end, bw_secs = cur_start, cur_end, cur_secs end
        if bw_start and bw_secs > 0 then
            res.best_week = { start_day = bw_start, end_day = bw_end, secs = bw_secs }
        end
        if best_d then res.best_day = { month = month, day = best_d, secs = best_s } end
        for d = 1, ndays do
            local lbl = (d == 1 or d % 5 == 0 or d == ndays) and tostring(d) or ""
            table.insert(res.bars, { label = lbl, secs = fm.days[d] and fm.days[d].secs or 0, highlight = (d == best_d) })
        end
    else
        res.total_days = 365
        local max_m = (year == now.year) and now.month or 12
        local by_m = {}
        local best_m, best_ms = nil, 0
        for m = 1, max_m do
            local fm = M.fakeMonth(year, m)
            by_m[m] = fm.secs
            res.total_secs = res.total_secs + fm.secs
            res.total_pages = res.total_pages + fm.pages
            res.read_days = res.read_days + fm.read_days
            if fm.secs > best_ms then best_m, best_ms = m, fm.secs end
            for d, info in pairs(fm.days) do
                if not res.best_day or info.secs > res.best_day.secs then
                    res.best_day = { month = m, day = d, secs = info.secs }
                end
            end
        end
        if best_m then res.best_month = { month = best_m, secs = best_ms } end
        for m = 1, 12 do
            local initial = (months[m] or ""):match("[%z\1-\127\194-\244][\128-\191]*") or tostring(m)
            table.insert(res.bars, { label = initial:upper(), secs = by_m[m] or 0, highlight = (m == best_m) })
        end
    end
    res.avg_secs = res.read_days > 0 and math.floor(res.total_secs / res.read_days) or 0
    res.speed = res.total_secs >= 60 and math.floor(res.total_pages / (res.total_secs / 3600) + 0.5) or 0
    res.prev_secs = math.floor(res.total_secs / (1 + (res.delta_pct or 0) / 100))
    res.time_slots, res.fav_slot = fakeTimeSlots(res.total_secs)
    res.weekdays, res.fav_weekday = fakeWeekdays(res.total_secs)
    return res
end

---------------------------------------------------------------------------
-- Widgets de prueba: datos inventados para que todos muestren algo.
-- books = rutas de libros reales (para las portadas); puede estar vacía.
---------------------------------------------------------------------------
function M.fakeWidgetData(id, books)
    local function book(i)
        return books and books[(i - 1) % math.max(1, #books) + 1] or nil
    end
    local F = {
        today = { value = "1 h 25 min", label = "hoy", sub = "racha 23 días · 96 págs.", small_sub = "racha 23" },
        next_series = { label = "SIGUIENTE", file = book(1), title = "Libro siguiente de prueba",
                        sub = "#3 · Saga de prueba", small_sub = "Siguiente #3", value = "#3" },
        previous = { label = "ANTERIOR", file = book(2), title = "Libro anterior de prueba",
                     sub = "Autora de prueba", small_sub = "Anterior" },
        random = { label = "AL AZAR", file = book(3), title = "Libro al azar de prueba",
                   sub = "Autor de prueba", small_sub = "Al azar" },
        recent = { label = "AÑADIDO", file = book(4), title = "Libro nuevo de prueba",
                   sub = "Autora de prueba", small_sub = "Nuevo" },
        quote = { quote = "Esto es una cita de prueba bastante larga para ver cómo se reparten las líneas"
                  .. " dentro del widget grande y dónde se corta con puntos suspensivos cuando ya no cabe más.",
                  sub = "Libro de prueba", file = book(1) },
        favorites = { value = "12", label = "favoritos", sub = "libros",
                      covers = { { path = book(1) }, { path = book(2) }, { path = book(3) } } },
        finished = { value = "7", label = "libros terminados", sub = "este año", small_sub = "este año",
                     covers = { { path = book(1) }, { path = book(2) } } },
        started = { value = "3", label = "libros empezados", sub = "en curso", small_sub = "empezados",
                    covers = { { path = book(1) }, { path = book(2) } } },
        goal = { value = "22 min", label = "objetivo de hoy", sub = "de 30 min · racha 23", small_sub = "de 30 min" },
        time_left = { value = "3 h 20 min", label = "para terminar", sub = "a tu ritmo, unos 5 días", small_sub = "para terminar" },
        on_hold = { label = "EN PAUSA", file = book(4), title = "Libro en pausa de prueba",
                    sub = "hace 3 semanas", small_sub = "En pausa" },
        calendar = { value = "23 h 41 min", label = "diciembre", sub = "25 días leyendo", small_sub = "este mes" },
        warmth = { value = "12", label = "calidez", sub = "de 24" },
        word = { value = "efímero", label = "palabra del día", sub = "Libro de prueba", small_sub = "palabra" },
        cloud = { value = "Dropbox", label = "nube", sub = "/Libros", small_sub = "nube" },
        light = { value = "18", label = "luz", sub = "Encendida" },
        wifi = { value = "Conectada", label = "wi-fi" },
        night = { value = "Desactivado", label = "modo noche" },
        refresh = { value = "Refrescar", label = "pantalla" },
        screenshot = { value = "Captura", label = "pantalla" },
        battery = { value = "87%", label = "batería", sub = "Cargando" },
        storage = { value = "6,5 GB", label = "libres", sub = "de 7,2 GB" },
        readtimer = { value = "23 min", label = "temporizador", sub = "Toca para pararlo" },
        ssh = { value = "Activo", label = "SSH", sub = "puerto 2222" },
    }
    local d = F[id]
    if d and d.covers then
        local list = {}
        for _i, c in ipairs(d.covers) do if c.path then table.insert(list, c) end end
        d.covers = list
    end
    return d -- nil: el widget usa sus datos reales (Buscar, Diccionario…)
end

---------------------------------------------------------------------------
-- Galería de hojas: abre una a una todas las ventanas que ahora salen como
-- hoja inferior, con datos del último libro (o inventados si no hay).
-- Deslizar ← / → pasa a la siguiente / anterior; tocar fuera la cierra.
---------------------------------------------------------------------------
local function runSwipeGallery(pages, tag, on_finish)
    local UIManager = require("ui/uimanager")
    local logger = require("logger")
    local function top()
        local st = UIManager._window_stack
        for k = #st, 1, -1 do
            local w = st[k].widget
            if w and not w.toast then return w end
        end
    end
    local toast
    local show_page
    local swiping = false
    local function hook(w, i)
        local orig = w.handleEvent
        -- Al cerrarse sin deslizar (tocar fuera, cerrar…): fin de la galería
        local orig_cw = w.onCloseWidget
        w.onCloseWidget = function(...)
            if not swiping then
                if toast then UIManager:close(toast); toast = nil end
                if on_finish then pcall(on_finish) end
            end
            if orig_cw then return orig_cw(...) end
        end
        w.handleEvent = function(self, ev)
            local g = ev and ev.handler == "onGesture" and ev.args and ev.args[1]
            if type(g) == "table" and g.ges == "swipe" and (g.direction == "west" or g.direction == "east") then
                local step = g.direction == "west" and 1 or -1
                swiping = true
                UIManager:close(self)
                swiping = false
                UIManager:nextTick(function() show_page(i + step, step) end)
                return true
            end
            return orig(self, ev)
        end
    end
    show_page = function(i, step, tries)
        tries = tries or 0
        if tries >= #pages then
            if on_finish then pcall(on_finish) end
            return
        end
        i = (i - 1) % #pages + 1
        local before = top()
        logger.dbg("Aire/DevTools:", tag, "abriendo", i, pages[i][1])
        local ok, err = pcall(pages[i][2])
        if not ok then logger.warn("Aire/DevTools:", tag, "no se pudo abrir", pages[i][1], err) end
        local w = top()
        if not ok or not w or w == before then
            return show_page(i + step, step, tries + 1)
        end
        hook(w, i)
        logger.dbg("Aire/DevTools:", tag, "abierta", i, pages[i][1])
        if toast then UIManager:close(toast) end
        toast = require("ui/widget/notification"):new{
            text = ("%d/%d · %s · ← →"):format(i, #pages, pages[i][1]),
        }
        UIManager:show(toast)
    end
    show_page(1, 1)
end

-- Página a pantalla completa: muestra "content" y se cierra al tocar. Los
-- toques no llegan a lo de dentro (una vista de prueba no debe abrir libros ni
-- cambiar la vista del explorador). on_close: liberar portadas, etc.
local function galleryPage(content, on_close)
    local UIManager = require("ui/uimanager")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local Screen = require("device").screen
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local page = InputContainer:new{
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh },
        FrameContainer:new{
            width = sw, height = sh, bordersize = 0, padding = 0, margin = 0,
            background = Blitbuffer.COLOR_WHITE,
            content,
        },
    }
    page.handleEvent = function(self, ev)
        if ev and ev.handler == "onGesture" then
            local g = ev.args and ev.args[1]
            if type(g) == "table" and (g.ges == "tap" or g.ges == "hold") then UIManager:close(self) end
            return true
        end
        return InputContainer.handleEvent(self, ev)
    end
    page.onCloseWidget = function()
        if on_close then pcall(on_close) end
        UIManager:setDirty(nil, "full")
    end
    UIManager:show(page, "full")
    return page
end
M.galleryPage = galleryPage -- también lo usan los tests automáticos (dev/tests/widgets.lua)

---------------------------------------------------------------------------
-- Galería de widgets de Inicio: todos, en grande, pequeño e invertido
---------------------------------------------------------------------------
function M.showWidgetGallery(aire)
    local logger = require("logger")
    if not (aire and aire.widgetGalleryPages) then
        logger.warn("Aire/DevTools: la galería de widgets se abre desde el explorador")
        return
    end
    local PAGES = {}
    for _i, pg in ipairs(aire:widgetGalleryPages()) do
        table.insert(PAGES, { pg[1], function()
            local covers = {}
            local content = pg[2](covers)
            galleryPage(content, function()
                for _j, bb in ipairs(covers) do pcall(bb.free, bb) end
            end)
        end })
    end
    runSwipeGallery(PAGES, "widgets")
end

---------------------------------------------------------------------------
-- Galería de ventanas flotantes (las que no pasan a hoja inferior)
---------------------------------------------------------------------------
function M.showFloatingGallery(aire)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Screen = require("device").screen
    local _ = require("gettext")
    local ui = aire and aire.ui
    local sw, sh = Screen:getWidth(), Screen:getHeight()

    local function input(t)
        local InputDialog = require(t.multi and "ui/widget/multiinputdialog" or "ui/widget/inputdialog")
        local dlg
        t.buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dlg) end },
            { text = t.ok_text or _("OK"), is_enter_default = true, callback = function() UIManager:close(dlg) end },
        } }
        t.multi, t.ok_text = nil, nil
        -- Sin teclado: es otra ventana encima y el deslizar de la galería la
        -- cerraría a ella en vez del diálogo
        t.keyboard_visible = false
        dlg = InputDialog:new(t)
        UIManager:show(dlg)
    end

    local PAGES = {
        { _("Short message"), function()
            UIManager:show(require("ui/widget/infomessage"):new{ text = _("Saved") })
        end },
        { _("Long message"), function()
            UIManager:show(require("ui/widget/infomessage"):new{
                text = _("Could not connect to the network.\n\nCheck that Wi-Fi is on and the password is correct, and try again."),
            })
        end },
        { _("Search"), function()
            input{ title = _("Search library"), hint = _("Title, author or series"), ok_text = _("Search") }
        end },
        { _("Rename"), function()
            input{ title = _("Collection name"), input = _("Epic fantasy"), ok_text = _("Save") }
        end },
        { _("Multiple fields"), function()
            input{ multi = true, title = _("Edit metadata"), ok_text = _("Save"),
                fields = {
                    { description = _("Title"), text = _("Edgedancer") },
                    { description = _("Author"), text = "Brandon Sanderson" },
                    { description = _("Series"), text = _("The Stormlight Archive") },
                } }
        end },
        { _("Menu next to text"), function()
            local bd
            local function b(t) return { text = t, callback = function() UIManager:close(bd) end } end
            bd = require("ui/widget/buttondialog"):new{
                anchor = function()
                    return Geom:new{ x = math.floor(sw * 0.2), y = math.floor(sh * 0.42), w = math.floor(sw * 0.6), h = Screen:scaleBySize(26) }, true
                end,
                shrink_unneeded_width = true,
                buttons = {
                    { b(_("Copy")), b(_("Highlight")), b(_("Note")) },
                    { b(_("Dictionary")), b(_("Wikipedia")), b(_("Search")) },
                    { b(_("Translate")), b(_("Share")), b(_("More…")) },
                },
            }
            UIManager:show(bd)
        end },
        { _("Dictionary"), function()
            if not ui then return end
            UIManager:show(require("ui/widget/dictquicklookup"):new{
                ui = ui, word = _("ephemeral"), is_wiki = false, dict_index = 1,
                results = { {
                    dict = _("Test dictionary"), word = _("ephemeral"), is_html = false,
                    definition = _("adj. Lasting for a short time.\n\n\"An ephemeral joy\".\n\nSynonyms: brief, fleeting, passing, transitory."),
                } },
            })
        end },
        { _("QR code"), function()
            UIManager:show(require("ui/widget/qrmessage"):new{
                text = "https://github.com/koreader/koreader", width = math.floor(sw * 0.6), height = math.floor(sw * 0.6),
            })
        end },
        { _("Progress"), function()
            local pd = require("ui/widget/progressbardialog"):new{
                title = _("Downloading covers"), subtitle = _("12 of 30"), progress_max = 30,
            }
            pd:show()
            pd:reportProgress(12)
        end },
    }
    runSwipeGallery(PAGES, "flotantes")
end

function M.showSheetGallery(aire)
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    local Device = require("device")
    local _ = require("gettext")
    local fm = aire.ui
    local noop = function() end

    -- Datos reales: el último libro abierto
    local file = G_reader_settings:readSetting("lastfile")
    if file and require("libs/libkoreader-lfs").attributes(file, "mode") ~= "file" then file = nil end
    local title, synopsis = _("The Name of the Wind"), nil
    if file then
        local ok2, bim = pcall(require, "bookinfomanager")
        local info = ok2 and bim and bim:getBookInfo(file, false) or nil
        title = (info and info.title) or file:match("([^/]+)$") or title
        synopsis = info and info.description
        if synopsis then
            synopsis = require("util").htmlToPlainTextIfHtml(synopsis)
        end
    end
    synopsis = synopsis or _("Kvothe, now an innkeeper under another name, tells his story: his childhood in a troupe of performers, his years in the streets of Tarbean, and his arrival at the University, where he wants to learn the magic of names.")

    local function bd(t) return require("ui/widget/buttondialog"):new(t) end


    local PAGES = {
        { _("Options menu"), function()
            UIManager:show(bd{
                title = title,
                buttons = {
                    { { text = _("Continue reading"), callback = noop } },
                    { { text = _("Add to collection…"), callback = noop }, { text = _("Mark as read"), callback = noop } },
                    {},
                    { { text = _("Book information"), callback = noop }, { text = _("Reset"), enabled = false, callback = noop } },
                    { { text = _("Close"), callback = noop } },
                },
            })
        end },
        { _("Sort (2 columns)"), function()
            UIManager:show(bd{
                title = _("Sort by"),
                buttons = {
                    { { text = _("Smart  (current)"), callback = noop }, { text = _("Title"), callback = noop } },
                    { { text = _("Author"), callback = noop }, { text = _("Recently read"), callback = noop } },
                    { { text = _("Recently added"), callback = noop }, { text = _("Progress"), callback = noop } },
                },
            })
        end },
        { _("Book sheet"), function()
            local show = require("apps/filemanager/filemanager").aire_showBookSheetFor
            if not (file and show) then return end
            show{ owner = aire, ui = fm, file = file,
                  item = { path = file, is_file = true, text = file:match("([^/]+)$") }, on_status = noop }
        end },
        { _("Plugin sheet (options)"), function()
            local on = { a = true, b = false }
            aire:showOptionSheet(title, function()
                return {
                    { text = _("Inverted colors"), checked = on.a, callback = function(s) on.a = not on.a; s:rebuild() end },
                    { text = _("Show synopsis"), checked = on.b, callback = function(s) on.b = not on.b; s:rebuild() end },
                    { text = _("Disabled option"), checked = false, enabled = false },
                    { text = _("Open library"), icon = "aire.folder", callback = noop },
                }
            end, { { text = _("Remove"), callback = function(s) s:close() end },
                   { text = _("Done"), primary = true, callback = function(s) s:close() end } })
        end },
        { _("Add widget"), function() aire:showWidgetPicker("gallery") end },
        { _("On"), function()
            local fn = require("apps/filemanager/filemanager").aire_showPowerSheet
            if fn then fn() end
        end },
        { _("Confirmation"), function()
            UIManager:show(require("ui/widget/confirmbox"):new{
                text = _("Delete this book? This cannot be undone.") .. "\n\n" .. title,
                ok_text = _("Delete"), ok_callback = noop,
            })
        end },
        { _("Filter and sort"), function()
            if not aire.showGridFilterSortMenu then return end
            aire:showGridFilterSortMenu(
                { list = { { id = "all", label = _("All") }, { id = "reading", label = _("Reading") },
                           { id = "new", label = _("New") }, { id = "complete", label = _("Finished") } },
                  key = "gallery_filter", default = "reading" },
                { list = { { id = "smart", label = _("Smart") }, { id = "title", label = _("Title") },
                           { id = "author", label = _("Author") }, { id = "recent", label = _("Recent") } },
                  key = "gallery_sort", default = "smart", mixed_key = "gallery_mixed" })
        end },
        { _("Wi-Fi networks"), function()
            UIManager:show(require("ui/widget/networksetting"):new{
                network_list = {
                    { ssid = _("Home"), signal_quality = 92, signal_level = -40, flags = "[WPA2-PSK-CCMP][ESS]", connected = true },
                    { ssid = _("Library"), signal_quality = 61, signal_level = -62, flags = "[ESS]" },
                    { ssid = "Movil_5G", signal_quality = 45, signal_level = -70, flags = "[WPA2-PSK-CCMP][ESS]" },
                    { ssid = _("Neighbor"), signal_quality = 20, signal_level = -85, flags = "[WPA2-PSK-CCMP][ESS]" },
                },
            })
        end },
        { _("Font (status bar)"), function()
            UIManager:show(require("ui/widget/fontchooser"):new{
                title = _("Status bar font"), callback = noop,
            })
        end },
        { _("Reader bottom menu"), function()
            local RUI = require("apps/reader/readerui").instance
            if RUI and RUI.config and RUI.config.onShowConfigMenu then RUI.config:onShowConfigMenu() end
        end },
        { _("Light"), function()
            if Device:hasFrontlight() then UIManager:sendEvent(Event:new("ShowFlDialog")) end
        end },
        { _("Number"), function()
            UIManager:show(require("ui/widget/spinwidget"):new{
                title_text = _("Font size"), info_text = title,
                value = 22, value_min = 12, value_max = 40, default_value = 20,
                ok_text = _("Apply"), callback = noop,
            })
        end },
        { _("Two numbers (margins)"), function()
            UIManager:show(require("ui/widget/doublespinwidget"):new{
                title_text = _("Margins"),
                left_text = _("Left"), left_value = 15, left_min = 0, left_max = 60,
                right_text = _("Right"), right_value = 15, right_min = 0, right_max = 60,
                callback = noop,
            })
        end },
        { _("Date"), function()
            local t = os.date("*t")
            UIManager:show(require("ui/widget/datetimewidget"):new{
                title_text = _("Date finished"), year = t.year, month = t.month, day = t.day,
                ok_text = _("Save"), callback = noop,
            })
        end },
        { _("Time"), function()
            local t = os.date("*t")
            UIManager:show(require("ui/widget/datetimewidget"):new{
                title_text = _("Alarm"), hour = t.hour, min = t.min, ok_text = _("Set alarm"), callback = noop,
            })
        end },
        { _("Options list"), function()
            UIManager:show(require("ui/widget/radiobuttonwidget"):new{
                title_text = _("Orientation"),
                radio_buttons = {
                    { { text = _("Portrait"), checked = true } },
                    { { text = _("Horizontal") } },
                    { { text = _("Inverted portrait") } },
                    { { text = _("Inverted horizontal") } },
                },
                callback = noop,
            })
        end },
        { _("3-button confirmation"), function()
            UIManager:show(require("ui/widget/multiconfirmbox"):new{
                text = _("What do you want to do with this book?"),
                aire_bold_text = title, -- el libro, en negrita
                choice1_text = _("Delete"), choice1_callback = noop,
                choice2_text = _("Move"), choice2_callback = noop,
                cancel_callback = noop,
            })
        end },
        { _("Open with…"), function()
            UIManager:show(require("ui/widget/openwithdialog"):new{
                title = _("Open with…"),
                radio_buttons = {
                    { { text = _("KOReader engine (crengine)"), checked = true, provider = {} } },
                    { { text = _("PDF engine (MuPDF)"), provider = {} } },
                },
                buttons = { { { text = _("Cancel"), callback = noop },
                              { text = _("Open"), is_enter_default = true, callback = noop } } },
            })
        end },
        { _("Text viewer (synopsis)"), function()
            UIManager:show(require("ui/widget/textviewer"):new{ title = title, text = synopsis })
        end },
    }

    runSwipeGallery(PAGES, "galería")
end

---------------------------------------------------------------------------
-- Galería de pantallas completas: abre una a una todas las vistas a pantalla
-- completa rediseñadas. Deslizar ← / → pasa a la siguiente / anterior.
---------------------------------------------------------------------------
function M.showFullscreenGallery(aire)
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local fm = aire.ui
    local ReaderUI = require("apps/reader/readerui")
    local rui = ReaderUI and ReaderUI.instance

    local file = (rui and rui.document and rui.document.file) or G_reader_settings:readSetting("lastfile")
    if file and require("libs/libkoreader-lfs").attributes(file, "mode") ~= "file" then file = nil end
    local title, synopsis = _("Edgedancer"), nil
    if file then
        local ok2, bim = pcall(require, "bookinfomanager")
        local info = ok2 and bim and bim:getBookInfo(file, false) or nil
        title = (info and info.title) or file:match("([^/]+)$") or title
        synopsis = info and info.description
        if synopsis then synopsis = require("util").htmlToPlainTextIfHtml(synopsis) end
    end
    synopsis = synopsis or _("Test synopsis for the full-screen text viewer.")

    local stats_mod = (rui and rui.statistics) or (fm and fm.statistics)
    local vocab_mod = (rui and rui.vocabbuilder) or (fm and fm.vocabbuilder)

    local function curTop()
        local st = UIManager._window_stack
        for k = #st, 1, -1 do
            local w = st[k].widget
            if w and not w.toast then return w end
        end
    end
    local function restoreOnClose(w, fn)
        if not w then return end
        local orig_cw = w.onCloseWidget
        w.onCloseWidget = function(...)
            fn()
            if orig_cw then return orig_cw(...) end
        end
    end

    local function viewPage(view)
        return function()
            if not aire.buildViewSnapshot then return end
            local w = aire:buildViewSnapshot(view)
            if w then galleryPage(w) end
        end
    end

    local PAGES = {
        { _("Home (test data)"), viewPage("home") },
        { _("Library (test data)"), viewPage("library") },
        { _("Collections (test data)"), viewPage("collections") },
        { _("History (test data)"), viewPage("history") },
        { _("Stats (test data)"), viewPage("stats") },
        { _("Monthly recap (test data)"), viewPage("recap_month") },
        { _("Annual recap (test data)"), viewPage("recap_year") },
        { _("Calendar (test data)"), viewPage("calendar") },
        { _("Finished (test data)"), viewPage("finished") },
        { _("Sort a list"), function()
            local items = {}
            for i, t in ipairs({ _("Favorites"), _("Fantasy"), _("Science Fiction"), _("To read"), _("Classics") }) do
                items[i] = { text = t, label = t }
            end
            UIManager:show(require("ui/widget/sortwidget"):new{
                title = _("Sort collections"), item_table = items, callback = function() end,
            })
        end },
        { _("Data page"), function()
            UIManager:show(require("ui/widget/keyvaluepage"):new{
                title = _("Book stats"),
                kv_pairs = {
                    { _("Title"), title }, { _("Author"), "Brandon Sanderson" },
                    "----",
                    { _("Reading time"), "5 h 32 min" }, { _("Pages read"), "214" },
                    { _("Average speed"), "39 págs./h" }, { _("Days reading"), "9" },
                    "----",
                    { _("Started"), "2026-11-02" }, { _("Last read"), "2026-11-16" },
                },
            })
        end },
        { _("Book information"), function()
            local target = (rui and rui.bookinfo) or (fm and fm.bookinfo)
            if target and file then target:show(file) end
        end },
        { _("Image / cover viewer"), function()
            local cover_bb
            if file then
                local ok2, bim = pcall(require, "bookinfomanager")
                local info = ok2 and bim and bim:getBookInfo(file, true)
                cover_bb = info and info.cover_bb
            end
            if not cover_bb then
                local bb = Blitbuffer.new(360, 540, Blitbuffer.TYPE_BB8)
                bb:fill(Blitbuffer.COLOR_GRAY_E)
                bb:paintBorder(0, 0, 360, 540, 2, Blitbuffer.COLOR_BLACK)
                bb:paintRect(40, 120, 280, 14, Blitbuffer.COLOR_BLACK)
                bb:paintRect(70, 150, 220, 10, Blitbuffer.COLOR_DARK_GRAY)
                cover_bb = bb
            end
            UIManager:show(require("ui/widget/imageviewer"):new{
                image = cover_bb,
                title_text = _("Image"),
                fullscreen = true,
            })
        end },
        { _("Folder shortcuts (with data)"), function()
            local sc = fm and (fm.folder_shortcuts or fm.shortcuts) -- KOReader lo registra como folder_shortcuts
            if not (sc and sc.onShowFolderShortcutsDialog) then return end
            local orig = sc.folder_shortcuts
            sc.folder_shortcuts = {
                ["/mnt/us/books"] = { text = _("Books"), time = os.time() },
                ["/mnt/us/books/Fantasia"] = { text = _("Fantasy"), time = os.time() - 100 },
                ["/mnt/us/books/CienciaFiccion"] = { text = _("Science Fiction"), time = os.time() - 200 },
                ["/mnt/us/documents"] = { text = _("Documents"), time = os.time() - 300 },
            }
            sc:onShowFolderShortcutsDialog()
            restoreOnClose(sc.shortcuts_menu, function() sc.folder_shortcuts = orig end)
        end },
        { _("Folder shortcuts (empty)"), function()
            local sc = fm and (fm.folder_shortcuts or fm.shortcuts) -- KOReader lo registra como folder_shortcuts
            if not (sc and sc.onShowFolderShortcutsDialog) then return end
            local orig = sc.folder_shortcuts
            sc.folder_shortcuts = {}
            sc:onShowFolderShortcutsDialog()
            restoreOnClose(sc.shortcuts_menu, function() sc.folder_shortcuts = orig end)
        end },
        { _("Calendar (with data)"), function()
            if not (stats_mod and stats_mod.onShowCalendarView) then return end
            local orig_get = stats_mod.getReadBookByDay
            stats_mod.getReadBookByDay = function(_s, ym)
                local y = tonumber(ym:sub(1, 4)) or 2026
                local m = tonumber(ym:sub(6, 7)) or 11
                local fm_data = M.fakeMonth(y, m)
                local out = {}
                for d, info in pairs(fm_data.days) do
                    local key = string.format("%04d-%02d-%02d", y, m, d)
                    -- Misma forma que ReaderStatistics:getReadBookByDay: el calendario
                    -- de KOReader necesita id (elige el tono de cada libro con id % n)
                    out[key] = { { id = 1, title = title, duration = info.secs, time = info.secs, pages = info.pages } }
                end
                return out
            end
            stats_mod:onShowCalendarView()
            restoreOnClose(curTop(), function() stats_mod.getReadBookByDay = orig_get end)
        end },
        { _("Calendar (empty)"), function()
            if not (stats_mod and stats_mod.onShowCalendarView) then return end
            local orig_get = stats_mod.getReadBookByDay
            stats_mod.getReadBookByDay = function() return {} end
            stats_mod:onShowCalendarView()
            restoreOnClose(curTop(), function() stats_mod.getReadBookByDay = orig_get end)
        end },
        { _("Reading progress (with data)"), function()
            if stats_mod and stats_mod.onShowReaderProgress then stats_mod:onShowReaderProgress() end
        end },
        { _("Reading progress (empty)"), function()
            if not (stats_mod and stats_mod.onShowReaderProgress) then return end
            local orig_f = stats_mod.getCurrentStat
            stats_mod.getCurrentStat = function() return { 0, 0, 0, 0, 0, 0, 0 } end
            stats_mod:onShowReaderProgress()
            restoreOnClose(curTop(), function() stats_mod.getCurrentStat = orig_f end)
        end },
        { _("Vocabulary builder (with data)"), function()
            if not (vocab_mod and vocab_mod.onShowVocabBuilder) then return end
            vocab_mod:onShowVocabBuilder()
            local w = vocab_mod.widget
            if w then
                local now = os.time()
                w.selectVocabItems = function() end
                w.item_table = {
                    { word = "effulgent", book_title = title, due_time = now - 60, review_count = 0, callback = function() end },
                    { word = "halcyon", book_title = title, due_time = now - 120, review_count = 1, callback = function() end },
                    { word = "perspicacious", book_title = "El camino de los reyes", due_time = now + 86400 * 2, review_count = 2, callback = function() end },
                    { word = "ephemeral", book_title = "Juramentada", due_time = now + 86400 * 5, review_count = 3, callback = function() end },
                }
                w.show_page = 1
                w.page_num = 1
                if w._populateItems then w:_populateItems() end
                if w.title_bar and w.title_bar.setSubTitle then
                    w.title_bar:setSubTitle(string.format(_("Vocabulary review · %d words"), #w.item_table), true)
                end
            end
        end },
        { _("Vocabulary builder (empty)"), function()
            if not (vocab_mod and vocab_mod.onShowVocabBuilder) then return end
            vocab_mod:onShowVocabBuilder()
            local w = vocab_mod.widget
            if w then
                w.selectVocabItems = function() end
                w.item_table = {}
                w.show_page = 1
                w.page_num = 1
                if w._populateItems then w:_populateItems() end
                if w.title_bar and w.title_bar.setSubTitle then
                    w.title_bar:setSubTitle(_("Vocabulary review · 0 words"), true)
                end
            end
        end },
        { _("Book status (with data)"), function()
            if not rui then return end
            local bs = require("ui/widget/bookstatuswidget"):new{ ui = rui }
            UIManager:show(bs)
            bs:setStar(4)
            if bs.note_widget then bs.note_widget:setText(_("A very entertaining short story within the Archive.")) end
        end },
        { _("Book status (empty)"), function()
            if not rui then return end
            local bs = require("ui/widget/bookstatuswidget"):new{ ui = rui }
            UIManager:show(bs)
            bs:setStar(0)
            if bs.note_widget then bs.note_widget:setText(_("Tap to add or edit your review of this book…")) end
        end },
        { _("Book map"), function()
            if rui and rui.thumbnail and rui.thumbnail.onShowBookMap then rui.thumbnail:onShowBookMap() end
        end },
        { _("Page browser"), function()
            if rui and rui.thumbnail and rui.thumbnail.onShowPageBrowser then rui.thumbnail:onShowPageBrowser() end
        end },
        { _("Table of contents (with data)"), function()
            if rui and rui.toc and rui.toc.onShowToc then rui.toc:onShowToc() end
        end },
        { _("Table of contents (empty)"), function()
            if not (rui and rui.toc and rui.toc.onShowToc) then return end
            local orig_toc = rui.toc.toc
            rui.toc.toc = {}
            rui.toc:onShowToc()
            restoreOnClose(rui.toc.toc_menu, function() rui.toc.toc = orig_toc end)
        end },
        { _("Bookmarks (with data)"), function()
            if not (rui and rui.bookmark and rui.bookmark.onShowBookmark) then return end
            local ann = rui.annotation
            local orig_ann = ann and ann.annotations
            if ann then
                ann.annotations = {
                    { page = 22, pageno = 22, chapter = _("Chapter 1"), datetime = "2026-11-14 10:20:00",
                      text = "El tiempo no se detiene para nadie.", note = "Recordar esta escena." },
                    { page = 156, pageno = 156, chapter = _("Chapter 7"), datetime = "2026-11-16 14:10:00",
                      text = "La vida en la corte está sofocando el espíritu libre de Lift." },
                    { page = 190, pageno = 190, chapter = _("Chapter 8"), datetime = "2026-11-12 21:05:00" },
                }
            end
            rui.bookmark:onShowBookmark()
            local bm = rui.bookmark.bookmark_menu and rui.bookmark.bookmark_menu[1]
            if ann then restoreOnClose(bm, function() ann.annotations = orig_ann end) end
        end },
        { _("Bookmarks (empty)"), function()
            if not (rui and rui.bookmark and rui.bookmark.onShowBookmark) then return end
            local ann = rui.annotation
            local orig_ann = ann and ann.annotations
            if ann then ann.annotations = {} end
            rui.bookmark:onShowBookmark()
            local bm = rui.bookmark.bookmark_menu and rui.bookmark.bookmark_menu[1]
            if ann then restoreOnClose(bm, function() ann.annotations = orig_ann end) end
        end },
        { _("Search results (with data)"), function()
            if not (rui and rui.search and rui.search.onShowFindAllResults) then return end
            local rs = rui.search
            local orig_res, orig_q = rs.findall_results, rs.last_search_text
            rs.last_search_text = "Oscuridad"
            rs.findall_results = {
                { idx = 1, start = 34, mandatory = "34", text = "…que ella solo conoce como Oscuridad, la vida en la corte…" },
                { idx = 2, start = 156, mandatory = "156", text = "…la sombra de Oscuridad en el patio del palacio…" },
                { idx = 3, start = 214, mandatory = "214", text = "…frente a Oscuridad sin retroceder un solo paso…" },
                { idx = 4, start = 279, mandatory = "279", text = "…últimas palabras de Oscuridad antes del amanecer…" },
            }
            rs:onShowFindAllResults()
            restoreOnClose(rs.result_menu, function()
                rs.findall_results = orig_res
                rs.last_search_text = orig_q
            end)
        end },
        { _("Search results (empty)"), function()
            if not (rui and rui.search and rui.search.onShowFindAllResults) then return end
            local rs = rui.search
            local orig_res, orig_q = rs.findall_results, rs.last_search_text
            rs.last_search_text = "zzzz"
            rs.findall_results = {}
            rs:onShowFindAllResults()
            restoreOnClose(rs.result_menu, function()
                rs.findall_results = orig_res
                rs.last_search_text = orig_q
            end)
        end },
    }

    runSwipeGallery(PAGES, "fullscreen", function()
        if aire.finishViewSnapshots then aire:finishViewSnapshots() end
    end)
end

return M
