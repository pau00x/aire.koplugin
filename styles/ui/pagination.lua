--[[
    aire.koplugin/styles/ui/pagination.lua
    Dot pagination across KOReader (Menu, KeyValuePage, TouchMenu, calendar, vocabulary) and gray notice in empty lists.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua).
--]]

local B = ...
local uiOpt = B.uiOpt
local getUpValue = B.getUpValue
local safePluginPatch = B.safePluginPatch
local Device = require("device")
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local KeyValuePage = require("ui/widget/keyvaluepage")
local Menu = require("ui/widget/menu")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TouchMenu = require("ui/widget/touchmenu")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"

-- stylua: ignore start
local DOT_PAGINATION            = uiOpt("dots")   -- enable global dot pagination
local TOUCHMENU_DOTS            = 6      -- max dots in dropdown menu footer
local BAR_HEIGHT                = package.loaded.aire_screen.METRICS.DOTS_H -- indicator height
local EMPTY_LIST_MESSAGE        = true   -- centered gray notice in empty lists (History, collections…)
-- stylua: ignore end

--===========================================================================
-- 2) GLOBAL DOT PAGINATION (NO TOUCH ZONES)
--===========================================================================
if DOT_PAGINATION and not Menu._dot_pagination_patched then
    Menu._dot_pagination_patched = true

    -- Page dots: shared piece (ui/screen.lua), same one used by
    -- the Library grid and ui/pages.lua
    local DotPager = package.loaded.aire_screen.Pager
    Menu._aire_dot_pager_cls = DotPager

    -- Dots footer (ui/screen.lua): full-screen views without dock
    -- (in reader…) leave the same bottom gap as up to the dock
    local AireScreen = package.loaded.aire_screen
    local function wantsBottomGap(w)
        if w._aire_has_dock or w.is_popout or w.name == "filemanager" then return false end
        return w.covers_fullscreen or (w.dimen and w.dimen.h and w.dimen.h >= Screen:getHeight()) or false
    end
    local function dotsFooter(w)
        if not w._dot_footer then w._dot_footer = AireScreen.pagerFooter(w._dot_pager, not wantsBottomGap(w)) end
        -- Dots width changes with page count: re-measure
        if w._dot_footer ~= w._dot_pager and w._dot_footer.resetLayout then w._dot_footer:resetLayout() end
        return w._dot_footer
    end

    local function replaceGroupWithDots(group, pager)
        if not group then return end
        for i = #group, 1, -1 do
            group[i] = nil
        end
        group[1] = pager
        if group.resetLayout then group:resetLayout() end
    end

    -- 2.1) Menu (File browser, History, Collections, TOC, Bookmarks, Search…)
    local function installMenuDots(menu)
        if not menu or not menu.page_info then return end
        if not menu._dot_pager then
            local h = Screen:scaleBySize(BAR_HEIGHT)
            menu._dot_pager = DotPager:new{
                height = h,
                get_state = function()
                    if not menu.item_table or #menu.item_table == 0 then return 1, 1 end
                    return menu.page or 1, menu.page_num or 1
                end,
            }
        end
        local footer = dotsFooter(menu)
        if menu.page_info[1] ~= footer or #menu.page_info > 1 then
            replaceGroupWithDots(menu.page_info, footer)
        else
            menu.page_info:resetLayout()
        end
    end

    -- With dots, the default "No items" is no longer shown: an empty list
    -- shows a gray notice centered in the list area.
    local K = require("gettext")
    local EMPTY_BY_TITLE = {
        [K("Table of contents")] = _("This book has no table of contents"),
        [K("Folder shortcuts")] = _("The folders you add to shortcuts appear here"),
        [require("ffi/util").template(K("Bookmarks (%1)"), 0)] = _("No bookmarks in this book"),
    }
    local function emptyListText(menu)
        if menu.empty_text then return menu.empty_text end
        if menu.name == "history" then
            local m = menu._manager
            if m and (m.search_string or m.selected_collections or (m.filter and m.filter ~= "all")) then
                return _("No book matches the filter")
            end
            return _("You have not opened any book yet")
        elseif menu.name == "collections" then
            return _("This collection is empty")
        elseif menu.genItemTableFromPath then -- FileChooser
            return _("Empty folder")
        -- KOReader lists, by title: what is missing
        elseif EMPTY_BY_TITLE[menu.title or ""] then
            return EMPTY_BY_TITLE[menu.title]
        end
        return _("No items")
    end

    local function showEmptyMessage(menu)
        if menu.item_table and #menu.item_table > 0 then return end
        local group = menu.item_group
        if not group or #group > 0 then return end -- already has items (or notice is already shown)
        local w = (menu.item_dimen and menu.item_dimen.w) or (menu.inner_dimen and menu.inner_dimen.w)
        local h = menu.available_height
        if not h and menu.inner_dimen then
            -- Cover modes (CoverBrowser) do not set available_height
            h = menu.inner_dimen.h
                - ((menu.title_bar and not menu.no_title) and menu.title_bar:getHeight() or 0)
                - (menu.page_return_arrow and menu.page_return_arrow:getSize().h or 0)
        end
        if not w or not h or h <= 0 then return end
        table.insert(group, CenterContainer:new{
            dimen = Geom:new{ w = w, h = h },
            TextBoxWidget:new{
                text = emptyListText(menu),
                face = Font:getFace("cfont", 15),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                alignment = "center",
                width = math.floor(w * 0.8),
            },
        })
        group:resetLayout()
        if menu.content_group and menu.content_group.resetLayout then
            menu.content_group:resetLayout()
        end
    end

    safeWrap(Menu, "init", function(orig_Menu_init, self, ...)
        orig_Menu_init(self, ...)
        installMenuDots(self)
    end, TAG)

    -- Both Menu:updateItems and CoverMenu:updateItems (mosaic/list with
    -- covers) call updatePageInfo right after populating item_group.
    safeWrap(Menu, "updatePageInfo", function(orig_Menu_updatePageInfo, self, select_number)
        orig_Menu_updatePageInfo(self, select_number)
        installMenuDots(self)
        if EMPTY_LIST_MESSAGE then
            local ok, err = pcall(showEmptyMessage, self)
            if not ok then logger.warn("Aire/UI: aviso de lista vacía:", err) end
        end
    end, TAG)

    -- 2.2) KeyValuePage (Book information, Stats, System status…)
    local function installKeyValueDots(kvp)
        if not kvp or not kvp.page_info then return end
        if not kvp._dot_pager then
            -- Same height as the rest (previously KOReader's taller footer:
            -- dots sat higher up)
            kvp._dot_pager = DotPager:new{
                height = Screen:scaleBySize(BAR_HEIGHT),
                get_state = function()
                    return kvp.show_page or 1, kvp.pages or 1
                end,
            }
        end
        local footer = dotsFooter(kvp)
        if kvp.page_info[1] ~= footer or #kvp.page_info > 1 then
            replaceGroupWithDots(kvp.page_info, footer)
        else
            kvp.page_info:resetLayout()
        end
    end

    safeWrap(KeyValuePage, "_populateItems", function(orig_KeyValuePage_populateItems, self, ...)
        orig_KeyValuePage_populateItems(self, ...)
        installKeyValueDots(self)
    end, TAG)

    -- 2.3) TouchMenu (top dropdown menus with more than 1 page)
    safeWrap(TouchMenu, "updateItems", function(orig_TouchMenu_updateItems, self, target_page, target_item_id)
        orig_TouchMenu_updateItems(self, target_page, target_item_id)
        if not self.page_info then return end
        if not self._dot_pager then
            local h = (self.footer and self.footer:getSize().h) or Screen:scaleBySize(BAR_HEIGHT)
            self._dot_pager = DotPager:new{
                height = h,
                max_dots = TOUCHMENU_DOTS,
                get_state = function()
                    return self.page or 1, self.page_num or 1
                end,
            }
        end
        if self.page_info[1] ~= self._dot_pager or #self.page_info > 1 then
            replaceGroupWithDots(self.page_info, self._dot_pager)
        else
            self.page_info:resetLayout()
        end
    end, TAG)

    -- Exported on Menu: styles/plugins/vocabbuilder.lua applies it to the class when
    -- found (on plugin load or, if not, when opening vocabulary)
    local function patchVocabFooter(VocabularyBuilderWidget)
        if type(VocabularyBuilderWidget) ~= "table" or VocabularyBuilderWidget._dot_pager_patched then return end
        VocabularyBuilderWidget._dot_pager_patched = true

        safeWrap(VocabularyBuilderWidget, "refreshFooter", function(orig_refreshFooter, self, ...)
            orig_refreshFooter(self, ...)
            if not self.page_info or #self.page_info < 7 then return end
            local center_w = 4 * (self.footer_button_width or 0) + (self.footer_center_width or 0)
            local first_item = self.page_info[1]
            local last_item = self.page_info[#self.page_info]
            -- Same height as other lists; taller only if sync or search
            -- buttons are present (otherwise sides have 0-height spacers)
            local h = Screen:scaleBySize(BAR_HEIGHT)
            for _i, side in ipairs({ first_item, last_item }) do
                local ok, sz = pcall(side.getSize, side)
                if ok and sz and sz.h > h then h = sz.h end
            end
            if not self._dot_pager then
                self._dot_pager = DotPager:new{
                    height = h,
                    get_state = function()
                        return self.show_page or 1, self.pages or 1
                    end,
                }
            else
                self._dot_pager.height = h
            end
            for i = #self.page_info, 1, -1 do
                self.page_info[i] = nil
            end
            -- Below, same gap to edge as other dockless screens
            -- (ui/screen.lua); side buttons at top
            local has_dock = self._aire_has_dock
            local bottom = has_dock and 0 or Screen:scaleBySize(AireScreen.METRICS.DOTS_BOTTOM)
            self.page_info.align = "top"
            self.page_info[1] = first_item
            self.page_info[2] = CenterContainer:new{
                dimen = Geom:new{ w = center_w, h = h + bottom },
                AireScreen.pagerFooter(self._dot_pager, has_dock),
            }
            self.page_info[3] = last_item
            self.page_info:resetLayout()
        end, TAG)
    end
    Menu._aire_patch_vocab_footer = patchVocabFooter

    safePluginPatch("vocabbuilder", function(plugin)
        local orig = plugin and (plugin._aire_orig_onShowVocabBuilder or plugin.onShowVocabBuilder)
        patchVocabFooter(getUpValue(orig, "VocabularyBuilderWidget"))
    end)
end
