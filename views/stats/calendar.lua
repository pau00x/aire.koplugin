--[[
    aire.koplugin/views/stats/calendar.lua
    Calendario de lectura (se abre al tocar las barras de la semana).
    Lo carga views/stats/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local KeyValuePage = require("ui/widget/keyvaluepage")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local C_ = _.pgettext
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = require("device").screen
local GRAY_TEXT = Blitbuffer.COLOR_DARK_GRAY

return function(Aire, ctx, Data, Charts, Parts)
    local S, face, config, saveConfig = ctx.S, ctx.face, ctx.config, ctx.saveConfig
    local fmtDuration, MONTHS, WEEKDAYS_LONG, loadMonth, loadDay, deleteBookStats = Data.fmtDuration, Data.MONTHS, Data.WEEKDAYS_LONG, Data.loadMonth, Data.loadDay, Data.deleteBookStats
    local CalendarGrid = Charts.CalendarGrid
    local freeStatsCovers = Parts.freeStatsCovers

    -- Hoja para cambiar de vista; other: qué hacer si se elige la otra
    local function chooseView(current, other)
        package.loaded.aire_sheet.showChoices{
            title = _("Calendar"),
            groups = { { items = {
                { text = C_("aire", "Days"), active = current == "days", callback = current ~= "days" and other or function() end },
                { text = C_("aire", "Books"), active = current == "books", callback = current ~= "books" and other or function() end },
            } } },
        }
    end

    function Aire:buildCalendarView()
        freeStatsCovers(self)
        local now = os.date("*t")
        self._cal = self._cal or { year = now.year, month = now.month, day = now.day }
        local C = self._cal
        Data.state.FAKE = (config.demo_stats and self.getTestTools and self:getTestTools()) or nil
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local side = S(ctx.SIDE_PAD)
        local w = sw - 2 * side
        local data = loadMonth(C.year, C.month)

        local content = self:buildScreenTop(w, {
            title = _("Calendar"),
            on_back = function() self:goBack(function() self:showStatsView() end) end,
            -- (la vista Libros es del plugin de estadísticas de KOReader)
            menu_text = self.ui and self.ui.statistics and C_("aire", "Days") or nil,
            on_menu = function()
                chooseView("days", function() self:showBooksCalendar(("%04d-%02d"):format(C.year, C.month)) end)
            end,
        })
        -- Subtítulo en la fila común (ui/screen.lua)
        table.insert(content, (package.loaded.aire_screen.subtitle(w, fmtDuration(data.secs) .. " · "
            .. T(_("%1 pp."), data.pages) .. " · "
            .. T(N_("%1 day reading", "%1 days reading", data.read_days), data.read_days))))
        table.insert(content, VerticalSpan:new{ width = S(package.loaded.aire_screen.METRICS.CONTENT_GAP) })

        -- Mes con flechas (no se puede pasar del mes actual)
        local is_current = C.year == now.year and C.month == now.month
        table.insert(content, package.loaded.aire_screen.periodNav(w, MONTHS[C.month] .. " " .. C.year, {
            on_prev = function() self:calendarMonth(-1) end,
            on_next = function() self:calendarMonth(1) end, no_next = is_current,
        }))
        table.insert(content, VerticalSpan:new{ width = S(8) })

        -- Letras de los días; empieza el día elegido en los ajustes de KOReader
        local stat = self.ui and self.ui.statistics
        local first_wday = stat and stat.settings and stat.settings.calendar_start_day_of_week or 2
        table.insert(content, package.loaded.aire_screen.calendarLetters(w, first_wday))
        table.insert(content, VerticalSpan:new{ width = S(4) })

        -- Espacio: lo de arriba ya está; abajo, el dock y el detalle del día
        -- (cabecera + 3 libros como mínimo). Lo que sobra es para el calendario.
        content:resetLayout()
        -- (abierto desde un menú, sin dock: ui/screen.lua)
        local dock = not C.no_dock and self:buildNavBar(w) or nil
        local dock_area = package.loaded.aire_screen.dockReserve(dock)
        local row_h = S(package.loaded.aire_screen.LIST.ROW_H) -- (filas comunes: ui/list.lua)
        local grid_max = package.loaded.aire_screen.calendarRoom(content:getSize().h, dock, true)
        table.insert(content, CalendarGrid:new{
            width = w, max_height = grid_max,
            year = C.year, month = C.month, data = data, selected = C.day,
            first_wday = first_wday,
            on_select = function(d)
                C.day = d
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end,
            on_swipe = function(delta) self:calendarMonth(delta) end,
        })

        -- Día seleccionado: tiempo, páginas y libros que leíste
        table.insert(content, VerticalSpan:new{ width = S(16) })
        if C.day then
            local info = data.days[C.day]
            local t_day = os.time{ year = C.year, month = C.month, day = C.day, hour = 12 }
            local wday = WEEKDAYS_LONG[tonumber(os.date("%w", t_day)) + 1]
            local head = ("%s %d"):format(package.loaded.aire_pages.upper(wday), C.day)
            if info then
                head = head .. " · " .. fmtDuration(info.secs) .. " · " .. T(_("%1 pp."), info.pages)
            end
            table.insert(content, TextWidget:new{ text = head, face = face(true, 12), fgcolor = GRAY_TEXT, max_width = w, padding = 0 })
            table.insert(content, VerticalSpan:new{ width = S(8) })
            local books = info and loadDay(C.year, C.month, C.day) or {}
            if #books == 0 then
                local future_day = C.year == now.year and C.month == now.month and C.day > now.day
                table.insert(content, TextWidget:new{
                    text = future_day and _("Hasn't arrived yet") or _("You didn't read that day"),
                    face = face(false, 14), fgcolor = GRAY_TEXT, padding = 0,
                })
            end
            -- Cuántos libros caben sin llegar al dock (si sobran, "+N más")
            content:resetLayout()
            local room = sh - dock_area - content:getSize().h
            local fit = math.max(0, math.floor(room / row_h))
            local shown = math.min(#books, fit)
            if shown < #books then
                shown = math.max(0, math.min(#books, fit - 1)) -- deja sitio a "+N más"
            end
            local function showBookStatsSheet(b)
                if not b.id_book then return end
                local ButtonDialog = require("ui/widget/buttondialog")
                local dlg
                local function refreshCal()
                    self:apply()
                    UIManager:setDirty(self.ui, "ui")
                end
                local function confirmSheet(title, msg, ok_text, on_ok)
                    package.loaded.aire_sheet.showMessage(title, msg, {
                        { text = _("Cancel") },
                        { text = ok_text, primary = true, callback = on_ok },
                    }, GRAY_TEXT)
                end
                dlg = ButtonDialog:new{
                    title = b.title,
                    title_align = "left",
                    buttons = {
                        { {
                            text = _("Delete minutes from this day"),
                            callback = function()
                                UIManager:close(dlg)
                                confirmSheet(
                                    _("Delete minutes for this day?"),
                                    b.title .. " (" .. fmtDuration(b.secs) .. ")",
                                    _("Delete"),
                                    function()
                                        if deleteBookStats(b.id_book, C.year, C.month, C.day) then
                                            if self._gv and self._gv.history then self._gv.history.loaded = false end
                                            refreshCal()
                                        end
                                    end
                                )
                            end,
                        } },
                        { {
                            text = _("Delete all book stats"),
                            callback = function()
                                UIManager:close(dlg)
                                confirmSheet(
                                    _("Delete all stats?"),
                                    b.title,
                                    _("Delete"),
                                    function()
                                        if deleteBookStats(b.id_book) then
                                            if self._gv and self._gv.history then self._gv.history.loaded = false end
                                            refreshCal()
                                        end
                                    end
                                )
                            end,
                        } },
                    },
                }
                UIManager:show(dlg)
            end
            -- Filas comunes (ui/list.lua): el libro (es el elemento) y su tiempo
            local Lst = package.loaded.aire_list
            for i = 1, shown do
                local b = books[i]
                local open = b.id_book and function() showBookStatsSheet(b) end or nil
                table.insert(content, Lst.row({ key = b.title, key_main = true, value = fmtDuration(b.secs),
                    callback = open, hold_callback = open, line = i < shown or shown < #books }, w))
            end
            if shown < #books then
                -- "+N más ›": abre la lista completa del día
                local day_title = head
                table.insert(content, Lst.row({ key = T(_("+%1 more"), #books - shown), line = false, callback = function()
                    local kv_page
                    local kv = {}
                    for _i, b in ipairs(books) do
                        table.insert(kv, {
                            b.title,
                            fmtDuration(b.secs) .. " · " .. T(_("%1 pp."), b.pages),
                            callback = b.id_book and function()
                                if kv_page then UIManager:close(kv_page) end
                                showBookStatsSheet(b)
                            end or nil,
                        })
                    end
                    kv_page = KeyValuePage:new{ title = day_title, kv_pairs = kv }
                    UIManager:show(kv_page)
                end }, w))
            end
        end
        content:resetLayout()

        return package.loaded.aire_screen.root(HorizontalGroup:new{ HorizontalSpan:new{ width = side }, content }, dock)
    end

    function Aire:calendarMonth(delta)
        local C = self._cal
        if not C then return end
        local now = os.date("*t")
        local y, m = C.year, C.month + delta
        if m < 1 then y, m = y - 1, 12 elseif m > 12 then y, m = y + 1, 1 end
        if y > now.year or (y == now.year and m > now.month) then return end
        C.year, C.month = y, m
        C.day = (y == now.year and m == now.month) and now.day or nil
        self:apply()
        UIManager:setDirty(self.ui, "ui")
    end

    -- Vista Libros: el calendario de KOReader con el estilo de Aire
    -- (styles/plugins/calendar.lua). Se abre encima de la vista actual.
    function Aire:showBooksCalendar(month)
        local stat = self.ui and self.ui.statistics
        if not (stat and stat.onShowCalendarView) then return false end
        package.loaded.aire_screen.books_month = month or os.date("%Y-%m")
        stat:onShowCalendarView()
        package.loaded.aire_screen.books_month = nil
        return true
    end

    package.loaded.aire_screen.setCalendarSource{
        choose = chooseView,
        -- ¿Está la vista Días debajo?
        is_current = function()
            local inst = Aire._active_instance
            return inst and inst:isOwnView() and inst.view == "calendar" or false
        end,
        no_dock = function()
            local inst = Aire._active_instance
            return inst and inst:isOwnView() and inst.view == "calendar" and inst._cal and inst._cal.no_dock or false
        end,
        back = function()
            local inst = Aire._active_instance
            if inst then inst:goBack(function() inst:showStatsView() end) end
        end,
        -- month: "2026-12"; no_dock: se llegó desde un menú
        open = function(month, no_dock)
            local inst = Aire._active_instance
            if not inst then return end
            local now = os.date("*t")
            local this_month = ("%04d-%02d"):format(now.year, now.month)
            if not month or month > this_month then month = this_month end
            local state = { year = tonumber(month:sub(1, 4)), month = tonumber(month:sub(6, 7)) }
            local C = inst.view == "calendar" and inst._cal
            if C and C.year == state.year and C.month == state.month then
                state.day = C.day
            elseif month == this_month then
                state.day = now.day
            end
            state.no_dock = no_dock or nil
            inst:showCalendarView(state)
        end,
    }

    function Aire:showCalendarView(saved_state)
        if self.pushBack then self:pushBack("calendar") end
        if self.closeGridViews then self:closeGridViews(true) end
        self._cal = saved_state or nil -- abrir en el mes actual salvo al volver atrás
        config.mode = "library"
        saveConfig()
        self.view = "calendar"
        self:apply()
        UIManager:setDirty(self.ui, "flashui")
    end
end
