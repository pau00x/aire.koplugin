--[[
    aire.koplugin/styles/plugins/statspages.lua
    Pantallas del plugin Estadísticas rehechas con las piezas de ui/pages.lua
    (mismos datos y mismas acciones que KOReader; si algo falla, la de KOReader):

      Estadísticas libro actual (opción A): tarjeta de progreso con barra y
        fecha estimada, 4 casillas (tiempo leído, por página, días, páginas de
        hoy) y debajo el resto de datos en filas.
      Intervalo de tiempo (opción A): tres tarjetas con su resumen (todo / esta
        semana / este mes); cada lista (libros, semanas, meses) en tarjetas con
        una barra proporcional.
      Línea de tiempo de un día (hoy, o el que se toca en el calendario): horas seguidas de la primera a la
        última lectura, los libros en una tarjeta-leyenda y flechas para
        cambiar de día.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Geom = require("ui/geometry")
local FrameContainer = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local datetime = require("datetime")
local logger = require("logger")
local userpatch = require("userpatch")
local _ = require("gettext")
local C_ = _.pgettext
local N_ = _.ngettext
local T = require("ffi/util").template
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/Stats"

-- Pantallas comunes (ui/pages.lua, cargado una vez en main.lua)
local function getP() return package.loaded.aire_pages end

-- Tiempos como en el resto de Aire ("1 h 06 min"), también los que ya vienen
-- escritos por KOReader ("01:06:26")
local fmtDuration = package.loaded.aire_ui.duration
local function pretty(text)
    local UI = package.loaded.aire_ui
    return (UI.prettyDate(UI.prettyDurations(text)):gsub("(%d)%%", "%1 %%"))
end

-- Segundos aproximados de un texto de duración de KOReader ("1:05:00", "1h 05m", "1 h 05 min"…)
local function parseDuration(str)
    str = tostring(str or "")
    local h, m, s = str:match("(%d+):(%d+):(%d+)")
    if h then return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s) end
    h, m = str:match("^%s*(%d+):(%d+)")
    if h then return tonumber(h) * 3600 + tonumber(m) * 60 end
    local total, found = 0, false
    for num, unit in str:gmatch("(%d+)%s*(%a)") do
        local n = tonumber(num)
        unit = unit:lower()
        if unit == "d" then total = total + n * 86400; found = true
        elseif unit == "h" then total = total + n * 3600; found = true
        elseif unit == "m" then total = total + n * 60; found = true
        elseif unit == "s" then total = total + n; found = true end
    end
    return found and total or nil
end

-- Quita "▸", "◂" y "ⓘ" del final de las claves de KOReader
local function plainKey(k)
    return (tostring(k or ""):gsub("%s*[\226][\150\151][\130\182\184]%s*$", ""):gsub("%s*\226\147\152%s*$", ""))
end

--===========================================================================
-- Estadísticas libro actual
--===========================================================================
local CUR = {
    session_time = _("Time spent reading this session"), session_pages = _("Pages read this session"),
    today_time = _("Time spent reading today"), today_pages = _("Pages read today"),
    total_time = _("Total time spent on this book"), read_time = _("Time spent reading"),
    left = _("Estimated reading time left"), days = _("Days reading this book"),
    avg_day = _("Average time per day"), start = _("Book start date"),
    finish = _("Estimated finish date"), finished = _("Book marked as finished"),
    current = _("Current page/Total pages"), pages_read = _("Pages read"),
    avg_page = _("Average time per page"),
}

-- Tarjeta unificada estilo Estadísticas / Recap (blanca con borde fino negro y ancho exacto)
local function statsCard(P, vg, w, pad)
    local p = pad or P.S(10)
    local in_w = math.max(10, w - 2 * (p + Size.border.thin))
    return FrameContainer:new{
        bordersize = Size.border.thin,
        color = P.BLACK,
        background = P.WHITE,
        radius = P.S(10),
        padding = p,
        width = w,
        LeftContainer:new{ dimen = Geom:new{ w = in_w, h = vg:getSize().h }, vg },
    }
end

local function buildCurrentStats(kv_pairs)
    local P = getP()
    local S = P.S
    local by, order = {}, {}
    for _i, e in ipairs(kv_pairs) do
        if type(e) == "table" then
            local k = plainKey(e[1])
            local id
            for name, txt in pairs(CUR) do if txt == k then id = name end end
            e._key = k
            if id then by[id] = e end
            table.insert(order, { id = id, e = e })
        end
    end
    local RUI = package.loaded["apps/reader/readerui"]
    local props = RUI and RUI.instance and RUI.instance.doc_props
    local title = props and (props.display_title or props.title) or nil

    return P.Page:new{
        title = _("Current statistics"),
        subtitle = title,
        in_reader = true,
        build = function(_page, w, h)
            local widgets = {}
            local pad = S(10)
            local gap = S(10)
            local in_w = w - 2 * (pad + Size.border.thin)

            -- 1. Tarjeta Progreso (blanca, borde fino negro, % a la derecha)
            local cur = by.current and tostring(by.current[2]) or ""
            local pct = tonumber(cur:match("%((%d+)%%%)")) or 0
            local pages_txt = cur:gsub("%s*%(.-%)%s*$", "")
            local fin = by.finish or by.finished
            local fin_txt = fin and pretty((tostring(fin[2]):gsub("^%s*%(.-%)%s*", ""))) or nil
            local p_lbl = P.label(_("Progress"))
            local p_pct = TextWidget:new{ text = pct .. " %", face = P.face(true, 18), fgcolor = P.BLACK, padding = 0 }
            local ph = math.max(p_lbl:getSize().h, p_pct:getSize().h)
            local prog_head = package.loaded.aire_ui.sides(in_w, ph, p_lbl, p_pct)
            local prog_foot
            if fin_txt and fin_txt ~= "" then
                -- Qué fecha es: la prevista para acabarlo o la de cuando se acabó
                fin_txt = T(by.finish and _("Expected finish: %1") or _("Finished on: %1"), fin_txt)
                local pl = TextWidget:new{ text = pages_txt, face = P.face(false, 12), fgcolor = P.GRAY_DARK, padding = 0 }
                local pr = TextWidget:new{ text = fin_txt, face = P.face(false, 12), fgcolor = P.GRAY_DARK,
                    max_width = math.max(S(60), in_w - pl:getSize().w - S(10)), padding = 0 }
                local fh = math.max(pl:getSize().h, pr:getSize().h)
                prog_foot = package.loaded.aire_ui.sides(in_w, fh, pl, pr)
            else
                prog_foot = TextWidget:new{ text = pages_txt, face = P.face(false, 12), fgcolor = P.GRAY_DARK, max_width = in_w, padding = 0 }
            end
            local prog_vg = VerticalGroup:new{
                align = "left",
                prog_head,
                VerticalSpan:new{ width = S(6) },
                P.bar(in_w, pct / 100, S(7)),
                VerticalSpan:new{ width = S(6) },
                prog_foot,
            }
            local prog_card = P.tappable(statsCard(P, prog_vg, w, pad), fin and fin.callback)
            prog_card._aire_gap = gap
            table.insert(widgets, prog_card)

            -- 2. 4 casillas KPI 2x2 (estilo Hitos de Recap)
            local tw = math.floor((w - gap) / 2)
            local tw2 = w - tw - gap
            local function kpiTile(id, cw)
                local e = by[id]
                local t_in = math.max(10, cw - 2 * (pad + Size.border.thin))
                local vg = VerticalGroup:new{
                    align = "left",
                    TextWidget:new{ text = e and e._key or CUR[id], face = P.face(true, 11), fgcolor = P.GRAY_DARK, max_width = t_in, padding = 0 },
                    VerticalSpan:new{ width = S(4) },
                    TextWidget:new{ text = pretty(e and e[2] or "—"), face = P.face(true, 16), fgcolor = P.BLACK, max_width = t_in, padding = 0 },
                }
                return P.tappable(statsCard(P, vg, cw, pad), e and e.callback)
            end
            local r1 = HorizontalGroup:new{ align = "top", kpiTile("read_time", tw), HorizontalSpan:new{ width = gap }, kpiTile("avg_page", tw2) }
            r1._aire_gap = gap
            local r2 = HorizontalGroup:new{ align = "top", kpiTile("days", tw), HorizontalSpan:new{ width = gap }, kpiTile("today_pages", tw2) }
            r2._aire_gap = gap
            table.insert(widgets, r1)
            table.insert(widgets, r2)

            -- 3. Resto de métricas agrupadas en tarjeta DETALLES
            local used = { current = true, read_time = true, avg_page = true, days = true, today_pages = true,
                finish = true, finished = true }
            local rest = {}
            for _i, o in ipairs(order) do
                if not (o.id and used[o.id]) then table.insert(rest, o.e) end
            end
            if #rest > 0 then
                local rows = {}
                for _i, e in ipairs(rest) do
                    table.insert(rows, { e._key, pretty(e[2]), callback = e.callback })
                end
                local det_card = P.dataCards({ { title = _("DETAILS"), rows = rows } }, w)
                det_card._aire_gap = gap
                table.insert(widgets, det_card)
            end
            return P.packPages(widgets, h)
        end,
    }
end

--===========================================================================
-- Intervalo de tiempo
--===========================================================================
local function dbSummary(stats)
    pcall(stats.insertDB, stats)
    local res = { total = 0, books = 0, week = 0, month = 0 }
    local conn
    local ok, err = pcall(function()
        conn = require("lua-ljsqlite3/init").open(DataStorage:getSettingsDir() .. "/statistics.sqlite3", "ro")
        local t = os.date("*t")
        local wday = (t.wday + 5) % 7 -- lunes = 0
        local week_start = os.time{ year = t.year, month = t.month, day = t.day - wday, hour = 0 }
        local month_start = os.time{ year = t.year, month = t.month, day = 1, hour = 0 }
        -- (page_stat, como las listas de KOReader que abre cada tarjeta: con
        -- page_stat_data los totales no cuadrarían por el redondeo)
        local total, books, week, month = conn:rowexec(string.format([[
            SELECT sum(duration), count(DISTINCT id_book),
                   sum(CASE WHEN start_time >= %d THEN duration END),
                   sum(CASE WHEN start_time >= %d THEN duration END)
            FROM page_stat;]], week_start, month_start))
        res.total, res.books = tonumber(total) or 0, tonumber(books) or 0
        res.week, res.month = tonumber(week) or 0, tonumber(month) or 0
    end)
    if conn then pcall(conn.close, conn) end
    if not ok then logger.warn("Aire/Stats: error en el resumen:", err) end
    return res
end

-- Lista en tarjetas con barra (semanas, meses, libros)
local function showListPage(stats, title, subtitle, kv_pairs, metric)
    local P = getP()
    local page
    page = P.Page:new{
        _aire_dock_tab = "stats",
        title = title,
        subtitle = subtitle,
        build = function(_pg, w, h)
            local maxv = 0
            for _i, e in ipairs(kv_pairs) do
                local v = metric(e) or 0
                if v > maxv then maxv = v end
            end
            local widgets = {}
            -- Tarjeta común (ui/list.lua): nombre (negrita si abre su
            -- detalle), el dato a la derecha y la barra proporcional debajo
            local Lst = package.loaded.aire_list
            for _i, e in ipairs(kv_pairs) do
                if type(e) == "table" and e[1] then
                    local v = metric(e) or 0
                    local cb = e.callback
                    local card = Lst.card({
                        title = tostring(e[1]), bold = cb ~= nil,
                        right = { text = pretty(e[2]) },
                        body = function(in_w) return P.bar(in_w, maxv > 0 and v / maxv or 0) end,
                        fit = true,
                    }, w)
                    table.insert(widgets, P.tappable(card, cb and function()
                        stats.kv = page
                        cb()
                    end))
                end
            end
            return P.packPages(widgets, h)
        end,
    }
    stats.kv = page
    page:show()
end

local function pagesOf(e) return tonumber(tostring(e[2] or ""):match("%((%d+)")) end
local function secondsOf(e) return parseDuration(e[2]) end

local function showTimeRange(stats)
    local P = getP()
    local sum = dbSummary(stats)
    local main
    main = P.Page:new{
        _aire_dock_tab = "stats",
        title = _("Time range statistics"),
        build = function(_pg, w, h)
            -- Tarjeta común (ui/list.lua): abre otra lista, en negrita y con ›
            local function navCard(title, sub, on_tap)
                return P.tappable(package.loaded.aire_list.card({
                    title = title, bold = true, sub = sub, right = { chevron = true }, fit = true,
                }, w), on_tap)
            end
            local widgets = {
                navCard(_("All books"), fmtDuration(sum.total) .. " · " .. T(N_("%1 book", "%1 books", sum.books or 0), sum.books or 0),
                    function()
                        local total_msg, kv = stats:getTotalStats()
                        showListPage(stats, _("All books"), pretty(total_msg), kv, secondsOf)
                    end),
                navCard(_("Books by week"), T(_("This week: %1"), fmtDuration(sum.week)), function()
                    showListPage(stats, _("Books by week"), nil, stats:getDatesFromAll(0, "weekly", true), pagesOf)
                end),
                navCard(_("Books by month"), T(_("This month: %1"), fmtDuration(sum.month)), function()
                    showListPage(stats, _("Books by month"), nil, stats:getDatesFromAll(0, "monthly", true), pagesOf)
                end),
            }
            return P.packPages(widgets, h)
        end,
        close_callback = function() stats.kv = nil end,
    }
    stats.kv = main
    main:show()
end

--===========================================================================
-- Línea de tiempo de hoy
--===========================================================================
local SHADES = { 0x00, 0x66, 0x99, 0x33, 0xBB, 0x55 }
local function shade(i) return Blitbuffer.Color8(SHADES[((i - 1) % #SHADES) + 1]) end

-- Pista de una hora: línea fina y los ratos de lectura como barras redondeadas
local HourTrack = Widget:extend{ width = 0, height = 0, spans = nil }
function HourTrack:getSize() return Geom:new{ w = self.width, h = self.height } end
function HourTrack:paintTo(bb, x, y)
    local h = self.height
    bb:paintRect(x, y + math.floor(h / 2), self.width, 1, Blitbuffer.COLOR_LIGHT_GRAY)
    local bh = math.max(4, math.floor(h * 0.55))
    local by = y + math.floor((h - bh) / 2)
    for _i, sp in ipairs(self.spans or {}) do
        local sx = x + math.floor(self.width * sp.a)
        local sw = math.max(bh, math.floor(self.width * (sp.b - sp.a)))
        bb:paintRoundedRect(sx, by, sw, bh, sp.color, math.floor(bh / 2))
    end
end

-- Ratos seguidos (menos de 3 minutos entre uno y otro), en una sola barra
local function joined(periods)
    local list, res = {}, {}
    for _i, p in ipairs(periods or {}) do
        if p.start and p.finish then table.insert(list, p) end
    end
    table.sort(list, function(a, b) return a.start < b.start end)
    for _i, p in ipairs(list) do
        local last = res[#res]
        if last and p.start - last.finish < 180 then
            last.finish = math.max(last.finish, p.finish)
        else
            table.insert(res, { start = p.start, finish = p.finish })
        end
    end
    return res
end

-- Página de un día. date = { year, month, day } (nil: hoy); on_close(month), al volver
local function showTimeline(stats, date, on_close)
    local P = getP()
    local S = P.S
    local settings = stats.settings or {}
    local start_h, start_m = settings.calendar_day_start_hour or 0, settings.calendar_day_start_minute or 0
    local now = os.time()
    local today = os.date("*t", now)
    if today.hour * 3600 + today.min * 60 + today.sec < start_h * 3600 + start_m * 60 then
        today = os.date("*t", now - 86400 + 10800)
    end
    local function dayStart(d, offset)
        return os.time{ year = d.year, month = d.month, day = d.day + (offset or 0), hour = start_h, min = start_m }
    end
    local today_ts = dayStart(today)
    local day_ts = date and dayStart(date) or today_ts
    local books, secs, total, date_txt, sub_txt
    local function load()
        local next_ts = dayStart(os.date("*t", day_ts), 1)
        books = stats:getBooksFromPeriod(day_ts, next_ts) or {}
        secs = stats:getReadingDurationBySecond(day_ts) or {}
        table.sort(books, function(a, b) return (a.duration or 0) > (b.duration or 0) end)
        total = 0
        for _i, b in ipairs(books) do total = total + (tonumber(b.duration) or 0) end
        local long = package.loaded.aire_ui.longDate
        date_txt = long and long(day_ts) or datetime.secondsToDate(day_ts, true)
        sub_txt = fmtDuration(total)
        if #books > 0 then
            sub_txt = sub_txt .. " · " .. T(N_("%1 book", "%1 books", #books), #books)
        end
    end
    load()
    local page
    page = P.Page:new{
        _aire_dock_tab = "stats",
        title = C_("aire", "Timeline"),
        close_callback = function()
            stats.kv = nil
            if on_close then on_close(os.date("%Y-%m", day_ts)) end
        end,
        subtitle = sub_txt,
        build = function(_pg, w, h)
            local widgets = {}
            local pad = S(10)
            local gap = S(10)
            -- En horizontal, las horas y los libros en dos columnas
            local Screen = require("device").screen
            local two_cols = Screen:getWidth() > Screen:getHeight() and #books > 0
            local card_w = two_cols and math.floor((w - gap) / 2) or w
            local in_w = card_w - 2 * (pad + Size.border.thin)
            local colors = {}
            for i, b in ipairs(books) do colors[b.book_id] = shade(i) end

            -- 1. Navegador de fecha arriba (idéntico a Calendario y Resumen)
            local function goDay(delta)
                day_ts = dayStart(os.date("*t", day_ts), delta)
                load()
                page.subtitle, page.page_no = sub_txt, 1
                page:refresh()
            end
            local nav_row = package.loaded.aire_screen.periodNav(w, date_txt, {
                compact = true, no_next = day_ts >= today_ts,
                on_prev = function() goDay(-1) end,
                on_next = function() goDay(1) end,
            })
            nav_row._aire_gap = gap
            table.insert(widgets, nav_row)

            -- Horas seguidas, de la primera a la última con lectura
            local by_hour, first_h, last_h = {}, nil, nil
            for hr = 0, 23 do
                local a0, a1 = hr * 3600, (hr + 1) * 3600
                local spans = {}
                for book_id, v in pairs(secs) do
                    for _j, p in ipairs(joined(v.periods)) do
                        local s0, s1 = math.max(a0, p.start or 0), math.min(a1, p.finish or 0)
                        if s1 > s0 then
                            table.insert(spans, { a = (s0 - a0) / 3600, b = (s1 - a0) / 3600, color = colors[book_id] or P.BLACK })
                        end
                    end
                end
                if #spans > 0 then
                    by_hour[hr] = spans
                    first_h = first_h or hr
                    last_h = hr
                end
            end

            -- 3. Libros del día: tarjeta leyenda (la montamos antes para medir el espacio libre)
            local legend_card
            if #books > 0 then
                local list = VerticalGroup:new{
                    align = "left",
                    P.label(_("BOOKS TODAY")),
                    VerticalSpan:new{ width = S(4) },
                }
                for i, b in ipairs(books) do
                    local sq = S(14)
                    local Sq = Widget:extend{}
                    local color = shade(i)
                    function Sq:getSize() return Geom:new{ w = sq, h = sq } end
                    function Sq:paintTo(bb, x, y) bb:paintRoundedRect(x, y, sq, sq, color, math.floor(sq / 3)) end
                    local LIST = package.loaded.aire_screen.LIST
                    local pages = pagesOf(b)
                    local tm = TextWidget:new{ text = fmtDuration(tonumber(b.duration) or 0)
                            .. (pages and " · " .. T(_("%1 pp."), pages) or ""), face = P.face(false, LIST.VALUE),
                        fgcolor = P.GRAY_DARK, padding = 0 }
                    local name_w = in_w - sq - S(10) - tm:getSize().w - S(10)
                    local name = TextWidget:new{ text = tostring(b[1] or ""), face = P.face(false, LIST.SUB),
                        fgcolor = P.BLACK, padding = 0, max_width = math.max(S(40), name_w) }
                    local lh = S(LIST.ROW_H)
                    if i > 1 then table.insert(list, P.line(in_w)) end
                    local row = package.loaded.aire_ui.sides(in_w, lh,
                        HorizontalGroup:new{ align = "center", Sq:new{}, HorizontalSpan:new{ width = S(10) }, name }, tm)
                    -- Como en KOReader: tocar, estadísticas del libro (y vuelve
                    -- aquí); mantener, borrar su tiempo de este día
                    table.insert(list, P.tappable(row, b.callback and function()
                        stats.kv = page
                        b.callback()
                    end, b.hold_callback and function()
                        b.hold_callback({ removeKeyValueItem = function()
                            load()
                            page.subtitle = sub_txt
                            page:refresh()
                        end }, b)
                    end))
                end
                legend_card = statsCard(P, list, card_w, pad)
                legend_card._aire_gap = gap
            end

            -- 2. Tarjeta Actividad por horas (altura dinámica para que quepa todo en 1 página)
            if first_h then
                local act_lbl = P.label(_("HOURLY ACTIVITY"))
                local used_h = nav_row:getSize().h + gap + (legend_card and not two_cols and (legend_card:getSize().h + gap) or 0)
                    + 2 * (pad + Size.border.thin) + act_lbl:getSize().h + S(8)
                -- Horas seguidas; si no caben, solo las que tienen lectura
                local hours = {}
                for hr = first_h, last_h do table.insert(hours, hr) end
                if #hours * S(20) > h - used_h then
                    hours = {}
                    for hr = first_h, last_h do
                        if by_hour[hr] then table.insert(hours, hr) end
                    end
                end
                local hh = math.max(S(20), math.min(S(36), math.floor((h - used_h) / #hours)))
                local label_w = S(52)
                local track_w = in_w - label_w
                local act_vg = VerticalGroup:new{
                    align = "left",
                    act_lbl,
                    VerticalSpan:new{ width = S(8) },
                }
                for _i, hr in ipairs(hours) do
                    local lbl = string.format("%02d:%02d", (hr + start_h) % 24, start_m)
                    table.insert(act_vg, HorizontalGroup:new{
                        align = "center",
                        LeftContainer:new{ dimen = Geom:new{ w = label_w, h = hh },
                            TextWidget:new{ text = lbl, face = P.face(false, 13),
                                fgcolor = by_hour[hr] and P.BLACK or P.GRAY_DARK, padding = 0 } },
                        HourTrack:new{ width = track_w, height = hh, spans = by_hour[hr] or {} },
                    })
                end
                local act_card = statsCard(P, act_vg, card_w, pad)
                if two_cols then
                    act_card = HorizontalGroup:new{ align = "top", act_card, HorizontalSpan:new{ width = gap }, legend_card }
                    legend_card = nil
                end
                act_card._aire_gap = gap
                table.insert(widgets, act_card)
            else
                local empty_vg = CenterContainer:new{
                    dimen = Geom:new{ w = in_w, h = S(120) },
                    TextWidget:new{ text = _("No reading activity in this period"), face = P.face(false, 14),
                        fgcolor = P.GRAY_DARK, padding = 0 },
                }
                local empty_card = statsCard(P, empty_vg, card_w, pad)
                empty_card._aire_gap = gap
                table.insert(widgets, empty_card)
            end
            if legend_card then table.insert(widgets, legend_card) end
            return P.packPages(widgets, h)
        end,
    }
    page:show()
    return page
end

--===========================================================================
-- Enganches
--===========================================================================
local function patchStats(ReaderStatistics)
    if not ReaderStatistics or ReaderStatistics._aire_stat_pages then return end
    ReaderStatistics._aire_stat_pages = true

    -- Estadísticas libro actual: KOReader crea un KeyValuePage con este título
    -- (desde el menú y desde la acción de gestos): se devuelve la pantalla de Aire
    if not KeyValuePage._aire_current_stats then
        KeyValuePage._aire_current_stats = true
        local title_cur = _("Current statistics")
        local base_new = KeyValuePage.new
        KeyValuePage.new = function(cls, o)
            if cls == KeyValuePage and type(o) == "table" and o.title == title_cur and type(o.kv_pairs) == "table" then
                local ok, page = pcall(buildCurrentStats, o.kv_pairs)
                if ok and page then return page end
                logger.warn("Aire/Stats: libro actual:", page)
            end
            return base_new(cls, o)
        end
    end

    safeWrap(ReaderStatistics, "onShowTimeRange", function(orig_range, self, ...)
        local ok, err = pcall(showTimeRange, self)
        if ok then return true end
        logger.warn("Aire/Stats: intervalo de tiempo:", err)
        return orig_range(self, ...)
    end, TAG)

    local ok_cv, CalendarView = pcall(require, "calendarview")
    if ok_cv and type(CalendarView) == "table" and CalendarView.showCalendarDayView and not CalendarView._aire_timeline_page then
        CalendarView._aire_timeline_page = true
        local orig_day = CalendarView.showCalendarDayView
        CalendarView._aire_show_day = showTimeline
        CalendarView.showCalendarDayView = function(cv, reader_statistics, ...)
            local ok, err = pcall(showTimeline, reader_statistics)
            if ok then return end
            logger.warn("Aire/Stats: línea de tiempo:", err)
            return orig_day(cv, reader_statistics, ...)
        end
    end
end

-- Protegido: los parches de plugins se ejecutan dentro de FileManager:init
userpatch.registerPatchPluginFunc("statistics", function(plugin)
    local ok, err = pcall(patchStats, plugin)
    if not ok then logger.warn("Aire/Stats: no se pudo aplicar:", err) end
end)

logger.dbg("Aire/StatsPages: aplicado desde el plugin")
