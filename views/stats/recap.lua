--[[
    aire.koplugin/views/stats/recap.lua
    Resumen mensual, anual y de todo el tiempo, y Géneros y hábitos, que usa sus
    mismas tarjetas.
      Pág. 1: casillas, ritmo, hitos y más leídos
      Pág. 2: géneros, cuándo lees y días de la semana
    Lo carga views/stats/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local N_ = _.ngettext
local C_ = _.pgettext
local T = require("ffi/util").template
local Screen = require("device").screen
local BLACK = Blitbuffer.COLOR_BLACK
local WHITE = Blitbuffer.COLOR_WHITE
local GRAY_TEXT = Blitbuffer.COLOR_DARK_GRAY

return function(Aire, ctx, Data, Charts, Parts)
    local S, face, tappable, config, saveConfig = ctx.S, ctx.face, ctx.tappable, ctx.config, ctx.saveConfig
    local fmtDuration, calcSpeed, MONTHS, WEEKDAYS_LONG, loadRecap = Data.fmtDuration, Data.calcSpeed, Data.MONTHS, Data.WEEKDAYS_LONG, Data.loadRecap
    local HorizontalBars, WeekdayBars, RecapBars = Charts.HorizontalBars, Charts.WeekdayBars, Charts.RecapBars
    local card, sectionLabel, sectionRow, deltaText, subtitleWithDelta, freeStatsCovers = Parts.card, Parts.sectionLabel, Parts.sectionRow, Parts.deltaText, Parts.subtitleWithDelta, Parts.freeStatsCovers

    local function slotLabel(id)
        if id == "morning" then return C_("aire", "Morning")
        elseif id == "afternoon" then return C_("aire", "Afternoon")
        elseif id == "evening" then return C_("aire", "Evening")
        elseif id == "night" then return C_("aire", "Night") end
        return ""
    end

    local function recapKpiTile(w, title, big, sub)
        local pad = S(9)
        local inner_w = w - 2 * Size.border.thin
        local content_w = inner_w - 2 * pad
        local vg = VerticalGroup:new{
            align = "center",
            TextWidget:new{ text = title, face = face(true, 11), fgcolor = GRAY_TEXT, max_width = content_w, padding = 0 },
            VerticalSpan:new{ width = S(3) },
            TextWidget:new{ text = big, face = face(true, 17), fgcolor = BLACK, max_width = content_w, padding = 0 },
            VerticalSpan:new{ width = S(2) },
            TextWidget:new{ text = sub, face = face(false, 11), fgcolor = GRAY_TEXT, max_width = content_w, padding = 0 },
        }
        local h = vg:getSize().h + 2 * pad
        return card(CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = h }, vg }, w, { padding = 0, height = h + 2 * Size.border.thin })
    end

    -- Tarjeta individual de hito: etiqueta izq, dato dcha, valor principal en negrita debajo (2 líneas compactas)
    local function hitCard(cw, label, main_val, sub_val)
        local pad = S(9)
        local inner_w = cw - 2 * (pad + Size.border.thin)
        local sub_w = (sub_val and sub_val ~= "")
            and TextWidget:new{ text = sub_val, face = face(false, 11), fgcolor = GRAY_TEXT, padding = 0 }
            or nil
        local lbl_max = math.max(S(30), inner_w - (sub_w and (sub_w:getSize().w + S(6)) or 0))
        local lbl_w = TextWidget:new{ text = label, face = face(true, 11), fgcolor = GRAY_TEXT, max_width = lbl_max, padding = 0 }
        local head
        if sub_w then
            local hh = math.max(lbl_w:getSize().h, sub_w:getSize().h)
            head = package.loaded.aire_ui.sides(inner_w, hh, lbl_w, sub_w)
        else
            head = lbl_w
        end
        local vg = VerticalGroup:new{
            align = "left",
            head,
            VerticalSpan:new{ width = S(3) },
            TextWidget:new{ text = main_val, face = face(true, 15), fgcolor = BLACK, max_width = inner_w, padding = 0 },
        }
        return card(LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = vg:getSize().h }, vg }, cw, { padding = pad })
    end

    local function buildTopBooksCard(w, books, max_shown)
        if not books or #books == 0 or max_shown <= 0 then return nil end
        local mpad = S(9)
        local m_inner = w - 2 * (mpad + Size.border.thin)
        local mvg = VerticalGroup:new{
            align = "left",
            sectionLabel(_("MOST READ BOOKS")),
            VerticalSpan:new{ width = S(4) },
        }
        local shown = math.min(max_shown, #books)
        for i = 1, shown do
            local b = books[i]
            local val_w = TextWidget:new{ text = fmtDuration(b.secs), face = face(false, 12), fgcolor = GRAY_TEXT, padding = 0 }
            local key_max = math.max(S(60), m_inner - val_w:getSize().w - S(10))
            local key_w = TextWidget:new{
                text = ("%d. %s"):format(i, b.title), face = face(false, 13), fgcolor = BLACK,
                max_width = key_max, padding = 0,
            }
            local rh = math.max(key_w:getSize().h, val_w:getSize().h)
            if i > 1 then table.insert(mvg, VerticalSpan:new{ width = S(4) }) end
            table.insert(mvg, package.loaded.aire_ui.sides(m_inner, rh, key_w, val_w))
        end
        return card(LeftContainer:new{ dimen = Geom:new{ w = m_inner, h = mvg:getSize().h }, mvg }, w, { padding = mpad })
    end

    local function appendRecapPage1(self, content, w, recap, mode, avail_bottom)
        local card_gap = S(10)
        local tw = math.floor((w - 2 * card_gap) / 3)
        local avg_secs = recap.avg_secs or (recap.read_days > 0 and math.floor(recap.total_secs / recap.read_days) or 0)
        local speed = recap.speed or calcSpeed(recap.total_pages, recap.total_secs)
        local pages_sub = speed > 0 and T(_("%1 pp./h"), speed) or _("pages read")
        local fin_n = #recap.finished_books
        local kpi_row = HorizontalGroup:new{
            align = "top",
            recapKpiTile(tw, _("Time read"), fmtDuration(recap.total_secs), T(_("%1/day"), fmtDuration(avg_secs))),
            HorizontalSpan:new{ width = card_gap },
            recapKpiTile(tw, _("Pages"), tostring(recap.total_pages), pages_sub),
            HorizontalSpan:new{ width = card_gap },
            tappable(recapKpiTile(w - 2 * (tw + card_gap), C_("aire", "Finished (books)"), tostring(fin_n),
                N_("book", "books", fin_n)),
                function()
                    if self.showGridView then
                        self:showGridView("finished", { period = { mode = mode, year = recap.year, month = recap.month } })
                    end
                end),
        }

        -- Hitos en tarjetas individuales (2x2 en todos los modos)
        local hits = {}
        if mode == "all" and recap.best_year then
            table.insert(hits, { _("Best year"), tostring(recap.best_year.year), fmtDuration(recap.best_year.secs) })
        elseif mode == "year" and recap.best_month then
            table.insert(hits, { _("Best month"), MONTHS[recap.best_month.month] or "", fmtDuration(recap.best_month.secs) })
        elseif mode == "month" and recap.best_week then
            local bw = recap.best_week
            local bw_lbl = bw.start_day == bw.end_day
                and T(_("Day %1"), bw.start_day)
                or T(_("Days %1–%2"), bw.start_day, bw.end_day)
            table.insert(hits, { _("Best week"), bw_lbl, fmtDuration(bw.secs) })
        end
        if recap.best_day and recap.best_day.day then
            local bd_lbl
            if mode == "month" then
                bd_lbl = T(_("Day %1"), recap.best_day.day)
            elseif mode == "all" and recap.best_day.year then
                bd_lbl = package.loaded.aire_ui.shortDate(os.time{ year = recap.best_day.year, month = recap.best_day.month, day = recap.best_day.day, hour = 12 })
            else
                bd_lbl = package.loaded.aire_ui.shortDate(os.time{ year = recap.year, month = recap.best_day.month, day = recap.best_day.day, hour = 12 }, true)
            end
            table.insert(hits, { _("Best day"), bd_lbl, fmtDuration(recap.best_day.secs) })
        end
        if recap.best_streak and recap.best_streak > 0 then
            table.insert(hits, { _("Best streak"), T(N_("%1 day", "%1 days", recap.best_streak), recap.best_streak), _("in a row") })
        end
        if recap.top_author then
            table.insert(hits, { _("Top author"), recap.top_author.name, fmtDuration(recap.top_author.secs) })
        end

        local hits_vg = VerticalGroup:new{ align = "left" }
        local hw = math.floor((w - card_gap) / 2)
        local hw2 = w - hw - card_gap
        local idx = 1
        while idx <= #hits do
            if idx > 1 then table.insert(hits_vg, VerticalSpan:new{ width = card_gap }) end
            if idx == #hits then
                local h1 = hits[idx]
                table.insert(hits_vg, hitCard(w, h1[1], h1[2], h1[3]))
                idx = idx + 1
            else
                local h1, h2 = hits[idx], hits[idx + 1]
                table.insert(hits_vg, HorizontalGroup:new{
                    align = "top",
                    hitCard(hw, h1[1], h1[2], h1[3]),
                    HorizontalSpan:new{ width = card_gap },
                    hitCard(hw2, h2[1], h2[2], h2[3]),
                })
                idx = idx + 2
            end
        end

        -- Tarjeta de ritmo + Tarjeta "Más leídos": garantizamos que TODO quepa encima del paginador y dock
        local rpad = S(9)
        local r_inner = w - 2 * (rpad + Size.border.thin)
        local rhythm_lbl
        if mode == "month" then
            rhythm_lbl = _("DAILY RHYTHM")
        elseif mode == "year" then
            rhythm_lbl = _("MONTHLY RHYTHM")
        else
            rhythm_lbl = _("ANNUAL RHYTHM")
        end
        local rl_w = sectionLabel(rhythm_lbl)
        content:resetLayout()
        local base_h = content:getSize().h + kpi_row:getSize().h + card_gap
        if #hits > 0 then base_h = base_h + hits_vg:getSize().h + card_gap end
        local r_chrome = 2 * (rpad + Size.border.thin) + rl_w:getSize().h + S(6)

        -- Probar 3 libros, luego 2, luego 1 en "Más leídos" para no pisar jamás el paginador
        local top_card = nil
        local free_bars = avail_bottom - base_h - r_chrome
        if #recap.top_books > 0 then
            for try_n = math.min(3, #recap.top_books), 1, -1 do
                local cand = buildTopBooksCard(w, recap.top_books, try_n)
                local rem = avail_bottom - (base_h + cand:getSize().h + card_gap) - r_chrome
                if rem >= S(46) or try_n == 1 then
                    top_card = cand
                    free_bars = rem
                    break
                else
                    if cand and cand.free then cand:free() end
                end
            end
        end
        local bars_h = math.max(S(42), math.min(S(82), free_bars))
        local rvg = VerticalGroup:new{
            align = "left",
            rl_w,
            VerticalSpan:new{ width = S(6) },
            RecapBars:new{ width = r_inner, height = bars_h, bars = recap.bars },
        }
        local rhythm_card = card(LeftContainer:new{ dimen = Geom:new{ w = r_inner, h = rvg:getSize().h }, rvg }, w, { padding = rpad })

        table.insert(content, kpi_row)
        table.insert(content, VerticalSpan:new{ width = card_gap })
        table.insert(content, rhythm_card)
        if #hits > 0 then
            table.insert(content, VerticalSpan:new{ width = card_gap })
            table.insert(content, hits_vg)
        end
        if top_card then
            table.insert(content, VerticalSpan:new{ width = card_gap })
            table.insert(content, top_card)
        end
    end

    -- Géneros, franjas y días de la semana (Resumen, 2.ª página, y Géneros y hábitos)
    local function appendHabitCards(content, w, recap, avail_bottom)
        local card_gap = S(10)
        local pad = S(10)
        local inner_w = w - 2 * (pad + Size.border.thin)

        -- 1. Tarjeta Géneros más leídos (Top 5 normalizados en el idioma de KOReader)
        local g_vg = VerticalGroup:new{
            align = "left",
            sectionLabel(_("MOST READ GENRES")),
            VerticalSpan:new{ width = S(8) },
        }
        if recap.top_genres and #recap.top_genres > 0 then
            local max_secs = recap.top_genres[1].secs or 1
            local items = {}
            for _i, g in ipairs(recap.top_genres) do
                local books_txt = T(N_("%1 book", "%1 books", g.books), g.books)
                table.insert(items, {
                    label = g.label,
                    detail = ("%d %% · %s · %s"):format(g.pct, fmtDuration(g.secs), books_txt),
                    ratio = max_secs > 0 and (g.secs / max_secs) or 0,
                })
            end
            table.insert(g_vg, HorizontalBars:new{ width = inner_w, items = items, compact = true })
        else
            table.insert(g_vg, TextWidget:new{
                text = _("No genre metadata yet"),
                face = face(false, 13), fgcolor = GRAY_TEXT, max_width = inner_w, padding = 0,
            })
        end
        local genres_card = card(LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = g_vg:getSize().h }, g_vg }, w, { padding = pad })

        -- En horizontal, Cuándo lees y Días de la semana van una al lado de la otra
        local side_by_side = Screen:getWidth() > Screen:getHeight()
        local card_w = side_by_side and math.floor((w - card_gap) / 2) or w
        inner_w = card_w - 2 * (pad + Size.border.thin)

        -- 2. Tarjeta Cuándo lees (cabecera + 4 franjas horarias dentro de tarjeta)
        local fav_slot_w = nil
        if recap.fav_slot and recap.time_slots then
            for _i, s in ipairs(recap.time_slots) do
                if s.id == recap.fav_slot and s.pct > 0 then
                    fav_slot_w = TextWidget:new{
                        text = ("%s (%d %%)"):format(slotLabel(s.id), s.pct),
                        face = face(true, 12), fgcolor = BLACK, padding = 0,
                    }
                    break
                end
            end
        end
        local slots_vg = VerticalGroup:new{
            align = "left",
            sectionRow(inner_w, _("WHEN YOU READ"), fav_slot_w),
            VerticalSpan:new{ width = S(8) },
        }
        local slot_boxes = {}
        if recap.time_slots and #recap.time_slots == 4 then
            local sgap = S(6)
            local sw_card = math.floor((inner_w - 3 * sgap) / 4)
            local srow = HorizontalGroup:new{ align = "top" }
            for i, s in ipairs(recap.time_slots) do
                if i > 1 then table.insert(srow, HorizontalSpan:new{ width = sgap }) end
                local cw = (i == 4) and (inner_w - 3 * (sw_card + sgap)) or sw_card
                local active = (s.id == recap.fav_slot and s.secs > 0)
                local spad = S(6)
                local s_inner = cw - 2 * Size.border.thin
                local vg = VerticalGroup:new{
                    align = "center",
                    TextWidget:new{
                        text = ("%d %%"):format(s.pct),
                        face = face(true, 14), fgcolor = active and WHITE or BLACK,
                        max_width = s_inner - 2 * spad, padding = 0,
                    },
                    VerticalSpan:new{ width = S(2) },
                    TextWidget:new{
                        text = slotLabel(s.id),
                        face = face(false, 10), fgcolor = active and WHITE or GRAY_TEXT,
                        max_width = s_inner - 2 * spad, padding = 0,
                    },
                }
                local h = vg:getSize().h + 2 * spad
                table.insert(slot_boxes, FrameContainer:new{
                    bordersize = Size.border.thin,
                    color = BLACK,
                    background = active and BLACK or WHITE,
                    radius = S(8),
                    padding = 0,
                    width = cw,
                    height = h + 2 * Size.border.thin,
                    CenterContainer:new{ dimen = Geom:new{ w = s_inner, h = h }, vg },
                })
                table.insert(srow, slot_boxes[i])
            end
            table.insert(slots_vg, srow)
        end
        -- 3. Tarjeta Días de la semana (altura dinámica para no pisar jamás el paginador)
        local fav_wd_w = nil
        if recap.fav_weekday and recap.weekdays and recap.weekdays[recap.fav_weekday] and recap.weekdays[recap.fav_weekday].secs > 0 then
            local lua_wday = (recap.fav_weekday % 7) + 1
            local wd_name = WEEKDAYS_LONG[lua_wday] or ""
            fav_wd_w = TextWidget:new{
                text = ("%s (%d %%)"):format(wd_name, recap.weekdays[recap.fav_weekday].pct),
                face = face(true, 12), fgcolor = BLACK, padding = 0,
            }
        end
        local wd_head = sectionRow(inner_w, _("DAYS OF THE WEEK"), fav_wd_w)
        content:resetLayout()
        local slots_h = slots_vg:getSize().h
        local used_p2 = content:getSize().h + genres_card:getSize().h + card_gap
        if not side_by_side then used_p2 = used_p2 + slots_h + 2 * (pad + Size.border.thin) + card_gap end
        local wd_chrome = 2 * (pad + Size.border.thin) + wd_head:getSize().h + S(8)
        local wd_h = math.max(S(54), math.min(S(88), avail_bottom - used_p2 - wd_chrome))
        local wd_vg = VerticalGroup:new{
            align = "left",
            wd_head,
            VerticalSpan:new{ width = S(8) },
        }
        if recap.weekdays and #recap.weekdays == 7 then
            table.insert(wd_vg, WeekdayBars:new{
                width = inner_w, height = wd_h, days = recap.weekdays, fav = recap.fav_weekday,
            })
        end
        local wd_inner_h = wd_vg:getSize().h
        if side_by_side then -- (las dos, igual de altas: crecen las franjas)
            local extra = math.max(0, wd_inner_h - slots_h)
            for _i, box in ipairs(slot_boxes) do
                box.height = box.height + extra
                box[1].dimen.h = box[1].dimen.h + extra
            end
            for _i, group in ipairs(slots_vg) do
                if group.resetLayout then group:resetLayout() end
            end
            slots_vg:resetLayout()
            slots_h = slots_vg:getSize().h
            wd_inner_h = math.max(slots_h, wd_inner_h)
        end
        local function habitCard(vg, inner_h)
            return card(LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = inner_h }, vg }, card_w, { padding = pad })
        end
        local slots_card, wd_card = habitCard(slots_vg, slots_h), habitCard(wd_vg, wd_inner_h)

        table.insert(content, genres_card)
        table.insert(content, VerticalSpan:new{ width = card_gap })
        if side_by_side then
            table.insert(content, HorizontalGroup:new{
                align = "top", slots_card, HorizontalSpan:new{ width = w - 2 * card_w }, wd_card,
            })
        else
            table.insert(content, slots_card)
            table.insert(content, VerticalSpan:new{ width = card_gap })
            table.insert(content, wd_card)
        end
    end

    function Aire:buildRecapView()
        freeStatsCovers(self)
        local now = os.date("*t")
        self._recap = self._recap or { mode = "month", year = now.year, month = now.month, page = 1 }
        local R = self._recap
        local mode = (R.mode == "year" or R.mode == "all") and R.mode or "month"
        local rpage, npages = (R.page == 2) and 2 or 1, 2
        Data.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local side = S(ctx.SIDE_PAD)
        local w = sw - 2 * side
        local recap = loadRecap(self, mode, R.year, R.month)

        local content = self:buildScreenTop(w, {
            title = _("Recap"),
            on_back = function() self:goBack(function() self:showStatsView() end) end,
            menu_icon = "aire.widget.camera",
            on_menu = function()
                UIManager:nextTick(function()
                    local sc = self.ui and self.ui.screenshot
                    if not sc then
                        local Screenshoter = require("ui/widget/screenshoter")
                        sc = Screenshoter:new{ ui = self.ui }
                    end
                    if sc and sc.onScreenshot then
                        sc:onScreenshot()
                    end
                end)
            end,
        })

        -- Subtítulo común (ui/screen.lua): días leídos + comparativa vs periodo anterior
        local sub_txt, sub_delta
        if recap.total_secs == 0 and #recap.finished_books == 0 then
            sub_txt = mode == "all" and _("All time")
                or (mode == "month" and (MONTHS[R.month] .. " " .. R.year) or tostring(R.year))
        elseif mode == "all" then
            sub_txt = T(N_("%1 day reading", "%1 days reading", recap.read_days), recap.read_days)
            if recap.speed and recap.speed > 0 then
                sub_txt = sub_txt .. " · " .. T(_("%1 pp./h"), recap.speed)
            end
        else
            sub_txt = T(_("%1 of %2 days reading"), recap.read_days, recap.total_days)
            sub_delta = deltaText(recap.delta_pct, mode)
        end
        table.insert(content, subtitleWithDelta(w, sub_txt, sub_delta))
        table.insert(content, VerticalSpan:new{ width = S(10) })

        -- Selector Mensual / Anual / Todo
        local tab_gap = S(8)
        local tab_w = math.floor((w - 2 * tab_gap) / 3)
        local tab_h = S(34)
        local function modeTab(tw, label, m)
            local active = mode == m
            return tappable(FrameContainer:new{
                bordersize = Size.border.thin,
                color = BLACK,
                background = active and BLACK or WHITE,
                radius = S(8),
                padding = 0,
                width = tw,
                height = tab_h,
                CenterContainer:new{
                    dimen = Geom:new{ w = tw - 2 * Size.border.thin, h = tab_h - 2 * Size.border.thin },
                    TextWidget:new{
                        text = label,
                        face = face(active, 13),
                        fgcolor = active and WHITE or BLACK,
                        padding = 0,
                    },
                },
            }, function()
                if R.mode ~= m then
                    R.mode = m
                    R.page = 1
                    self:apply()
                    UIManager:setDirty(self.ui, "ui")
                end
            end)
        end
        table.insert(content, HorizontalGroup:new{
            align = "center",
            modeTab(tab_w, _("Monthly"), "month"),
            HorizontalSpan:new{ width = tab_gap },
            modeTab(tab_w, _("Annual"), "year"),
            HorizontalSpan:new{ width = tab_gap },
            modeTab(w - 2 * (tab_w + tab_gap), _("All time"), "all"),
        })
        table.insert(content, VerticalSpan:new{ width = S(8) })

        -- Navegador de periodo (‹ Noviembre 2026 › / ‹ 2026 › / Todo el tiempo centrado)
        if mode == "all" then
            table.insert(content, CenterContainer:new{
                dimen = Geom:new{ w = w, h = S(32) }, -- (como periodNav)
                TextWidget:new{ text = _("All time"), face = face(true, 16), fgcolor = BLACK, padding = 0 },
            })
        else
            local is_current = (mode == "year" and R.year == now.year)
                or (mode == "month" and R.year == now.year and R.month == now.month)
            local period_title = mode == "month" and (MONTHS[R.month] .. " " .. R.year) or tostring(R.year)
            table.insert(content, package.loaded.aire_screen.periodNav(w, period_title, {
                compact = true, no_next = is_current,
                on_prev = function() self:recapStep(-1) end,
                on_next = function() self:recapStep(1) end,
            }))
        end
        table.insert(content, VerticalSpan:new{ width = S(8) })

        local dock = self:buildNavBar(w)
        local dock_area = package.loaded.aire_screen.dockReserve(dock)
        local pager_h = S(26)
        local has_data = not (recap.total_secs == 0 and #recap.finished_books == 0)

        if not has_data then
            table.insert(content, VerticalSpan:new{ width = S(24) })
            table.insert(content, CenterContainer:new{
                dimen = Geom:new{ w = w, h = S(40) },
                TextWidget:new{
                    text = _("No reading activity in this period"),
                    face = face(false, 14), fgcolor = GRAY_TEXT, max_width = w, padding = 0,
                },
            })
        else
            local avail_bottom = sh - dock_area - pager_h - S(10)
            if sw > sh then
                -- Horizontal: las mismas tarjetas, en las páginas que hagan falta
                local gap = S(10)
                local all = VerticalGroup:new{ align = "left" }
                appendRecapPage1(self, all, w, recap, mode, sh * 2)
                appendHabitCards(all, w, recap, sh * 2)
                content:resetLayout()
                local budget = avail_bottom - content:getSize().h
                local pages, used = { {} }, 0
                for _i, item in ipairs(all) do
                    local ch = item:getSize().h
                    if ch > gap then -- (los huecos entre tarjetas se ponen al montar la página)
                        if #pages[#pages] > 0 and used + gap + ch > budget then
                            table.insert(pages, {})
                            used = 0
                        end
                        used = used + (#pages[#pages] > 0 and gap or 0) + ch
                        table.insert(pages[#pages], item)
                    end
                end
                npages = #pages
                rpage = math.max(1, math.min(npages, tonumber(R.page) or 1))
                for p_idx, cards in ipairs(pages) do
                    for i, item in ipairs(cards) do
                        if p_idx ~= rpage then
                            if item.free then item:free() end
                        else
                            if i > 1 then table.insert(content, VerticalSpan:new{ width = gap }) end
                            table.insert(content, item)
                        end
                    end
                end
            elseif rpage == 1 then
                appendRecapPage1(self, content, w, recap, mode, avail_bottom)
            else
                appendHabitCards(content, w, recap, avail_bottom)
            end
            content:resetLayout()
            local pad_before_pager = math.max(S(6), avail_bottom - content:getSize().h)
            table.insert(content, VerticalSpan:new{ width = pad_before_pager })
            local Pager = package.loaded.aire_screen.Pager
            local dots = Pager:new{ width = w, height = pager_h, page = rpage, pages = npages }
            table.insert(content, tappable(dots, function()
                R.page = rpage % npages + 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end, nil, { h = S(12), v = S(8) }))
        end
        content:resetLayout()

        local body = package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
        local ic = InputContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh },
            body,
        }
        ic.ges_events = {
            AireSwipe = { GestureRange:new{ ges = "swipe", range = function() return ic.dimen end } },
        }
        ic.onAireSwipe = function(_self, _args, ges)
            local dir = ges and ges.direction
            if not has_data then return false end
            if dir == "west" and rpage < npages then
                R.page = rpage + 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
                return true
            elseif dir == "east" and rpage > 1 then
                R.page = rpage - 1
                self:apply()
                UIManager:setDirty(self.ui, "ui")
                return true
            end
            return false
        end
        return ic
    end

    function Aire:recapStep(delta)
        local R = self._recap
        if not R or R.mode == "all" then return end
        local now = os.date("*t")
        if R.mode == "year" then
            local y = R.year + delta
            if y > now.year then return end
            R.year = y
        else
            local y, m = R.year, R.month + delta
            if m < 1 then y, m = y - 1, 12 elseif m > 12 then y, m = y + 1, 1 end
            if y > now.year or (y == now.year and m > now.month) then return end
            R.year, R.month = y, m
        end
        self:apply()
        UIManager:setDirty(self.ui, "ui")
    end

    function Aire:showRecapView(mode, saved_state)
        if self.pushBack then self:pushBack("recap") end
        if self.closeGridViews then self:closeGridViews(true) end
        local now = os.date("*t")
        if saved_state then
            self._recap = {
                mode = (saved_state.mode == "year" or saved_state.mode == "all") and saved_state.mode or "month",
                year = saved_state.year or now.year,
                month = saved_state.month or now.month,
                page = tonumber(saved_state.page) or 1,
            }
        else
            local m = (mode == "year" or mode == "all") and mode or "month"
            self._recap = { mode = m, year = now.year, month = now.month, page = 1 }
        end
        config.mode = "library"
        saveConfig()
        self.view = "recap"
        self:apply()
        UIManager:setDirty(self.ui, "flashui")
    end

    function Aire:buildHabitsView()
        Data.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local st = Data.loadHabits()
        local sw = Screen:getWidth()
        local side = S(ctx.SIDE_PAD)
        local w = sw - 2 * side

        local content = self:buildScreenTop(w, {
            title = _("Genres & habits"),
            on_back = function() self:goBack(function() self:showStatsView() end) end,
        })
        local sub_parts = { st.year }
        if st.year_speed and st.year_speed > 0 then
            table.insert(sub_parts, T(_("%1 pp./h"), st.year_speed))
        end
        if st.best_streak and st.best_streak > 0 then
            table.insert(sub_parts, T(_("Best streak: %1"),
                T(N_("%1 day", "%1 days", st.best_streak), st.best_streak)))
        end
        table.insert(content, (package.loaded.aire_screen.subtitle(w, table.concat(sub_parts, " · "))))
        table.insert(content, VerticalSpan:new{ width = S(10) })

        -- Las mismas tarjetas que la 2.ª página del Resumen
        local dock = self:buildNavBar(w)
        local dock_area = package.loaded.aire_screen.dockReserve(dock)
        appendHabitCards(content, w, st, Screen:getHeight() - dock_area - S(8))
        content:resetLayout()
        return package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
    end

    function Aire:showHabitsView()
        if self.pushBack then self:pushBack("habits") end
        if self.closeGridViews then self:closeGridViews(true) end
        config.mode = "library"
        saveConfig()
        self.view = "habits"
        self:apply()
        UIManager:setDirty(self.ui, "flashui")
    end
end
