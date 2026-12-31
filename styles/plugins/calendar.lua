--[[
    aire.koplugin/styles/plugins/calendar.lua
    Modern redesign of CalendarView ("Calendar") matching the Stats calendar:
      - Title "Calendar" and subtitle "duration · N pp. · N days reading"
      - Month row with arrows ‹  Month Year  › between subtitle and weekdays
      - No bottom buttons
      - With the dock in the file browser
    This is the "Books" view of the calendar; the "Days" view is views/stats/calendar.lua.
    From Stats it opens Days and from the menu, Books; outside the reader you
    switch between them in the header. Cell metrics are the same (calendarCells, in ui/screen.lua).
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local Size = require("ui/size")
local datetime = require("datetime")
local logger = require("logger")
local userpatch = require("userpatch")
local _ = require("gettext")
local C_ = _.pgettext
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = Device.screen
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- shared side margin (ui/screen.lua)
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/Calendar"
local AireUI = package.loaded.aire_ui
local S, face, BLACK, WHITE, GRAY_DARK, GRAY_LIGHT = AireUI.S, AireUI.face, AireUI.BLACK, AireUI.WHITE, AireUI.GRAY_DARK, AireUI.GRAY_LIGHT

local GRAY = Blitbuffer.COLOR_GRAY

-- Reading days, time, and pages for a month ("2026-12"). KOReader's getReadBookByDay
-- does not include times (showed "0 min · 0 pp.")
local function monthTotals(month)
    local days, secs, pages = 0, 0, 0
    local db = require("datastorage"):getSettingsDir() .. "/statistics.sqlite3"
    if require("libs/libkoreader-lfs").attributes(db, "mode") ~= "file" then return days, secs, pages end
    -- (by timestamps rather than month name: uses the start_time index)
    local y, m = tonumber(month:sub(1, 4)), tonumber(month:sub(6, 7))
    local t0 = os.time{ year = y, month = m, day = 1, hour = 0 }
    local t1 = os.time{ year = y, month = m + 1, day = 1, hour = 0 }
    local ok, err = pcall(function()
        local conn = require("lua-ljsqlite3/init").open(db, "ro")
        local ok_q, d, s, p = pcall(function()
            return conn:rowexec(string.format([[
                SELECT count(DISTINCT day), sum(d), count(*) FROM (
                    SELECT date(start_time, 'unixepoch', 'localtime') AS day, sum(duration) AS d
                    FROM page_stat_data
                    WHERE start_time >= %d AND start_time < %d
                    GROUP BY day, id_book, page)]], t0, t1))
        end)
        conn:close()
        if not ok_q then error(d, 0) end
        days, secs, pages = tonumber(d) or 0, tonumber(s) or 0, tonumber(p) or 0
    end)
    if not ok then logger.warn("Aire/Calendar: totales del mes:", err) end
    return days, secs, pages
end

local function patchCalendar(ReaderStatistics)
    local ok, CalendarView = pcall(require, "calendarview")
    if not ok or type(CalendarView) ~= "table" or CalendarView._aire_styled then return end
    CalendarView._aire_styled = true

    local CalendarDay = package.loaded.aire_ui.getUpValue(CalendarView._populateItems, "CalendarDay")
    if CalendarDay and not CalendarDay._aire_styled then
        CalendarDay._aire_styled = true
        safeWrap(CalendarDay, "init", function(orig_day_init, self)
            if self.show_parent and self.show_parent._aire_histo_h then
                self.histo_height = self.show_parent._aire_histo_h
            end
            -- One day: Aire's page (styles/plugins/statspages.lua)
            local cv = self.show_parent
            if self.callback and cv and CalendarView._aire_show_day then
                local koreader_day = self.callback
                self.callback = function()
                    local y, m = cv.cur_month:match("(%d+)-(%d+)")
                    local ok_day, err = pcall(CalendarView._aire_show_day, cv.reader_statistics,
                        { year = tonumber(y), month = tonumber(m), day = self.daynum },
                        -- On return: month of the last viewed day, in case something was deleted
                        function(month) cv:goToMonth(month) end)
                    if ok_day then return end
                    logger.warn("Aire/Calendar: página del día:", err)
                    koreader_day()
                end
            end
            orig_day_init(self)
            -- Day number, with Days view font, slightly smaller (today in bold)
            if self.daynum_w then
                local CV = self.show_parent
                local today = CV and CV.cur_month == os.date("%Y-%m") and self.daynum == tonumber(os.date("%d"))
                self.daynum_w:free()
                self.daynum_w.face, self.daynum_w.bold = face(today, 11), false
            end
            local box = self[1]
            if type(box) == "table" then
                box.radius = S(4)
                box.bordersize = Size.border.thin
                if self.filler or self.is_future then
                    box.color = GRAY_LIGHT
                    box.background = WHITE
                    if self.daynum_w then self.daynum_w.fgcolor = GRAY end
                else
                    box.color = BLACK
                    box.background = WHITE
                    if self.daynum_w then self.daynum_w.fgcolor = BLACK end
                    if self.nb_not_shown_w then self.nb_not_shown_w.fgcolor = GRAY_DARK end
                end
            end
        end, TAG)
    end

    -- Returning from Books, if arrived from Days, exits the calendar
    safeWrap(CalendarView, "onClose", function(orig_close, self, ...)
        local days = self._aire_over_days and package.loaded.aire_screen.calendarSource()
        local res = orig_close(self, ...)
        if days and days.is_current() then days.back() end
        return res
    end, TAG)

    safeWrap(CalendarView, "init", function(orig_init, self)
        local AireScreen = package.loaded.aire_screen
        local days = AireScreen.calendarSource()
        self.cur_month = self.cur_month or AireScreen.books_month
        -- (only if view was switched; from the menu it returns to the menu)
        self._aire_over_days = days and AireScreen.books_month and days.is_current()
        local function toDays()
            days.choose("books", function()
                local from_menu = AireScreen.openedFromMenu(self)
                local menu = self.reader_statistics.ui and self.reader_statistics.ui.menu
                if menu and menu.menu_container and menu.onCloseFileManagerMenu then menu:onCloseFileManagerMenu() end
                require("ui/uimanager"):close(self)
                days.open(self.cur_month, from_menu and not days.is_current())
            end)
        end
        -- KOReader fills the days (database queries) inside
        -- init; deferred to _populateItems at the end, once the month row
        -- is in place, to do it only once. Screen only keeps a
        -- reference to main_content, which is filled later.
        local had_own_populate = rawget(self, "_populateItems")
        self._populateItems = function() end
        -- Aire header (ui/screen.lua): "Calendar" and a placeholder
        -- subtitle replaced when populating the month
        -- (KOReader takes its side margins from Size.padding.large)
        local old_large = Size.padding.large
        Size.padding.large = S(SIDE)
        local ok_init, err = pcall(AireScreen.withTitleBar, {
            fullscreen = true,
            title = _("Calendar"),
            set = { subtitle = "", _aire_menu_text = days and C_("aire", "Books") or nil, _aire_on_menu = days and toDays or nil },
            subtitle = _("Loading month…"),
        }, orig_init, self)
        Size.padding.large = old_large
        self._populateItems = had_own_populate
        if not ok_init then error(err) end

        -- Month row with arrows ‹ Month Year › (same as stats.lua)
        local sw = self.dimen and self.dimen.w or Screen:getWidth()
        local w = sw - 2 * S(SIDE)
        local nav = AireScreen.periodNav(w, "", {
            on_prev = function() self:prevMonth() end,
            on_next = function() self:nextMonth() end,
        })
        local month_bar = FrameContainer:new{
            bordersize = 0,
            padding = 0,
            padding_left = S(SIDE),
            padding_right = S(SIDE),
            padding_bottom = S(8),
            nav,
        }
        self._aire_nav = nav

        -- Insert month_bar between title_bar and day_names inside the main VerticalGroup
        local og = self[1] and self[1][1]
        local vg = og and og[1]
        if type(vg) == "table" then
            table.insert(vg, 2, month_bar)
            -- Fonts, gaps, and cell width from the Days view
            local gap, cell = AireScreen.calendarCells(w, 1)
            self.outer_padding, self.inner_padding, self.day_width = S(SIDE), gap, cell
            self.content_width = 7 * cell + 6 * gap
            self.day_border = Size.border.thin
            self.day_names:free()
            self.day_names = HorizontalGroup:new{
                HorizontalSpan:new{ width = S(SIDE) }, AireScreen.calendarLetters(w, self.start_day_of_week) }
            vg[3] = self.day_names
            vg[4][1].width = S(SIDE)
            vg[4]:resetLayout()
            vg:resetLayout()
        end
        self._aire_dock_tab = "stats"
        local dock = AireScreen.fullscreenDock(self)
        self._aire_dock = dock
        self._aire_top_h = self.title_bar:getHeight() + month_bar:getSize().h + self.day_names:getSize().h + S(4)

        if self.page_info then
            self.page_info:clear()
            self.page_info:resetLayout()
        end
        self:_populateItems()
        if dock then self[1] = AireScreen.root(self[1], dock) end
    end, TAG)

    safeWrap(CalendarView, "_populateItems", function(orig_populate, self)
        local active_days, total_secs, total_pages = monthTotals(self.cur_month)
        -- Month cell height, same as Days view, containing the
        -- number, book bars, and hours
        if self._aire_top_h then
            local AireScreen = package.loaded.aire_screen
            local y, m = tonumber(self.cur_month:sub(1, 4)), tonumber(self.cur_month:sub(6, 7))
            local first = os.date("*t", os.time{ year = y, month = m, day = 1 }).wday
            local ndays = os.date("*t", os.time{ year = y, month = m + 1, day = 0 }).day
            local rows = math.ceil(((first - self.start_day_of_week) % 7 + ndays) / 7)
            local portrait = Screen:getHeight() >= Screen:getWidth()
            local gap, _cell, cell_h = AireScreen.calendarCells(self.dimen.w - 2 * S(SIDE), rows,
                AireScreen.calendarRoom(self._aire_top_h, self._aire_dock, portrait))
            self.week_height = cell_h
            local inner = cell_h - 2 * self.day_border
            local extra = self.show_hourly_histogram and 1.6 or 1.1
            -- Bars never shrink below readable height: if not all from
            -- settings fit, fewer are shown and the rest counted in "+ 1"
            self._aire_spans = self._aire_spans or self.nb_book_spans or 3
            self.nb_book_spans = math.max(1, math.min(self._aire_spans, math.floor(inner / S(11) - extra)))
            self.span_height = math.min(S(14), math.floor(inner / (self.nb_book_spans + extra)))
            self._aire_histo_h = math.max(S(6), inner - self.span_height * (self.nb_book_spans + 1) - gap)
            self.span_font_size = require("ui/widget/textboxwidget"):getFontSizeToFitHeight(self.span_height, 1, 0.3)
        end
        -- Less margin between bars (KOReader uses Size.margin.tiny): so the book
        -- title keeps its size in shorter cells
        local old_tiny = Size.margin.tiny
        if self._aire_top_h then Size.margin.tiny = Size.border.thin end
        local ok_fill, err_fill = pcall(orig_populate, self)
        Size.margin.tiny = old_tiny
        if not ok_fill then error(err_fill, 0) end
        if self._aire_top_h and self.main_content[1] then
            self.main_content[1].width = S(4)
            self.main_content:resetLayout()
        end

        local month_start_ts = os.time({
            year = self.cur_month:sub(1, 4),
            month = self.cur_month:sub(6),
            day = 1,
        })
        local month_text = datetime.longMonthTranslation[os.date("%B", month_start_ts)] .. os.date(" %Y", month_start_ts)
        if self._aire_nav then
            self._aire_nav.setTitle(month_text)
            self._aire_nav.setArrows(self.cur_month > self.min_month,
                self.cur_month < self.max_month or self.browse_future_months)
        end
        if self.title_bar then
            self.title_bar:setTitle(_("Calendar"), true)
            local sub
            if active_days == 0 then
                sub = _("No reading sessions this month")
            else
                local dur = AireUI.duration(total_secs)
                sub = dur .. " · " .. T(_("%1 pp."), total_pages) .. " · "
                    .. T(N_("%1 day reading", "%1 days reading", active_days), active_days)
            end
            self.title_bar:setSubTitle(sub, true)
        end
    end, TAG)

    logger.dbg("Aire/Calendar: aplicado desde el plugin")
end

-- Protected: plugin patches run inside FileManager:init and
-- an uncaught error without pcall would prevent KOReader from starting
userpatch.registerPatchPluginFunc("statistics", function(plugin)
    local ok, err = pcall(patchCalendar, plugin)
    if not ok then logger.warn("Aire/Calendar: no se pudo aplicar:", err) end
end)
