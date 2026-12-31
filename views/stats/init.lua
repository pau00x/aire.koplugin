--[[
    aire.koplugin/views/stats/init.lua
    Pestaña "Estadísticas" de la pantalla de inicio (panel de resumen):

      14:32                                   43%  [⏻]
      ┌────────┐ ┌────────┐ ┌────────┐
      │ 42 min │ │ 7 días │ │   12   │   <- hoy (+ páginas), racha, terminados este año
      └────────┘ └────────┘ └────────┘
      ÚLTIMOS 7 DÍAS · 4 h 10 min
      ▁ ▅ ▂   ▇ ▄ ▆                       <- barras por día (tocar: calendario de KOReader)
      L M X J V S D
      LEYENDO AHORA
      [portada] Título · 3 h 20 min · quedan ~2 h 50 min   (tocar: abrir)
      ESTE MES
      9 h 05 min      612 págs.      41 págs./h
      [dock]

    Datos: statistics.sqlite3 del plugin de Estadísticas (páginas leídas con
    hora y duración). Los terminados salen del estado de los libros del
    historial (fecha de "summary.modified").
    Se carga desde main.lua como "mixin" y reparte el resto en su carpeta:
    data (datos), charts (gráficos), parts (piezas comunes), goals (objetivos),
    calendar (calendario) y recap (resúmenes y hábitos).
    OJO: no usar "_" como variable.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local BookList = require("ui/widget/booklist")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ProgressWidget = require("ui/widget/progresswidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = require("device").screen
local BLACK = Blitbuffer.COLOR_BLACK
local GRAY_TEXT = Blitbuffer.COLOR_DARK_GRAY

local STATS_DIR = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "plugins/aire.koplugin/views/stats"
local StatsData = dofile(STATS_DIR .. "/data.lua")
local Charts = dofile(STATS_DIR .. "/charts.lua")(StatsData)
package.loaded.aire_ui.WeekBars = Charts.WeekBars -- (también en Progreso de lectura)

return function(Aire, ctx)
    local Parts = dofile(STATS_DIR .. "/parts.lua")(ctx, StatsData)
    for _i, name in ipairs({ "goals", "calendar", "recap" }) do
        dofile(STATS_DIR .. "/" .. name .. ".lua")(Aire, ctx, StatsData, Charts, Parts)
    end
    local S, face, tappable, config, saveConfig = ctx.S, ctx.face, ctx.tappable, ctx.config, ctx.saveConfig
    local fmtDuration, calcSpeed, loadStats, loadInProgressBooks, MONTHS, countFinishedYear = StatsData.fmtDuration, StatsData.calcSpeed, StatsData.loadStats, StatsData.loadInProgressBooks, StatsData.MONTHS, StatsData.countFinishedYear
    local WeekBars = Charts.WeekBars
    local card, sectionLabel, sectionRow, deltaText, subtitleWithDelta, freeStatsCovers = Parts.card, Parts.sectionLabel, Parts.sectionRow, Parts.deltaText, Parts.subtitleWithDelta, Parts.freeStatsCovers

    -- Tarjeta pequeña del bento (columna derecha): título izq, detalle dcha, cifra grande.
    -- Alto fijo (igual con o sin objetivo); sin objetivo, centra el contenido en vertical.
    local function bentoSmallCard(cw, title, big, right_sub, progress)
        local pad = S(10)
        local inner_w = cw - 2 * (pad + Size.border.thin)
        local sub_w = TextWidget:new{ text = right_sub or "", face = face(false, 11), fgcolor = GRAY_TEXT, padding = 0 }
        local ttl_max = math.max(S(30), inner_w - sub_w:getSize().w - S(6))
        local ttl_w = TextWidget:new{ text = title, face = face(true, 11), fgcolor = GRAY_TEXT, max_width = ttl_max, padding = 0 }
        local head_h = math.max(ttl_w:getSize().h, sub_w:getSize().h)
        local head = package.loaded.aire_ui.sides(inner_w, head_h, ttl_w, sub_w)
        local big_w = TextWidget:new{ text = big, face = face(true, 18), fgcolor = BLACK, max_width = inner_w, padding = 0 }
        local bar_gap, bar_h = S(6), S(4)
        local fixed_inner_h = head_h + S(4) + big_w:getSize().h + bar_gap + bar_h
        local vg = VerticalGroup:new{
            align = "left",
            head,
            VerticalSpan:new{ width = S(4) },
            big_w,
        }
        if progress ~= nil then
            table.insert(vg, VerticalSpan:new{ width = bar_gap })
            table.insert(vg, ProgressWidget:new{
                width = inner_w, height = bar_h, percentage = math.max(0, math.min(1, progress)),
                fillcolor = BLACK, bgcolor = Blitbuffer.COLOR_GRAY_D, bordersize = 0,
                radius = S(2), margin_h = 0, margin_v = 0,
            })
        end
        return card(LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = fixed_inner_h }, vg }, cw, { padding = pad })
    end

    -- Tarjeta grande del bento (columna izquierda): Racha protagonista igualada a la altura de la columna derecha
    local function bentoStreakCard(cw, ch, title, big, sub)
        local pad = S(12)
        local inner_w = cw - 2 * Size.border.thin
        local inner_h = ch - 2 * Size.border.thin
        local content_w = inner_w - 2 * pad
        local vg = VerticalGroup:new{
            align = "center",
            TextWidget:new{ text = title, face = face(true, 12), fgcolor = GRAY_TEXT, max_width = content_w, padding = 0 },
            VerticalSpan:new{ width = S(6) },
            TextWidget:new{ text = big, face = face(true, 26), fgcolor = BLACK, max_width = content_w, padding = 0 },
            VerticalSpan:new{ width = S(4) },
            TextWidget:new{ text = sub, face = face(false, 12), fgcolor = GRAY_TEXT, max_width = content_w, padding = 0 },
        }
        return card(CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = inner_h }, vg }, cw, { padding = 0, height = ch })
    end

    -- Tarjeta compacta de Recap para fila de 3 columnas (Mensual | Anual | Total)
    local function recapMiniCard(cw, card_title, card_sub, extra_h)
        local pad_h = S(9)
        local pad_v = S(9) + math.floor((extra_h or 0) / 2)
        local inner_w = cw - 2 * (pad_h + Size.border.thin)
        local chev = IconWidget:new{ icon = "chevron.right", width = S(14), height = S(14), alpha = true }
        local ttl_max = math.max(S(30), inner_w - chev:getSize().w - S(4))
        local ttl_w = TextWidget:new{ text = card_title, face = face(true, 13), fgcolor = BLACK, max_width = ttl_max, padding = 0 }
        local top_h = math.max(ttl_w:getSize().h, chev:getSize().h)
        local top_row = package.loaded.aire_ui.sides(inner_w, top_h, ttl_w, chev)
        local vg = VerticalGroup:new{
            align = "left",
            top_row,
            VerticalSpan:new{ width = S(3) },
            TextWidget:new{ text = card_sub, face = face(false, 11), fgcolor = GRAY_TEXT, max_width = inner_w, padding = 0 },
        }
        return FrameContainer:new{
            bordersize = Size.border.thin,
            color = BLACK,
            radius = S(10),
            padding_left = pad_h,
            padding_right = pad_h,
            padding_top = pad_v,
            padding_bottom = pad_v,
            width = cw,
            vg,
        }
    end

    -- Tarjeta de libro empezado (reutilizada en Estadísticas con cabecera "EMPEZADOS" y en la vista Empezados)
    function Aire:buildBookStatCard(w, item, opts)
        opts = opts or {}
        local file = item and item.file
        local pad = S(9)
        local inner_w = w - 2 * (pad + Size.border.thin)
        local body_vg = VerticalGroup:new{ align = "left" }

        if opts.header_title then
            local chev = IconWidget:new{ icon = "chevron.right", width = S(14), height = S(14), alpha = true }
            local right_grp = HorizontalGroup:new{ align = "center" }
            if opts.count and opts.count > 0 then
                table.insert(right_grp, TextWidget:new{
                    text = tostring(opts.count), face = face(false, 11), fgcolor = GRAY_TEXT, padding = 0,
                })
                table.insert(right_grp, HorizontalSpan:new{ width = S(3) })
            end
            table.insert(right_grp, chev)
            local lbl_w = sectionLabel(opts.header_title)
            local hh = math.max(lbl_w:getSize().h, right_grp:getSize().h)
            table.insert(body_vg, package.loaded.aire_ui.sides(inner_w, hh, lbl_w, right_grp))
            table.insert(body_vg, VerticalSpan:new{ width = S(6) })
        end

        if not file or lfs.attributes(file, "mode") ~= "file" then
            table.insert(body_vg, TextWidget:new{
                text = _("No book in progress"), face = face(false, 13), fgcolor = GRAY_TEXT,
                max_width = inner_w, padding = 0,
            })
            return card(body_vg, w, { padding = pad })
        end

        local props = {}
        if self.ui.bookinfo then
            local ok, p = pcall(self.ui.bookinfo.getDocProps, self.ui.bookinfo, file, nil, true)
            if ok and type(p) == "table" then props = p end
        end
        BookList.resetBookInfoCache(file)
        local info = BookList.getBookInfo(file) or {}
        local pf = tonumber(info.percent_finished) or 0
        local pages = tonumber(info.pages) or tonumber(props.pages)
        local title = props.display_title or props.title or (file:match("([^/]+)$") or file)

        local line = _("No stats for this book")
        if item.read_secs and item.read_secs > 0 then
            line = fmtDuration(item.read_secs)
            if pages and pages > 0 and item.read_pages and item.read_pages > 0 and pf < 1 then
                local left = math.max(0, pages * (1 - pf)) * (item.read_secs / item.read_pages)
                line = line .. " · " .. T(_("~%1 left"), fmtDuration(left))
            end
            local speed = calcSpeed(item.read_pages, item.read_secs)
            if speed > 0 then
                line = line .. " · " .. T(_("%1 pp./h"), speed)
            end
        end

        local cover_h = S(opts.cover_h or 48)
        local cover
        local ok_bim, BIM = pcall(require, "bookinfomanager")
        if ok_bim and type(BIM) == "table" then
            local ok_bi, bi = pcall(BIM.getBookInfo, BIM, file, true)
            if ok_bi and bi and bi.has_cover and bi.cover_bb then
                self._stats_covers = self._stats_covers or {}
                table.insert(self._stats_covers, bi.cover_bb)
                local rounded = config and config.rounded_covers == true
                cover = FrameContainer:new{
                    bordersize = Size.border.thin, color = BLACK, padding = 0, margin = 0,
                    radius = rounded and S(5) or 0, _aire_clip_corners = rounded,
                    ImageWidget:new{
                        image = bi.cover_bb, image_disposable = false,
                        scale_factor = math.min(cover_h / bi.cover_bb:getHeight(), (cover_h * 0.75) / bi.cover_bb:getWidth()),
                    },
                }
            end
        end
        if not cover then
            -- Sin portada: el título en un recuadro, como en la Librería
            local pw, tpad = math.floor(cover_h * 2 / 3), S(3)
            local rounded = config and config.rounded_covers == true
            cover = FrameContainer:new{
                bordersize = Size.border.thin, color = BLACK, padding = 0, margin = 0,
                radius = rounded and S(5) or 0,
                CenterContainer:new{
                    dimen = Geom:new{ w = pw, h = cover_h },
                    require("ui/widget/textboxwidget"):new{
                        text = title, face = face(false, 7), alignment = "center",
                        width = pw - 2 * tpad, height = cover_h - 2 * tpad,
                        height_adjust = true, height_overflow_show_ellipsis = true,
                    },
                },
            }
        end
        -- Ancho de la portada y del % siempre iguales: así todas las barras miden lo mismo
        local cover_w = math.max(cover:getSize().w, math.floor(cover_h * 0.75) + 2 * Size.border.thin)
        local col_w = inner_w - cover_w - S(10)
        local pct_w = TextWidget:new{
            text = ("%d %%"):format(math.floor(math.max(0, math.min(1, pf)) * 100 + 0.5)),
            face = face(true, 11), fgcolor = GRAY_TEXT, padding = 0,
        }
        local pct_probe = TextWidget:new{ text = "100 %", face = face(true, 11), padding = 0 }
        local pct_box = Geom:new{ w = pct_probe:getSize().w, h = pct_probe:getSize().h }
        pct_probe:free()
        local bar_w = math.max(S(40), col_w - pct_box.w - S(8))
        local prog_row = HorizontalGroup:new{
            align = "center",
            ProgressWidget:new{
                width = bar_w, height = S(6), percentage = math.max(0, math.min(1, pf)),
                fillcolor = Blitbuffer.COLOR_DARK_GRAY, bgcolor = Blitbuffer.COLOR_GRAY_D, bordersize = 0,
                radius = S(3), margin_h = 0, margin_v = 0,
            },
            HorizontalSpan:new{ width = S(8) },
            RightContainer:new{ dimen = pct_box, pct_w },
        }
        local col = VerticalGroup:new{
            align = "left",
            TextWidget:new{ text = title, face = face(true, 14), fgcolor = BLACK, max_width = col_w, padding = 0 },
            VerticalSpan:new{ width = S(2) },
            TextWidget:new{ text = line, face = face(false, 12), fgcolor = GRAY_TEXT, max_width = col_w, padding = 0 },
            VerticalSpan:new{ width = S(6) },
            prog_row,
        }
        local row = HorizontalGroup:new{
            align = "center",
            LeftContainer:new{ dimen = Geom:new{ w = cover_w, h = cover:getSize().h }, cover },
            HorizontalSpan:new{ width = S(10) },
            col,
        }
        table.insert(body_vg, LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = row:getSize().h }, row })

        local book_card = card(body_vg, w, { padding = pad })
        local on_tap = opts.on_tap or function() filemanagerutil.openFile(self.ui, file) end
        return tappable(book_card, on_tap)
    end

    function Aire:buildStatsView()
        freeStatsCovers(self)
        StatsData.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local st = loadStats()
        countFinishedYear(self, st)
        local in_prog = loadInProgressBooks()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local side = S(ctx.SIDE_PAD)
        local w = sw - 2 * side

        local daily_goal = tonumber(config.stats_goal_daily_min) or 0
        local yearly_goal = tonumber(config.stats_goal_yearly_books) or 0

        local content = self:buildScreenTop(w, {
            title = _("Stats"),
            menu_text = _("Goals"),
            on_menu = function() self:openGoalsMenu() end,
        })
        local sub_txt, sub_delta
        if st.ok then
            sub_txt = T(_("This month · %1 · %2 pp."), fmtDuration(st.month_secs), st.month_pages)
            sub_delta = deltaText(st.month_delta_pct, "month")
        else
            sub_txt = _("Activity summary")
        end
        -- Subtítulo común (ui/screen.lua); al tocarlo, el calendario
        local sub_row = subtitleWithDelta(w, sub_txt, sub_delta)
        table.insert(content, tappable(sub_row, function() self:showCalendarView() end, nil, { h = 0, v = S(6) }))
        table.insert(content, VerticalSpan:new{ width = S(10) })

        if not st.ok then
            table.insert(content, TextWidget:new{
                text = _("No data: enable the Statistics plugin and read a bit"),
                face = face(false, 14), fgcolor = GRAY_TEXT, max_width = w, padding = 0,
            })
            table.insert(content, VerticalSpan:new{ width = S(10) })
        end
        content:resetLayout()
        local header_h = content:getSize().h

        local dock = self:buildNavBar(w)
        local dock_area = package.loaded.aire_screen.dockReserve(dock)
        local avail_h = sh - dock_area - header_h - S(8)
        local card_gap = S(10)

        -- 1. BENTO ASIMÉTRICO (sin iconos): Racha grande a la izquierda | Hoy + Libros terminados a la derecha
        local left_w = math.floor((w - card_gap) / 2)
        local right_w = w - left_w - card_gap
        local today_prog = daily_goal > 0 and (st.today_secs / (daily_goal * 60)) or nil
        local today_sub = T(_("%1 pp."), st.today_pages)
        local year_big = yearly_goal > 0
            and ("%d / %d"):format(st.finished_year, yearly_goal)
            or tostring(st.finished_year)
        local year_prog = yearly_goal > 0 and (st.finished_year / yearly_goal) or nil

        local today_card = tappable(
            bentoSmallCard(right_w, _("Today"), fmtDuration(st.today_secs), today_sub, today_prog),
            function() self:showCalendarView() end,
            function() self:editDailyGoal() end
        )
        local year_card = tappable(
            bentoSmallCard(right_w, _("Finished books"), year_big, st.year, year_prog),
            function() if self.showGridView then self:showGridView("finished") end end,
            function() self:editYearlyGoal() end
        )
        local right_col = VerticalGroup:new{
            align = "left",
            today_card,
            VerticalSpan:new{ width = card_gap },
            year_card,
        }
        local bento_h = right_col:getSize().h
        local streak_sub = (st.best_streak and st.best_streak > 0)
            and T(_("max %1"), st.best_streak)
            or _("in a row")
        local streak_card = tappable(
            bentoStreakCard(left_w, bento_h, _("Streak"), T(N_("%1 day", "%1 days", st.streak), st.streak), streak_sub),
            function() self:showCalendarView() end
        )
        local bento_block = HorizontalGroup:new{
            align = "top",
            streak_card,
            HorizontalSpan:new{ width = card_gap },
            right_col,
        }

        -- 3. LIBROS EMPEZADOS (título dentro de la tarjeta; tocar abre la lista de todos los empezados)
        local lead_book = in_prog[1] or st.current
        local ok_cur, started_block = pcall(self.buildBookStatCard, self, w, lead_book, {
            header_title = _("STARTED BOOKS"),
            count = #in_prog,
            cover_h = 46,
            on_tap = function() self:showInProgressView() end,
        })
        if not ok_cur then
            logger.warn("Aire/Stats: error en Empezados:", started_block)
            started_block = nil
        end

        -- 4. RECAPS EN 1 SOLA FILA (Mensual | Anual | Todo el tiempo)
        local rw = math.floor((w - 2 * card_gap) / 3)
        local rw3 = w - 2 * (rw + card_gap)
        local now_m = tonumber(os.date("%m"))
        local month_sub = st.ok and fmtDuration(st.month_secs) or MONTHS[now_m]
        local year_sub_recap = st.ok and fmtDuration(st.year_secs) or st.year
        local all_sub = st.ok and fmtDuration(st.all_secs or 0) or _("All time")
        local function buildRecapsBlock(extra_h)
            return HorizontalGroup:new{
                align = "top",
                tappable(recapMiniCard(rw, _("Monthly"), month_sub, extra_h), function() self:showRecapView("month") end),
                HorizontalSpan:new{ width = card_gap },
                tappable(recapMiniCard(rw, _("Annual"), year_sub_recap, extra_h), function() self:showRecapView("year") end),
                HorizontalSpan:new{ width = card_gap },
                tappable(recapMiniCard(rw3, _("All time"), all_sub, extra_h), function() self:showRecapView("all") end),
            }
        end
        local recaps_block = buildRecapsBlock(0)

        -- 2. TARJETA ÚLTIMOS 7 DÍAS: altura dinámica del gráfico; el sobrante se reparte a los Recaps
        local hpad = S(10)
        local h_inner = w - 2 * (hpad + Size.border.thin)
        local ref_secs, ref_label
        if daily_goal > 0 then
            ref_secs = daily_goal * 60
            ref_label = T(_("goal %1"), T(_("%1/day"), fmtDuration(ref_secs)))
        elseif st.week_total > 0 then
            ref_secs = math.floor(st.week_total / 7)
            ref_label = T(_("avg %1"), T(_("%1/day"), fmtDuration(ref_secs)))
        end
        -- Total y, a su lado, la referencia de la línea discontinua del gráfico (en
        -- el gráfico tapaba las barras)
        local hero_total = TextWidget:new{ text = fmtDuration(st.week_total), face = face(true, 19), fgcolor = BLACK, padding = 0 }
        local hero_row = HorizontalGroup:new{ align = "top", hero_total }
        if ref_label then
            table.insert(hero_row, HorizontalSpan:new{ width = S(8) })
            table.insert(hero_row, TextWidget:new{
                text = ref_label, face = face(false, 12), fgcolor = GRAY_TEXT, padding = 0,
                forced_height = hero_total:getSize().h, forced_baseline = hero_total:getBaseline(),
            })
        end
        -- La comparación, a la derecha del total o, si no cabe, en la fila del título
        local week_lbl = sectionLabel(_("LAST 7 DAYS"))
        local delta_txt = deltaText(st.week_delta_pct, "week")
        if delta_txt then
            local delta_w = TextWidget:new{ text = delta_txt, face = face(false, 12), fgcolor = GRAY_TEXT, padding = 0,
                forced_height = hero_total:getSize().h, forced_baseline = hero_total:getBaseline() }
            local free_w = h_inner - hero_row:getSize().w - delta_w:getSize().w
            if free_w >= S(12) then
                table.insert(hero_row, HorizontalSpan:new{ width = free_w })
                table.insert(hero_row, delta_w)
                hero_row:resetLayout()
            else
                delta_w:free()
                week_lbl = sectionRow(h_inner, _("LAST 7 DAYS"), TextWidget:new{ text = delta_txt, face = face(false, 12),
                    fgcolor = GRAY_TEXT, padding = 0, max_width = math.floor(h_inner * 0.6) })
            end
        end
        local hero_head = VerticalGroup:new{
            align = "left",
            week_lbl,
            VerticalSpan:new{ width = S(2) },
            hero_row,
        }
        local other_h = bento_block:getSize().h + recaps_block:getSize().h + card_gap
        if started_block then other_h = other_h + started_block:getSize().h + card_gap end
        local week_chrome_h = 2 * (hpad + Size.border.thin) + hero_head:getSize().h + S(6) + card_gap
        local free_for_bars = avail_h - other_h - week_chrome_h
        local min_bars_h = S(58)
        local fits_one_page = free_for_bars >= min_bars_h
        local bars_h = fits_one_page and math.min(S(112), free_for_bars) or S(82)
        if not fits_one_page then
            -- Horizontal: racha y últimos 7 días en la misma página, si caben
            local with_bento = avail_h - S(32) - S(8) - bento_block:getSize().h - week_chrome_h
            if with_bento >= S(48) then bars_h = math.min(bars_h, with_bento) end
        end
        if fits_one_page and free_for_bars > bars_h then
            local extra_recap = math.min(S(44), free_for_bars - bars_h)
            if extra_recap >= S(4) then
                if recaps_block and recaps_block.free then recaps_block:free() end
                recaps_block = buildRecapsBlock(extra_recap)
            end
        end

        local hero_body = VerticalGroup:new{
            align = "left",
            hero_head,
            VerticalSpan:new{ width = S(6) },
            WeekBars:new{
                width = h_inner, height = bars_h, days = st.week,
                avg_secs = ref_secs,
            },
        }
        local week_block = tappable(card(hero_body, w, { padding = hpad }), function() self:showCalendarView() end)

        -- Lista ordenada de bloques
        local blocks = { bento_block, week_block }
        if started_block then table.insert(blocks, started_block) end
        table.insert(blocks, recaps_block)

        if fits_one_page then
            self._stats_page = 1
            for i, blk in ipairs(blocks) do
                if i > 1 then table.insert(content, VerticalSpan:new{ width = card_gap }) end
                table.insert(content, blk)
            end
            content:resetLayout()
            return package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
        end

        -- Respaldo para pantallas pequeñas / modo horizontal: paginación automática sin pisar el dock
        local pager_h = S(32)
        local page_budget = math.max(S(120), avail_h - pager_h - S(8))
        local pages = { {} }
        local cur_h = 0
        for _i, blk in ipairs(blocks) do
            local bh = blk:getSize().h
            local cur_p = pages[#pages]
            local add_h = (#cur_p > 0 and card_gap or 0) + bh
            if #cur_p > 0 and cur_h + add_h > page_budget then
                table.insert(pages, { blk })
                cur_h = bh
            else
                table.insert(cur_p, blk)
                cur_h = cur_h + add_h
            end
        end
        local npages = #pages
        local page = math.max(1, math.min(npages, self._stats_page or 1))
        self._stats_page = page
        for p_idx, p_blks in ipairs(pages) do
            if p_idx ~= page then
                for _i, blk in ipairs(p_blks) do
                    if blk and blk.free then blk:free() end
                end
            end
        end
        for i, blk in ipairs(pages[page]) do
            if i > 1 then table.insert(content, VerticalSpan:new{ width = card_gap }) end
            table.insert(content, blk)
        end
        if npages > 1 then
            -- El paginador, siempre abajo (sobre el dock), haya lo que haya encima
            local shown_h = 0
            for i, blk in ipairs(pages[page]) do shown_h = shown_h + (i > 1 and card_gap or 0) + blk:getSize().h end
            table.insert(content, VerticalSpan:new{ width = math.max(S(8), avail_h - pager_h - shown_h) })
            table.insert(content, tappable(package.loaded.aire_screen.Pager:new{ width = w, height = pager_h, page = page, pages = npages }, function()
                self._stats_page = page % npages + 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end, nil, { h = S(12), v = S(8) }))
        end
        content:resetLayout()
        local body = package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
        local ic = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }, body }
        ic.ges_events = { AireSwipe = { GestureRange:new{ ges = "swipe", range = function() return ic.dimen end } } }
        ic.onAireSwipe = function(_self, _args, ges)
            local dir = ges and ges.direction
            if dir == "west" and page < npages then
                self._stats_page = page + 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
                return true
            elseif dir == "east" and page > 1 then
                self._stats_page = page - 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
                return true
            end
            return false
        end
        return ic
    end

    -- Para los widgets de Inicio: hoy, racha, terminados del año…
    function Aire:getStartedBooks()
        return loadInProgressBooks(true)
    end

    function Aire:getCurrentMonthStats()
        StatsData.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local now = os.date("*t")
        return StatsData.loadMonth(now.year, now.month), MONTHS[now.month]
    end

    function Aire:getQuickStats()
        StatsData.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local ok, st = pcall(loadStats)
        if ok then
            countFinishedYear(self, st)
            return st
        end
        logger.warn("Aire/Stats: error en los datos rápidos:", st)
        return nil
    end

    function Aire:showStatsView()
        if not self._restoring_back and self.clearBackStack then self:clearBackStack() end
        if self.closeGridViews then self:closeGridViews(true) end
        config.mode = "library"
        saveConfig()
        self.view = "stats"
        self:apply()
        UIManager:setDirty(self.ui, "flashui")
    end

    function Aire:buildInProgressView()
        freeStatsCovers(self)
        local list = loadInProgressBooks()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local side = S(ctx.SIDE_PAD)
        local w = sw - 2 * side

        local content = self:buildScreenTop(w, {
            title = _("Started books"),
            on_back = function() self:goBack(function() self:showStatsView() end) end,
        })
        table.insert(content, (package.loaded.aire_screen.subtitle(w,
            T(N_("%1 started book", "%1 started books", #list), #list))))
        table.insert(content, VerticalSpan:new{ width = S(12) })

        local dock = self:buildNavBar(w)
        local dock_area = package.loaded.aire_screen.dockReserve(dock)
        local gap = S(10)

        if #list == 0 then
            table.insert(content, TextWidget:new{
                text = _("No book in progress"),
                face = face(false, 14), fgcolor = GRAY_TEXT, max_width = w, padding = 0,
            })
        else
            -- Paginación sencilla según los que quepan encima del dock
            local per_page = math.max(1, math.floor((sh - dock_area - content:getSize().h - S(36)) / S(92)))
            local pages = math.max(1, math.ceil(#list / per_page))
            local page = math.max(1, math.min(pages, self._inprog_page or 1))
            self._inprog_page = page
            local first = (page - 1) * per_page + 1
            local last = math.min(#list, first + per_page - 1)
            for i = first, last do
                if i > first then table.insert(content, VerticalSpan:new{ width = gap }) end
                local ok_c, book_card = pcall(self.buildBookStatCard, self, w, list[i], { cover_h = 56 })
                if ok_c then table.insert(content, book_card) end
            end
            if pages > 1 then
                -- (el paginador, siempre abajo, sobre el dock)
                content:resetLayout()
                table.insert(content, VerticalSpan:new{ width = math.max(S(4), sh - dock_area - S(32) - content:getSize().h) })
                table.insert(content, tappable(package.loaded.aire_screen.Pager:new{ width = w, height = S(32), page = page, pages = pages }, function()
                    self._inprog_page = page % pages + 1
                    self:apply()
                    UIManager:setDirty(self.ui, "ui")
                end, nil, { h = S(12), v = S(8) }))
            end
        end
        content:resetLayout()
        return package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
    end

    function Aire:showInProgressView(saved_state)
        if self.pushBack then self:pushBack("in_progress") end
        if self.closeGridViews then self:closeGridViews(true) end
        self._inprog_page = (saved_state and saved_state.page) or 1
        config.mode = "library"
        saveConfig()
        self.view = "in_progress"
        self:apply()
        UIManager:setDirty(self.ui, "flashui")
    end

    function Aire:isStatsView(view)
        return view == "stats" or view == "in_progress" or view == "calendar" or view == "recap" or view == "habits"
    end

    function Aire:closeStatsView()
        freeStatsCovers(self)
    end
end
