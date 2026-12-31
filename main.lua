--[[
    aire.koplugin / main.lua  (v2)

    Home screen that replaces the FileManager view:

      ┌──────────────────────────────────────────┐
      │ 14:32                   35M · 91%  [⏻]  │  <- time, status, power
      │                                          │
      │                 11:25                    │  <- large clock + date (optional)
      │           Tuesday, March 17              │
      │                                          │
      │ CURRENTLY READING                        │
      │ ┌──────────────────────────────────────┐ │
      │ │ [cover]    Title                     │ │
      │ │            Author                    │ │
      │ │            Series #2                 │ │
      │ │            ━━━━━─────────────        │ │
      │ │            14% read     P. 68/480    │ │
      │ │            [ Continue reading ]      │ │
      │ └──────────────────────────────────────┘ │
      │                                          │
      │ [Library][Coll.][Home][Hist.][Stats]     │  <- bottom navigation
      └──────────────────────────────────────────┘

    Modes (hold Home in the dock):
      - Library: this screen. The "Library" tab opens the file browser in the
        FileManager's home folder (home_dir).
      - Explorer: the regular FileManager.
    In the file browser, the home icon returns to this screen.

    This file: module loading, settings, file browser hooks, the Aire class
    (init, apply, view switching, lifecycle). The rest are mixins
    adding methods to Aire (see the list where they are loaded below):
      views/power.lua · topbar.lua · dock.lua · explorer.lua · home.lua
      views/grid/init.lua · stats/init.lua · widgets/init.lua · update_sheet.lua · menu.lua
    Default settings and loading: core/config.lua.
--]]

