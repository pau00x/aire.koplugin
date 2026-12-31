--[[
    aire.koplugin/views/topbar.lua
    Top bar (time, status, power), large clock and date, full-screen
    status bar, and refresh every minute / on Wi-Fi, charging, or frontlight change.
    Loaded from main.lua as a mixin (adds methods to Aire).
    NOTE: do not use "_" as a loop variable (shadows gettext).
--]]

return function(Aire, ctx)
    -- Shared modules and values declared inside here: so they do not count
    -- as upvalues of this function (LuaJIT allows 60).
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Device = require("device")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local NetworkMgr = require("ui/network/manager")
    local TextWidget = require("ui/widget/textwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local datetime = require("datetime")
    local _ = require("gettext")
    local C_ = _.pgettext
    local T = require("ffi/util").template
    local Screen = Device.screen
    local S = ctx.S
    local face = ctx.face
    local config = ctx.config
    local BLACK = ctx.BLACK
    local WHITE = ctx.WHITE
    local GRAY_TEXT = ctx.GRAY_TEXT
    local TOP_PAD = ctx.TOP_PAD
    local SIDE_PAD = ctx.SIDE_PAD
    local showPowerDialog = ctx.showPowerDialog

    -- Top bar right-side indicators, in this order
    local STATUS_ORDER = { "ssh", "memory", "wifi", "frontlight", "battery", "update" }
    local STATUS_LABELS = {
        ssh        = _("SSH active"),
        memory     = _("Memory used"),
        wifi       = _("Wi-Fi"),
        frontlight = _("Light level"),
        battery    = _("Battery"),
        update     = _("Update indicator"),
    }

    local AireScreen = package.loaded.aire_screen

    local function statusItem(key)
        if key == "ssh" then
            local fm = require("apps/filemanager/filemanager").instance
            local ssh = fm and fm.SSH
            if ssh and ssh.isRunning and ssh:isRunning() then
                return { kind = "icon", icon = "aire.status.ssh" }
            end
        elseif key == "memory" then
            local f = io.open("/proc/self/statm", "r")
            if not f then return nil end
            local _size, rss = f:read("*number", "*number")
            f:close()
            if not rss then return nil end
            return {
                kind = "icon_text",
                icon = "aire.status.memory",
                text = ("%dM"):format(math.floor(rss * 4096 / 1024 / 1024 + 0.5)),
            }
        elseif key == "wifi" then
            if NetworkMgr:isWifiOn() then
                return { kind = "icon", icon = AireScreen.wifiStatusIcon() }
            end
        elseif key == "frontlight" then
            if Device:hasFrontlight() then
                local powerd = Device:getPowerDevice()
                if powerd:isFrontlightOn() then
                    return {
                        kind = "icon_text",
                        icon = "aire.status.sun",
                        text = tostring(powerd:frontlightIntensity()),
                    }
                end
            end
        elseif key == "battery" then
            if Device:hasBattery() then
                local powerd = Device:getPowerDevice()
                local lvl = powerd:getCapacity()
                return {
                    kind = "battery",
                    level = lvl,
                    charging = powerd:isCharging() == true,
                    text = lvl .. " %",
                }
            end
        end
    end

    local function buildStatusData()
        local items = {}
        local order = (type(config.status_order) == "table" and #config.status_order > 0)
            and config.status_order or STATUS_ORDER
        for _i, key in ipairs(order) do
            if key ~= "update" and config.status[key] then
                local it = statusItem(key)
                if it then table.insert(items, it) end
            end
        end
        local update_dot = config.status.update == true
            and ctx.update ~= nil and ctx.update.available ~= nil and ctx.update.available() ~= nil
        return { items = items, update_dot = update_dot }
    end

    local function clockString()
        return datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    end

    -- Month inside a date ("16 de noviembre"): own context because in
    -- many languages it is lowercase, unlike KOReader's standalone name
    local DATE_MONTHS = {
        C_("aire", "January"), C_("aire", "February"), C_("aire", "March"),
        C_("aire", "April"), C_("aire", "May"), C_("aire", "June"),
        C_("aire", "July"), C_("aire", "August"), C_("aire", "September"),
        C_("aire", "October"), C_("aire", "November"), C_("aire", "December"),
    }

    -- (also used by timeline, styles/plugins/statspages.lua)
    package.loaded.aire_ui.longDate = function(ts)
        local t = os.date("*t", ts)
        local day = datetime.shortDayOfWeekToLongTranslation[datetime.weekDays[t.wday]]
        local txt = T(_("%1, %2 %3"), day, DATE_MONTHS[t.month], t.day)
        return t.year == os.date("*t").year and txt or txt .. " " .. t.year
    end
    local function dateString()
        -- Weekday translated by KOReader (datetime.lua); order is
        -- decided by translation ("Monday, November 16" / "Lunes, 16 de noviembre")
        local t = os.date("*t")
        local day = datetime.shortDayOfWeekToLongTranslation[datetime.weekDays[t.wday]]
        return T(_("%1, %2 %3"), day, DATE_MONTHS[t.month], t.day)
    end


    ---------------------------------------------------------------------------
    -- Screen build
    ---------------------------------------------------------------------------
    local function showTopMenu()
        local ReaderUI = require("apps/reader/readerui")
        local fm = require("apps/filemanager/filemanager").instance
        local host = (ReaderUI and ReaderUI.instance) or fm
        local m = host and host.menu
        if m and m.onShowMenu then
            -- If a top menu was already open (e.g. under a full-screen
            -- view), close it first so it is not left orphaned in UIManager.
            if m.menu_container then
                if m.onCloseReaderMenu then
                    m:onCloseReaderMenu()
                elseif m.onCloseFileManagerMenu then
                    m:onCloseFileManagerMenu()
                else
                    UIManager:close(m.menu_container)
                    m.menu_container = nil
                end
            end
            m:onShowMenu()
        end
    end

    -- Shared status bar data (ui/screen.lua)
    AireScreen.setStatusSource{
        clock = clockString,
        data = buildStatusData,
        power = showPowerDialog,
        menu = showTopMenu,
    }

    function Aire:buildTopBar(w)
        -- Left: time (not repeated on Home when large clock is shown).
        local hide_clock = self:isHomeVisible() and config.big_clock
        local bar, parts = AireScreen.statusBar(w, { hide_clock = hide_clock })
        self._top_clock_w = parts.clock
        self._top_clock_hidden = hide_clock
        self._status_w = parts.status
        self._status_group = parts.group
        self._status_update = parts.update
        return bar
    end

    -- Shared status bar for full-screen views (TitleBar.fullscreen)
    Aire._aire_fs_bars = Aire._aire_fs_bars or setmetatable({}, { __mode = "k" })
    require("ui/widget/titlebar")._aire_build_status_bar = function(tb, total_w)
        local pad = S(SIDE_PAD)
        local w = math.max(100, (total_w or Screen:getWidth()) - 2 * pad)
        local inner, parts = AireScreen.statusBar(w)
        local bar = FrameContainer:new{
            bordersize = 0,
            background = WHITE,
            padding_left = pad,
            padding_right = pad,
            padding_top = S(TOP_PAD),
            padding_bottom = 0,
            inner,
        }
        tb._aire_update_status = parts.update
        Aire._aire_fs_bars[tb] = true
        return bar
    end

    -- Shared top section for plugin views (Library, Stats,
    -- Explorer…): margin, status bar, gap, and header (if title is set).
    --   opts.title, opts.on_back   header "Title" or "‹ Title"
    --   opts.menu_icon / menu_text, on_menu, on_menu_hold   right button
    --   opts.gap_after             gap below title (default SUB_GAP)
    -- Returns the VerticalGroup to keep adding content. Records status bar
    -- height (_header_h) to refresh only that strip.
    function Aire:buildScreenTop(w, opts)
        opts = opts or {}
        local VerticalSpan = require("ui/widget/verticalspan")
        local MT = AireScreen.METRICS
        local content = VerticalGroup:new{ align = "left" }
        table.insert(content, VerticalSpan:new{ width = S(TOP_PAD) })
        table.insert(content, self:buildTopBar(w))
        self._clock_w, self._date_w = nil, nil
        self._header_h = content:getSize().h + S(4)
        table.insert(content, VerticalSpan:new{ width = S(MT.HEADER_GAP) })
        if opts.title then
            table.insert(content, (AireScreen.header(w, {
                title = opts.title, on_back = opts.on_back,
                menu_icon = opts.menu_icon, menu_text = opts.menu_text,
                on_menu = opts.on_menu, on_menu_hold = opts.on_menu_hold,
            })))
            table.insert(content, VerticalSpan:new{ width = S(opts.gap_after or MT.SUB_GAP) })
        end
        -- getSize() above cached layout with only the status
        -- bar: without this, anything added later lacks positions and painting
        -- crashes (VerticalGroup:paintTo, _offsets[i] nil)
        content:resetLayout()
        return content
    end

    function Aire:buildClock(w)
        self._clock_w = TextWidget:new{ text = clockString(), face = face(true, 56), fgcolor = BLACK, padding = 0 }
        self._date_w = TextWidget:new{ text = dateString(), face = face(false, 16), fgcolor = GRAY_TEXT, padding = 0 }
        local clock_h = self._clock_w:getSize().h
        local date_h = self._date_w:getSize().h
        return VerticalGroup:new{
            align = "center",
            CenterContainer:new{ dimen = Geom:new{ w = w, h = clock_h }, self._clock_w },
            CenterContainer:new{ dimen = Geom:new{ w = w, h = date_h }, self._date_w },
        }
    end

    ---------------------------------------------------------------------------
    -- Live clock and status
    ---------------------------------------------------------------------------
    function Aire:refreshHeader()
        if not config.enabled or self._suspended or self._aire_closed or not self._status_w then return end
        if self._status_update then
            self._status_update()
        elseif self._status_group then
            self._status_group:resetLayout()
        end
        if self._clock_w then self._clock_w:setText(clockString()) end
        if self._date_w then self._date_w:setText(dateString()) end
        local top = UIManager.getTopmostVisibleWidget and UIManager:getTopmostVisibleWidget()
        if not top or top == self.ui then
            UIManager:setDirty(self.ui, "ui", Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = self._header_h or S(64) })
        else
            for tb in pairs(Aire._aire_fs_bars) do
                if tb._aire_update_status then tb._aire_update_status() end
            end
            if top.covers_fullscreen then
                UIManager:setDirty(top, "ui", Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = S(64) })
            end
        end
        self:scheduleTick()
    end

    function Aire:scheduleTick()
        if not self._tick_fn then
            self._tick_fn = function() self:refreshHeader() end
        end
        UIManager:unschedule(self._tick_fn)
        if config.enabled and not self._suspended then
            UIManager:scheduleIn(61 - tonumber(os.date("%S")), self._tick_fn)
        end
    end

    function Aire:unscheduleTick()
        if self._tick_fn then UIManager:unschedule(self._tick_fn) end
    end

    local function refreshHeaderAndWidgets(self)
        self:refreshHeader()
        if self.refreshWidgets then self:refreshWidgets() end
    end
    function Aire:onNetworkConnected() refreshHeaderAndWidgets(self) end
    function Aire:onNetworkDisconnected() refreshHeaderAndWidgets(self) end
    function Aire:onCharging() refreshHeaderAndWidgets(self) end
    function Aire:onNotCharging()
        if self.invalidateLibraryCache then self:invalidateLibraryCache() end
        refreshHeaderAndWidgets(self)
    end
    function Aire:onTimeFormatChanged() self:refreshHeader() end
    function Aire:onFrontlightStateChanged() refreshHeaderAndWidgets(self) end
    -- When frontlight dialog closes (announced by views/widgets/init.lua): update widgets and bar
    function Aire:onHomeWidgetsRefresh()
        if self.refreshWidgets then self:refreshWidgets() end
        self:refreshHeader()
    end

    -- For menu.lua (top bar options)
    ctx.STATUS_ORDER = STATUS_ORDER
    ctx.STATUS_LABELS = STATUS_LABELS
end