local time = require("ui/time")
local load_start = time.monotonic()
local Device = require("device")
local FileChooser = require("ui/widget/filechooser")
local FileManager = require("apps/filemanager/filemanager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local logger = require("logger")
local _ = require("gettext")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$")
local UI = nil
if plugin_dir then
    -- Translations: normally already loaded by _meta.lua (KOReader reads it first)
    if not _._aire_l10n_lang then
        pcall(function() dofile(plugin_dir .. "/core/l10n.lua").load(plugin_dir) end)
    end
    pcall(function()
        local Icons = dofile(plugin_dir .. "/core/icons.lua")
        Icons.register(plugin_dir)
        package.loaded.aire_icons = Icons
    end)
    pcall(function()
        package.loaded.aire_genres = dofile(plugin_dir .. "/core/genres.lua")
    end)
    -- Shared pieces (metrics, fonts, colors, touch zones, safe
    -- wrappers): all modules take them from package.loaded.aire_ui, full-screen
    -- layout (metrics, page dots) from
    -- package.loaded.aire_screen, and ui/pages.lua screens from
    -- package.loaded.aire_pages
    UI = dofile(plugin_dir .. "/ui/theme.lua")
    package.loaded.aire_ui = UI
    package.loaded.aire_screen = dofile(plugin_dir .. "/ui/screen.lua")
    -- Hojas inferiores (marco, cierre, refresco, desplazamiento): ui/sheet.lua
    package.loaded.aire_sheet = dofile(plugin_dir .. "/ui/sheet.lua")
    -- Card-based content lists (iterate, measure, frame, place): ui/list.lua
    package.loaded.aire_list = dofile(plugin_dir .. "/ui/list.lua")
    package.loaded.aire_pages = dofile(plugin_dir .. "/ui/pages.lua")
    -- Header in crash.log (like KOReader's) with the version from _meta.lua,
    -- so each log states which version it was. Only thing Aire always logs on
    -- startup; the rest uses logger.dbg (KOReader's debug log).
    local ok_meta, meta = pcall(dofile, plugin_dir .. "/_meta.lua")
    local version = ok_meta and type(meta) == "table" and meta.version or "?"
    -- Dev build: same, with the dev/ folder
    if require("libs/libkoreader-lfs").attributes(plugin_dir .. "/dev", "mode") == "directory" then
        version = version .. " (dev)"
    end
    io.stdout:write(table.concat({
        "",
        "          _",
        "   __ _  (_)  _ __   ___",
        "  / _` | | | | '__| / _ \\",
        " | (_| | | | | |   |  __/",
        "  \\__,_| |_| |_|    \\___|",
        "",
        "  Aire " .. version .. " for KOReader",
        "",
    }, "\n") .. "\n")
    io.stdout:flush()
    logger.info("Aire version", version)
end
local Screen = Device.screen

local BLACK = UI.BLACK
local WHITE = UI.WHITE
local GRAY_TEXT = UI.GRAY_TEXT


-- Settings (defaults and loading in core/config.lua)
local Config = dofile((plugin_dir or "plugins/aire.koplugin") .. "/core/config.lua")
local config = Config.load()
FileManager._aire_rounded_covers = config.rounded_covers

-- Styles for KOReader screens and book sheets. Loaded once (KOReader
-- runs dofile on main.lua once per session). While main.lua loads, the
-- plugin folder is not yet in package.path, so its path is used.
local PLUGIN_DIR = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "plugins/aire.koplugin"
local function loadModule(file)
    local ok, err = pcall(dofile, PLUGIN_DIR .. "/" .. file)
    if not ok then logger.warn("Aire: error cargando", file, err) end
end
-- Order invariant: bookinfo/ -> styles/ui/init.lua -> sortwidget.lua.
-- bookinfo/rows.lua reads KeyValueItem from KeyValuePage before styles/ui/init.lua wraps it,
-- and sortwidget.lua is applied after styles/ui/init.lua (Aire title bar).
loadModule("styles/filemanager/covers.lua")         -- mosaic covers
loadModule("styles/filemanager/bookinfo/init.lua")  -- Book information
loadModule("styles/reader/bookmap.lua")             -- Book map (BookMapWidget)
loadModule("styles/reader/pagebrowser.lua")         -- Page browser (PageBrowserWidget)
loadModule("styles/filemanager/imageviewer.lua")    -- Image / cover viewer (ImageViewer)
loadModule("styles/plugins/readerprogress.lua")     -- Reading progress (statistics.koplugin)
loadModule("styles/plugins/calendar.lua")           -- Reading calendar (statistics.koplugin)
loadModule("styles/plugins/vocabbuilder.lua")       -- Vocabulary builder (vocabbuilder.koplugin)
loadModule("styles/reader/toc.lua")                 -- Table of contents (ReaderToc)
loadModule("styles/reader/bookmark.lua")            -- Bookmarks and notes (ReaderBookmark)
loadModule("styles/reader/search.lua")              -- Search results (ReaderSearch)
loadModule("styles/filemanager/plusmenu.lua")       -- File browser "+" button
loadModule("styles/filemanager/shortcuts.lua")      -- Folder shortcuts (FileManagerShortcuts)
loadModule("styles/filemanager/bookstatus.lua")     -- Book status (BookStatusWidget)
loadModule("styles/filemanager/collections.lua")    -- KOReader collections list (pick collections)
loadModule("styles/plugins/statspages.lua")         -- Stats: current book, time range, timeline
loadModule("styles/plugins/devicestats.lua")        -- Battery and system stats
loadModule("styles/plugins/gestures.lua")           -- Gestures overview (Gestures plugin)
loadModule("styles/reader/skim.lua")                -- Document skim (SkimToWidget)
loadModule("styles/reader/highlight.lua")           -- Highlights: hold an existing one
loadModule("styles/reader/dictionary.lua")          -- Dictionary popup (DictQuickLookup)
loadModule("styles/reader/footer.lua")              -- Reader status bar (ReaderFooter)
loadModule("views/booksheet.lua")                   -- book sheet on hold
loadModule("styles/ui/init.lua")                    -- general UI: loads styles/ui/*.lua
loadModule("styles/filemanager/sortwidget.lua")     -- Sort (collections…): cards and page dots (after ui/init.lua)

-- The file browser (FileChooser "filemanager") is created with the height left
-- free by our top bar. Menu/Mosaic compute everything from height.
local pending_fc_height = nil
if not FileChooser._aire_height_hooked then
    FileChooser._aire_height_hooked = true
    local orig_fc_init = FileChooser.init
    FileChooser.init = function(fc, ...)
        if fc.name == "filemanager" and pending_fc_height and not fc.height then
            fc.height = pending_fc_height
            -- No KOReader title bar: the path goes in our strip and
            -- home / + in the dock. TitleBar still exists (KOReader uses it
            -- for the path and selection mode), it just is not drawn or given height.
            fc.no_title = true
        end
        return orig_fc_init(fc, ...)
    end
    local orig_gen = FileChooser.genItemTableFromPath
    if orig_gen then
        FileChooser.genItemTableFromPath = function(fc, path, ...)
            local item_table = orig_gen(fc, path, ...)
            if fc.name == "filemanager" and config.enabled and type(item_table) == "table" then
                for i = #item_table, 1, -1 do
                    if item_table[i] and item_table[i].is_go_up then
                        table.remove(item_table, i)
                    end
                end
            end
            return item_table
        end
    end
end

local function saveConfig()
    G_reader_settings:saveSetting(Config.SETTINGS_KEY, config)
end

---------------------------------------------------------------------------
-- Utilidades
---------------------------------------------------------------------------
local S = UI.S
local face = UI.face
local tappable = UI.tappable

---------------------------------------------------------------------------
-- Plugin
---------------------------------------------------------------------------
local Aire = WidgetContainer:extend{
    name = "aire",
    is_doc_only = false,
}

local compat_checked = false

function Aire:init()
    Aire._active_instance = self
    if not self.ui or self.ui.document then return end
    local fm = self.ui
    local plugin = self
    self.view = (config.mode == "library") and "home" or "files"

    -- setupLayout is called in FileManager:init (after creating plugins)
    -- and on each reinit/rotation: the file browser is created shorter to make room
    -- for our top bar; we save its view and apply ours.
    local orig_setupLayout = fm.setupLayout
    fm.setupLayout = function(f, ...)
        if config.enabled then
            pending_fc_height = Screen:getHeight() - plugin:chromeHeight()
        end
        local ok, res = pcall(orig_setupLayout, f, ...)
        pending_fc_height = nil
        if not ok then error(res, 0) end
        f._aire_orig_ui = f[1]
        f._aire_orig_layout = f.layout
        plugin:apply()
        return res
    end

    -- In the Library view (tab), home returns to Home.
    -- In Explorer mode, home does the usual thing (home folder).
    local orig_onHome = fm.onHome
    fm.onHome = function(f, ...)
        if config.enabled and config.mode == "library" then
            if plugin.view ~= "home" then plugin:showHome() end
            return true
        end
        return orig_onHome(f, ...)
    end

    -- While the home screen is visible, horizontal swipes must not turn pages of the hidden file browser
    local orig_onSwipeFM = fm.onSwipeFM
    if orig_onSwipeFM then
        fm.onSwipeFM = function(f, ges, ...)
            if plugin:isOwnView() then
                local dir = ges and ges.direction
                if dir == "west" or dir == "east" then return true end
                return false
            end
            return orig_onSwipeFM(f, ges, ...)
        end
    end

    -- When FileManager is shown, KOReader only refreshes the file browser area.
    --Since it is now shorter, the dock strip
    -- kept the previous image ("Starting KOReader", Kindle
    -- UI). Request a full refresh as soon as it is shown.
    fm:registerPostInitCallback(function()
        UIManager:nextTick(function()
            if config.enabled then UIManager:setDirty(fm, "full") end
            -- Leftovers from an update (aire.koplugin.old / .new)
            if plugin.cleanupUpdateLeftovers then pcall(plugin.cleanupUpdateLeftovers, plugin) end
            -- New or incompatible patches / plugins (core/compat.lua), once per session
            if not compat_checked then
                compat_checked = true
                local ok, compat = pcall(dofile, PLUGIN_DIR .. "/core/compat.lua")
                if ok and type(compat) == "table" then
                    local ok2, err = pcall(compat.run, config, saveConfig)
                    if not ok2 then logger.warn("Aire: error en la comprobación de compatibilidad:", err) end
                elseif not ok then
                    logger.warn("Aire: error cargando compat.lua:", compat)
                end
            end
        end)
    end)

    if fm.menu then
        fm.menu:registerToMainMenu(self)
        local menu = fm.menu
        -- With Aire active, the top menu only opens from our status
        -- bar (AireTopMenuTap / AireSwipeMenu): disable FileManagerMenu's DTAP_ZONE_MENU
        -- (12.5% / 20%) so it does not steal taps from "‹ Back".
        local orig_tap_menu = menu.onTapShowMenu
        if orig_tap_menu then
            menu.onTapShowMenu = function(m, ges, ...)
                if config.enabled and not plugin._aire_closed then return false end
                return orig_tap_menu(m, ges, ...)
            end
        end
        local orig_swipe_menu = menu.onSwipeShowMenu
        if orig_swipe_menu then
            menu.onSwipeShowMenu = function(m, ges, ...)
                if config.enabled and not plugin._aire_closed then return false end
                return orig_swipe_menu(m, ges, ...)
            end
        end
    end
end

-- Plugin's own views (Library mode): Home, Library…
-- For devtools.lua (sheet gallery)

function Aire:isOwnView()
    -- _aire_closed: FileManager already closed (e.g. when opening a book); so
    -- deferred refreshes (refreshSoon, scan polling) touch nothing
    return config.enabled and config.mode == "library" and not self._aire_closed
end

function Aire:isHomeVisible()
    return self:isOwnView() and self.view == "home"
end

-- Margins (same in Home, views, and file browser): ui/screen.lua
local METRICS = package.loaded.aire_screen.METRICS
local TOP_PAD, TOP_GAP_BELOW, SIDE_PAD = METRICS.TOP_PAD, METRICS.TOP_GAP_BELOW, METRICS.SIDE
local DOCK_MARGIN_BOTTOM = METRICS.DOCK_MARGIN_BOTTOM
local WIDGET_GAP = 14 -- spacing of Home widgets (with the card, between each other, and with the dock)

-- Plugin views (add methods to Aire):
--   grid.lua  Library / Collections / History
--   stats.lua  Stats
do
    local view_ctx = {
        S = S, face = face, tappable = tappable,
        config = config, saveConfig = saveConfig,
        TOP_PAD = TOP_PAD, SIDE_PAD = SIDE_PAD,
        DOCK_MARGIN_BOTTOM = DOCK_MARGIN_BOTTOM,
        PLUGIN_DIR = PLUGIN_DIR,
        WIDGET_GAP = WIDGET_GAP,
        -- Values shared with mixins in views/ and menu.lua
        BLACK = BLACK, WHITE = WHITE, GRAY_TEXT = GRAY_TEXT,
        TOP_GAP_BELOW = TOP_GAP_BELOW,
        -- views/power.lua adds showPowerDialog; views/home.lua, getCurrentBook
    }
    -- Order matters: each can use what previous ones left in the context
    for _i, file in ipairs({
        "views/power.lua", "views/topbar.lua", "views/dock.lua", "views/explorer.lua",
        "views/home.lua", "views/grid/init.lua", "views/stats/init.lua", "views/widgets/init.lua", "views/update_sheet.lua",
        "menu.lua",
    }) do
        local ok, mixin = pcall(dofile, PLUGIN_DIR .. "/" .. file)
        if ok and type(mixin) == "function" then
            local ok2, err = pcall(mixin, Aire, view_ctx)
            if not ok2 then logger.warn("Aire: error iniciando", file, err) end
        else
            logger.warn("Aire: error cargando", file, mixin)
        end
    end
end

function Aire:apply()
    local fm = self.ui
    if self._aire_closed or not fm or not fm._aire_orig_ui then return end
    -- Widget edit mode is Home-only: switching to another tab closes it
    if not (self:isOwnView() and self.view == "home") then self._widgets_edit = nil end
    if self:isOwnView() then
        if self.isGridView and self:isGridView(self.view) then
            fm[1] = self:buildGridView(self.view)
        elseif self.view == "stats" and self.buildStatsView then
            fm[1] = self:buildStatsView()
        elseif self.view == "calendar" and self.buildCalendarView then
            fm[1] = self:buildCalendarView()
        elseif self.view == "recap" and self.buildRecapView then
            fm[1] = self:buildRecapView()
        elseif self.view == "habits" and self.buildHabitsView then
            fm[1] = self:buildHabitsView()
        elseif self.view == "in_progress" and self.buildInProgressView then
            fm[1] = self:buildInProgressView()
        else
            self.view = "home"
            fm[1] = self:buildHome()
        end
        fm.layout = nil
    elseif config.enabled then
        fm[1] = self:buildFilesView()
        fm.layout = fm.file_chooser and fm.file_chooser.layout or fm._aire_orig_layout
    else
        fm[1] = fm._aire_orig_ui
        fm.layout = fm.file_chooser and fm.file_chooser.layout or fm._aire_orig_layout
    end
    if config.enabled then self:scheduleTick() else self:unscheduleTick() end
end

-- Shared contextual navigation stack for subviews (Recap, Calendar, Finished, Started…)
function Aire:clearBackStack()
    self._back_stack = nil
end

function Aire:pushBack(target_view)
    if self._restoring_back or not self.view or self.view == target_view then return end
    local entry = { view = self.view }
    if self.view == "recap" and self._recap then
        local R = self._recap
        entry.state = { mode = R.mode, year = R.year, month = R.month, page = R.page }
    elseif self.view == "calendar" and self._cal then
        local C = self._cal
        entry.state = { year = C.year, month = C.month, day = C.day, no_dock = C.no_dock }
    elseif self.view == "in_progress" then
        entry.state = { page = self._inprog_page }
    elseif self.view == "files" then
        entry.state = { mode = config.mode }
    elseif self.view == "finished" and self._gv and self._gv.finished and self._gv.finished.period then
        local fp = self._gv.finished.period
        entry.state = { period = { mode = fp.mode, year = fp.year, month = fp.month } }
    end
    self._back_stack = self._back_stack or {}
    local top = self._back_stack[#self._back_stack]
    if not top or top.view ~= entry.view then
        table.insert(self._back_stack, entry)
        if #self._back_stack > 16 then table.remove(self._back_stack, 1) end
    else
        self._back_stack[#self._back_stack] = entry
    end
end

function Aire:goBack(fallback)
    local stack = self._back_stack
    local entry = stack and table.remove(stack)
    if not entry then
        if type(fallback) == "function" then
            fallback()
        elseif self.showStatsView then
            self:showStatsView()
        else
            self:showHome()
        end
        return
    end
    self._restoring_back = true
    local ok, err = pcall(function()
        local v = entry.view
        if v == "home" then
            self:showHome()
        elseif v == "stats" and self.showStatsView then
            self:showStatsView()
        elseif v == "recap" and self.showRecapView then
            self:showRecapView(entry.state and entry.state.mode, entry.state)
        elseif v == "calendar" and self.showCalendarView then
            self:showCalendarView(entry.state)
        elseif v == "in_progress" and self.showInProgressView then
            self:showInProgressView(entry.state)
        elseif v == "habits" and self.showHabitsView then
            self:showHabitsView()
        elseif v == "files" then
            -- File browser (calendar also opens from its menu)
            config.mode = entry.state and entry.state.mode or config.mode
            saveConfig()
            self:showFiles(false)
        elseif self.isGridView and self:isGridView(v) and self.showGridView then
            self:showGridView(v, entry.state)
        elseif type(fallback) == "function" then
            fallback()
        else
            self:showHome()
        end
    end)
    self._restoring_back = nil
    if not ok then logger.warn("Aire/Nav: error volviendo atrás:", err) end
end

function Aire:showHome()
    if not self._restoring_back then self:clearBackStack() end
    if self.view ~= "home" then
        self._w_random = nil
        -- Statuses, history, or stats may have changed from another
        -- tab: widgets reload their data
        if self.invalidateWidgetData then self:invalidateWidgetData() end
    end
    if config.mode ~= "library" then
        config.mode = "library"
        saveConfig()
    end
    if self.closeGridViews then self:closeGridViews(true) end
    if self.closeStatsView then self:closeStatsView() end
    self.view = "home"
    self:apply()
    UIManager:setDirty(self.ui, "flashui")
end

function Aire:showFiles(go_home_dir)
    self.view = "files"
    self:apply()
    if go_home_dir and self.ui.file_chooser then
        self.ui.file_chooser:changeToPath(filemanagerutil.getHomeFolder())
    end
    UIManager:setDirty(self.ui, "flashui")
end

function Aire:showExplorer()
    self:clearBackStack()
    if self.closeGridViews then self:closeGridViews() end
    if config.mode ~= "explorer" then
        config.mode = "explorer"
        saveConfig()
    end
    self:showFiles(false)
end


function Aire:onSuspend()
    self._suspended = true
    self:unscheduleTick()
end

function Aire:onResume()
    self._suspended = false
    if self.invalidateLibraryCache then self:invalidateLibraryCache() end
    self:refreshHeader()
end

function Aire:onCloseWidget()
    self._aire_closed = true
    self:unscheduleTick()
    if self.cancelWidgetRefresh then self:cancelWidgetRefresh() end
    if self.cancelUpdateCheck then self:cancelUpdateCheck() end
    if self.closeGridViews then self:closeGridViews() end
    if self.closeStatsView then self:closeStatsView() end
    if self.freeWidgetCovers then self:freeWidgetCovers() end
end

---------------------------------------------------------------------------
-- Menu (File browser settings)
---------------------------------------------------------------------------
-- Tests (screen gallery, devtools.lua): mounts a plugin view with
-- test data as a standalone widget, without changing the file browser view.
-- When closing the gallery, finishViewSnapshots() must be called.
function Aire:buildViewSnapshot(view)
    local saved = { view = self.view, demo = config.demo, demo_stats = config.demo_stats,
                    demo_widgets = config.demo_widgets, edit = self._widgets_edit, cal = self._cal, recap = self._recap }
    if not self._aire_snapshot_active then
        self._aire_snapshot_active = true
        if self.closeGridViews then self:closeGridViews() end
        self._gv = nil -- reload views with test data
    end
    config.demo, config.demo_stats, config.demo_widgets = true, true, true
    self._widgets_edit = nil
    self.view = view
    local ok, res = pcall(function()
        if view == "home" then return self:buildHome() end
        if view == "stats" and self.buildStatsView then return self:buildStatsView() end
        if view == "calendar" and self.buildCalendarView then self._cal = nil; return self:buildCalendarView() end
        if view == "habits" and self.buildHabitsView then return self:buildHabitsView() end
        if (view == "recap_month" or view == "recap_year") and self.buildRecapView then
            local now = os.date("*t")
            self._recap = { mode = view == "recap_year" and "year" or "month", year = now.year, month = now.month }
            return self:buildRecapView()
        end
        if self.isGridView and self:isGridView(view) and self.buildGridView then return self:buildGridView(view) end
    end)
    self.view, config.demo, config.demo_stats, config.demo_widgets = saved.view, saved.demo, saved.demo_stats, saved.demo_widgets
    self._widgets_edit, self._cal, self._recap = saved.edit, saved.cal, saved.recap
    if not ok then logger.warn("Aire/DevTools: no se pudo montar la vista", view, res) return nil end
    return res
end

function Aire:finishViewSnapshots()
    if not self._aire_snapshot_active then return end
    self._aire_snapshot_active = nil
    if self.closeGridViews then self:closeGridViews() end
    self._gv = nil -- datos reales otra vez
    self:apply()
    UIManager:setDirty(self.ui, "full")
end

Aire.load_ms = time.to_ms(time.monotonic() - load_start)
logger.dbg("Aire: cargado en", Aire.load_ms, "ms")

return Aire
