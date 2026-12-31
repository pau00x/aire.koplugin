--[[
    aire.koplugin/styles/ui/touchmenu.lua
    Top menu (TouchMenu): submenus with chevron and gray value, tabs, footer with time and battery, soft separators.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua).
--]]

local B = ...
local liveRect = B.liveRect
local getUpValue = B.getUpValue
local TouchMenuItem = B.TouchMenuItem
local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TouchMenu = require("ui/widget/touchmenu")
local logger = require("logger")
local userpatch = require("userpatch")
local util = require("util")
local _ = require("gettext")
local Screen = Device.screen

-- stylua: ignore start
local SUBMENU_CHEVRON           = true   -- enable "Name        value ›" in TouchMenu
local SHOW_VALUE_ON_RIGHT       = true   -- false: only move chevron, without splitting value
local MAX_VALUE_CHARS           = 24     -- longer values are not split
local CHEVRON_SCALE             = 0.55   -- chevron size relative to text height
local MENU_SIDE_INSET = B.MENU_SIDE_INSET
local CLEAN_TOUCH_MENU          = true   -- footer "14:32 · 85%" in gray and soft separators
local SHEET_MARGIN = B.SHEET_MARGIN
local SHEET_RADIUS = B.SHEET_RADIUS
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"
-- stylua: ignore end

--===========================================================================
-- 3) SUBMENUS WITH THIN CHEVRON AND GRAY VALUE ON THE RIGHT
--===========================================================================
if SUBMENU_CHEVRON then
    if not TouchMenuItem then logger.warn("Aire/UI: no se encontró TouchMenuItem (chevron desactivado)") end
    if TouchMenuItem and not TouchMenuItem._submenu_chevron then
        TouchMenuItem._submenu_chevron = true
        local orig_getMenuText, getMenuText_idx = getUpValue(TouchMenuItem.init, "getMenuText")
        if orig_getMenuText then
            local split_values = setmetatable({}, { __mode = "k" })
            local in_item_init = false

            local function hasSubmenu(item)
                return item.sub_item_table ~= nil or item.sub_item_table_func ~= nil
            end

            -- Submenus with more than an option list, whose KOReader text
            -- is already "Name: value" (Font, Style tweaks)
            local VALUE_IN_TEXT = { change_font = true, typography = true }
            local STAR = "\226\152\133" -- ★: default option (only inside the submenu)

            local function getMenuTextNoArrow(item)
                if not hasSubmenu(item) then
                    return orig_getMenuText(item)
                end
                local text = item.text_func and item.text_func() or item.text or ""
                if not in_item_init then
                    return text
                end
                split_values[item] = nil
                -- Text next to arrow ONLY if the submenu is a selector (radio
                -- options) and one is selected: then show which. Otherwise,
                -- all text stays on the left.
                local selected
                if type(item.sub_item_table) == "table" then
                    for _i, sub in ipairs(item.sub_item_table) do
                        if type(sub) == "table" and sub.radio then
                            local ok_c, on = true, sub.checked
                            if sub.checked_func then ok_c, on = pcall(sub.checked_func) end
                            if ok_c and on then
                                -- (not shown when option is disabled: would look active)
                                local ok_e, enabled = true, sub.enabled
                                if sub.enabled_func then ok_e, enabled = pcall(sub.enabled_func) end
                                if ok_e and enabled ~= false and (enabled or not sub.enabled_func) then
                                    selected = sub.text_func and sub.text_func() or sub.text
                                end
                                break
                            end
                        end
                    end
                end
                if SHOW_VALUE_ON_RIGHT and (selected or VALUE_IN_TEXT[item.id]) then
                    local name, value = text:match("^(.-):%s+(.+)$")
                    if not name then name, value = text, selected end
                    if value then value = value:gsub("%s*%(?" .. STAR .. "%)?%s*$", "") end
                    if name and name ~= "" and value then
                        local chars = util.splitToChars(value)
                        if chars and #chars <= MAX_VALUE_CHARS then
                            -- Capitalized, like panel options
                            -- (short units like "mm" stay unchanged)
                            split_values[item] = #chars > 3 and package.loaded.aire_ui.capitalize(value) or value
                            return name
                        end
                    end
                end
                return text
            end
            userpatch.replaceUpValue(TouchMenuItem.init, getMenuText_idx, getMenuTextNoArrow)

            local function findTextWidget(menu_item)
                local hg = menu_item.item_frame and menu_item.item_frame[1]
                if not hg then return nil end
                for _, w in ipairs(hg) do
                    if getmetatable(w) == TextWidget then return w end
                end
            end

            safeWrap(TouchMenuItem, "init", function(orig_tmi_init, self)
                in_item_init = true
                local ok, err = pcall(orig_tmi_init, self)
                in_item_init = false
                if not ok then error(err) end
                if not hasSubmenu(self.item) then return end

                local text_widget = findTextWidget(self)
                local face = (text_widget and text_widget.face) or self.face
                local line_h = text_widget and text_widget:getSize().h
                if not line_h or line_h <= 0 then
                    local probe = TextWidget:new{ text = "M", face = face }
                    line_h = probe:getSize().h
                    probe:free()
                end

                local chevron_size = math.max(8, math.floor(line_h * CHEVRON_SCALE))
                self._chevron = IconWidget:new{
                    icon = "chevron.right",
                    rotation_angle = BD.mirroredUILayout() and 180 or nil,
                    width = chevron_size,
                    height = chevron_size,
                    alpha = true,
                    dim = (self.isEnabled and not self:isEnabled()) or nil,
                }

                local value = split_values[self.item]
                if value then
                    self._value_widget = TextWidget:new{
                        text = value,
                        face = face,
                        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                        max_width = math.floor(self.dimen.w * 0.35),
                    }
                    if self._value_widget:isTruncated() then
                        self.text_truncated = true
                    end
                end

                local gap = Size.padding.default
                local edge = Screen:scaleBySize(MENU_SIDE_INSET)
                local reserved = chevron_size + gap + edge
                    + (self._value_widget and (self._value_widget:getSize().w + gap) or 0)
                if text_widget then
                    -- left margin + checkbox width (checkmark_tap_width
                    -- = checkbox + 2 × padding.default)
                    local left_used = edge + math.max(0, (self.checkmark_tap_width or 0) - 2 * Size.padding.default)
                    local available = self.dimen.w - left_used - reserved
                    if text_widget:getSize().w > available and available > 0 then
                        text_widget:setMaxWidth(available)
                        if text_widget:isTruncated() then
                            self.text_truncated = true
                        end
                    end
                end
            end, TAG)

            safeWrap(TouchMenuItem, "paintTo", function(orig_tmi_paintTo, self, bb, x, y)
                orig_tmi_paintTo(self, bb, x, y)
                if not self._chevron then return end
                local w, h = self.dimen.w, self.dimen.h
                local gap = Size.padding.default
                local edge = Screen:scaleBySize(MENU_SIDE_INSET)
                local cs = self._chevron:getSize()
                local mirrored = BD.mirroredUILayout()

                local cx = mirrored and (x + edge) or (x + w - edge - cs.w)
                self._chevron:paintTo(bb, cx, y + math.floor((h - cs.h) / 2))

                if self._value_widget then
                    local vs = self._value_widget:getSize()
                    local vx = mirrored and (cx + cs.w + gap) or (cx - gap - vs.w)
                    self._value_widget:paintTo(bb, vx, y + math.floor((h - vs.h) / 2))
                end
            end, TAG)

            safeWrap(TouchMenuItem, "free", function(orig_tmi_free, self, ...)
                if self._value_widget then self._value_widget:free(); self._value_widget = nil end
                if self._chevron then self._chevron:free(); self._chevron = nil end
                if orig_tmi_free then return orig_tmi_free(self, ...) end
            end, TAG)
        end
    end
end

--===========================================================================
-- 7) CLEANER TOP DROPDOWN MENU (TOUCHMENU)
--===========================================================================
if CLEAN_TOUCH_MENU and not TouchMenu._clean_style_patched then
    TouchMenu._clean_style_patched = true

    -- Menu text like the rest of the plugin (sheet rows: cfont 15,
    -- height 44; secondary text: 13). Uses TouchMenuItem captured at the
    -- top of the file: looking it up again in TouchMenu.updateItems
    -- returned nil (section 2.3 already wrapped it) and the menu kept
    -- KOReader's font (smallinfofont 22), much larger than everything else.
    if TouchMenuItem then
        TouchMenuItem.face = Font:getFace("cfont", 15)
        -- Side margin of each row: checkbox (or text) starts at
        -- MENU_SIDE_INSET from the edge, matching separators, footer arrow,
        -- and power button. KOReader used padding.default (5).
        if not TouchMenuItem._aire_side_inset then
            TouchMenuItem._aire_side_inset = true
            safeWrap(TouchMenuItem, "init", function(orig_tmi_init_inset, self)
                orig_tmi_init_inset(self)
                local f = self.item_frame
                if not (f and self.dimen) then return end
                local edge = Screen:scaleBySize(MENU_SIDE_INSET)
                f.padding_left = edge
                f.padding_right = edge
                -- Indent only on rows with checkbox: KOReader reserves checkbox
                -- space on ALL rows, so checkboxless labels were indented
                -- inward. Without a checkbox (no checked_func)
                -- the gap is removed and text starts at the margin.
                local hg = f[1]
                local mark_w = 0
                if hg and hg[1] then
                    if self.item.checked_func then
                        mark_w = hg[1]:getSize().w
                    else
                        hg[1] = HorizontalSpan:new{ width = 0 }
                        hg:resetLayout()
                    end
                end
                -- Text width: up to right margin, or up to the gray value
                -- and › arrow if present (painted by section 3)
                local right = edge
                if self._chevron then
                    right = right + self._chevron:getSize().w + Size.padding.default
                    if self._value_widget then
                        right = right + self._value_widget:getSize().w + Size.padding.default
                    end
                end
                local max_w = self.dimen.w - edge - mark_w - right
                if max_w > 0 then
                    for _, w in ipairs(hg or {}) do
                        if getmetatable(w) == TextWidget then
                            w:setMaxWidth(max_w)
                            self.text_truncated = w:isTruncated() or nil
                        end
                    end
                end
            end, TAG)
        end
    else
        logger.warn("Aire/UI: no se encontró TouchMenuItem (tamaño de letra del menú sin cambiar)")
    end

    safeWrap(TouchMenu, "init", function(orig_TouchMenu_init, self)
        local m = Screen:scaleBySize(SHEET_MARGIN)
        local r = Screen:scaleBySize(SHEET_RADIUS)
        local bw = Size.border.thin
        self.padding = 0
        self.bordersize = bw
        self.width = Screen:getWidth() - 2 * m - 2 * bw
        self.split_color = Blitbuffer.COLOR_LIGHT_GRAY
        self.split_height = Size.line.thin
        self.item_height = Screen:scaleBySize(44) -- same as sheet rows
        self.fface = Font:getFace("cfont", 13)    -- footer (time · battery), like gray text
        orig_TouchMenu_init(self)
        if self.bar then
            if self.bar[1] then
                self.bar[1].background = nil
                self.bar[1].bordersize = 0
            end
            if self.bar.bar_sep then
                self.bar.bar_sep.dimen.h = Size.line.thin
                self.bar.bar_sep.background = Blitbuffer.COLOR_LIGHT_GRAY
                self.bar.bar_sep.empty_segments = nil
            end
            if self.bar.icon_seps then
                for _, sep in ipairs(self.bar.icon_seps) do
                    sep.paintTo = function() end
                end
            end
            if self.bar.icon_widgets and self.bar.bar_icon_group then
                -- Tabs: KOReader distributes icons with separators and a stretch
                -- gap before the last one, sized for its button size.
                -- Here the whole row is rebuilt: N equal cells, each with
                -- its centered pill, fitting touch zone (dimen) and
                -- IconButton flash (padding_left / padding_top) to the cell.
                local Widget = require("ui/widget/widget")
                local bar_ref = self.bar
                local tabs = self.tab_item_table or {}
                local n = #bar_ref.icon_widgets
                local side = Screen:scaleBySize(8)
                local avail = (bar_ref.width or self.width) - 2 * side
                local slot_w = math.floor(avail / math.max(1, n))
                local extra = avail - slot_w * n
                local icon_sz = Screen:scaleBySize(24)
                local pill_w = math.min(Screen:scaleBySize(56), slot_w - Screen:scaleBySize(4))
                local pill_h = Screen:scaleBySize(38)
                local pill_r = Screen:scaleBySize(10)
                local vpad = Screen:scaleBySize(6)
                local slot_h = pill_h + 2 * vpad
                -- General appbar.* replacements live in core/icons.lua.
                -- Only the top-menu contextual exception stays here:
                --   appbar.filebrowser with remember == false (return to library):
                --   Library icon if the book was opened from the Home screen
                --   (Library mode) and folder icon if opened from the file browser.
                local back_icon = "aire.folder"
                local aire_cfg = G_reader_settings:readSetting("aire")
                if type(aire_cfg) == "table" and aire_cfg.enabled ~= false
                        and (aire_cfg.mode or "library") == "library" then
                    back_icon = "aire.library"
                end

                local group = bar_ref.bar_icon_group
                for i = #group, 1, -1 do group[i] = nil end -- no free: IconButton instances are reused
                table.insert(group, HorizontalSpan:new{ width = side + math.floor(extra / 2) })
                for idx, ib in ipairs(bar_ref.icon_widgets) do
                    local tab = tabs[idx]
                    local icon_name = (ib.image and ib.image.icon) or ib.icon
                    if icon_name == "appbar.filebrowser" and tab and tab.remember == false then
                        icon_name = back_icon
                    end
                    if ib.image and ib.image.free then ib.image:free() end
                    local iw = IconWidget:new{ icon = icon_name, width = icon_sz, height = icon_sz, alpha = true }
                    ib.image = iw
                    local icon_holder = Widget:new{
                        dimen = Geom:new{ w = icon_sz, h = icon_sz },
                        getSize = function() return Geom:new{ w = icon_sz, h = icon_sz } end,
                        paintTo = function(_self, bb, x, y)
                            if ib._aire_active then
                                bb:paintRect(x, y, icon_sz, icon_sz, Blitbuffer.COLOR_WHITE)
                                iw:paintTo(bb, x, y)
                                bb:invertRect(x, y, icon_sz, icon_sz)
                            else
                                iw:paintTo(bb, x, y)
                            end
                        end,
                        free = function() iw:free() end,
                    }
                    local pill_box = FrameContainer:new{
                        width = pill_w,
                        height = pill_h,
                        bordersize = 0,
                        padding = 0,
                        radius = pill_r,
                        background = Blitbuffer.COLOR_WHITE,
                        CenterContainer:new{
                            dimen = Geom:new{ w = pill_w, h = pill_h },
                            icon_holder,
                        },
                    }
                    ib._aire_pill_box = pill_box
                    ib[1] = CenterContainer:new{
                        dimen = Geom:new{ w = slot_w, h = slot_h },
                        pill_box,
                    }
                    -- Tap flash: IconButton inverts self.image at
                    -- (dimen.x + padding_left, dimen.y + padding_top)
                    ib.padding_left = math.floor((slot_w - pill_w) / 2) + math.floor((pill_w - icon_sz) / 2)
                    ib.padding_right = slot_w - icon_sz - ib.padding_left
                    ib.padding_top = math.floor((slot_h - pill_h) / 2) + math.floor((pill_h - icon_sz) / 2)
                    ib.padding_bottom = slot_h - icon_sz - ib.padding_top
                    -- Touch zone = entire cell. Same table as its gesture
                    -- range, so it is mutated in place (not replaced).
                    if ib.dimen then
                        ib.dimen.w, ib.dimen.h = slot_w, slot_h
                    else
                        ib.dimen = Geom:new{ x = 0, y = 0, w = slot_w, h = slot_h }
                    end
                    table.insert(group, ib)
                end
                group:resetLayout()
                -- Line under tabs: same side margin as row
                -- separators (KOReader draws it edge to edge)
                local vg_bar = bar_ref[1] and bar_ref[1][1]
                local sep = bar_ref.bar_sep
                if vg_bar and sep and sep.dimen and vg_bar[2] == sep then
                    local edge = Screen:scaleBySize(MENU_SIDE_INSET)
                    local total_w = bar_ref.width or self.width
                    sep.dimen.w = total_w - 2 * edge
                    vg_bar[2] = HorizontalGroup:new{
                        HorizontalSpan:new{ width = edge },
                        sep,
                        HorizontalSpan:new{ width = edge },
                    }
                end
                if vg_bar and vg_bar.resetLayout then
                    vg_bar:resetLayout()
                end
                bar_ref.height = slot_h
                if bar_ref.dimen then bar_ref.dimen.h = slot_h end

                local function styleTabs(active_idx)
                    if bar_ref.bar_sep then bar_ref.bar_sep.empty_segments = nil end
                    for idx, ib in ipairs(bar_ref.icon_widgets) do
                        local act = (idx == active_idx)
                        ib._aire_active = act
                        if ib._aire_pill_box then
                            ib._aire_pill_box.background = act and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
                        end
                    end
                end
                for idx, ib in ipairs(bar_ref.icon_widgets) do
                    local orig_cb = ib.callback
                    local tab = tabs[idx]
                    ib.callback = function()
                        if orig_cb then orig_cb() end
                        -- Action-only tabs (return to library)
                        -- are not highlighted: KOReader does not remember them either
                        if not (tab and tab.remember == false) then styleTabs(idx) end
                    end
                end
                styleTabs(self.cur_tab or self.last_index or 1)
            end
        end
        if self.menu_frame then
            self.menu_frame.bordersize = bw
            self.menu_frame.color = Blitbuffer.COLOR_BLACK
            self.menu_frame.background = Blitbuffer.COLOR_WHITE
            self.menu_frame.radius = r
            self.menu_frame.padding = 0
            self.menu_frame.padding_top = Screen:scaleBySize(6)
            self.menu_frame.padding_bottom = Screen:scaleBySize(6)
        end
        if self.device_info then
            local pwr_sz = Screen:scaleBySize(28)
            local pwr_btn = FrameContainer:new{
                width = pwr_sz,
                height = pwr_sz,
                bordersize = Size.border.thin,
                color = Blitbuffer.COLOR_BLACK,
                radius = Screen:scaleBySize(7),
                padding = 0,
                CenterContainer:new{
                    dimen = Geom:new{ w = pwr_sz - 2 * Size.border.thin, h = pwr_sz - 2 * Size.border.thin },
                    IconWidget:new{ icon = "aire.power", width = Screen:scaleBySize(18), height = Screen:scaleBySize(18), alpha = true },
                },
            }
            local InputContainer = require("ui/widget/container/inputcontainer")
            local GestureRange = require("ui/gesturerange")
            local pwr_ic = InputContainer:new{ pwr_btn }
            pwr_ic.ges_events = {
                AireTap = { GestureRange:new{
                    ges = "tap",
                    range = function()
                        local d = pwr_ic.dimen
                        if not d then return Geom:new{ x = 0, y = 0, w = 0, h = 0 } end
                        local p = Screen:scaleBySize(6)
                        return Geom:new{ x = d.x - p, y = d.y - p, w = d.w + 2 * p, h = d.h + 2 * p }
                    end,
                } },
            }
            pwr_ic.onAireTap = function()
                self:closeMenu()
                local UIManager = require("ui/uimanager")
                UIManager:nextTick(function()
                    -- Power sheet is exported by main.lua on the FileManager
                    -- module, so it also works inside the reader (previously it
                    -- sent a "ShowPowerDialog" event that KOReader does not have)
                    local FM = require("apps/filemanager/filemanager")
                    if FM.aire_showPowerSheet then
                        local ok, err = pcall(FM.aire_showPowerSheet)
                        if not ok then logger.warn("Aire/UI: error en el menú de encendido:", err) end
                    else
                        logger.warn("Aire/UI: menú de encendido no disponible")
                    end
                end)
                return true
            end
            table.insert(self.device_info, pwr_ic)
            table.insert(self.device_info, HorizontalSpan:new{ width = Screen:scaleBySize(MENU_SIDE_INSET) }) -- right margin, same as rows
            if self.device_info.resetLayout then self.device_info:resetLayout() end
        end
        if self.footer and self.footer[1] and self.footer[1][1] and self.footer[1][1].setIcon then
            -- Footer ↑ arrow at the same margin as rows (KOReader inset it
            -- 3.3 % of width). setIcon rebuilds the button with this padding.
            -- Size 24 like tab icons (KOReader draws it at 40 and
            -- with the SVG stroke it looked much thicker); vertical padding
            -- preserves the original button's height and touch zone.
            local up = self.footer[1][1]
            local up_sz = Screen:scaleBySize(24)
            local up_vpad = math.max(0, math.floor(((up.height or up_sz) - up_sz) / 2))
            up.width, up.height = up_sz, up_sz
            up.padding_left = Screen:scaleBySize(MENU_SIDE_INSET)
            up.padding_right = Screen:scaleBySize(MENU_SIDE_INSET)
            up.padding_top, up.padding_bottom = up_vpad, up_vpad
            up.icon = nil -- so setIcon rebuilds the button at the new size
            up:setIcon("aire.chevron.up")
        end
        -- Row separators: same side margin as content
        local sl = self.split_line
        if sl and sl[1] and sl[2] and sl[3] and sl[2].dimen and self.item_width then
            local edge = Screen:scaleBySize(MENU_SIDE_INSET)
            sl[1].width = edge
            sl[3].width = edge
            sl[2].dimen.w = self.item_width - 2 * edge
            if sl.resetLayout then sl:resetLayout() end
        end
        if self[1] then
            self[1] = FrameContainer:new{
                bordersize = 0,
                padding = 0,
                padding_top = m,
                self[1],
            }
        end
    end, TAG)

    local datetime = require("datetime")
    local function cleanTimeInfoText()
        local txt = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
        if Device:hasBattery() then
            txt = BD.wrap(txt) .. " · " .. BD.wrap(Device:getPowerDevice():getCapacity() .. " %")
        end
        return txt
    end

    safeWrap(TouchMenu, "updateItems", function(prev_TouchMenu_updateItems, self, target_page, target_item_id)
        prev_TouchMenu_updateItems(self, target_page, target_item_id)
        if self.dimen then
            self.dimen.w = Screen:getWidth()
            self.dimen.h = (self[1] and self[1]:getSize().h) or self.dimen.h
        end
        local ti = self.time_info
        if ti and ti.text then
            -- Rebuild "14:32 · 85%" text (without "⌁" or battery icon) in gray and smaller
            local face_changed = ti.text_font_size ~= 13 or ti.text_font_face ~= "cfont"
            ti.text_font_face = "cfont"
            ti.text_font_size = 13
            local ok, txt = pcall(cleanTimeInfoText)
            if ok and (txt ~= ti.text or face_changed) then
                ti:setText(txt)
            elseif face_changed then
                ti:setText(ti.text)
            end
            if ti.label_widget then
                ti.label_widget.fgcolor = Blitbuffer.COLOR_DARK_GRAY
            end
            if face_changed and self.device_info and self.device_info.resetLayout then
                self.device_info:resetLayout()
            end
        end
    end, TAG)

    safeWrap(TouchMenu, "closeMenu", function(orig_close, self, ...)
        local res = orig_close and orig_close(self, ...)
        local UIManager = require("ui/uimanager")
        if self.show_parent and UIManager:isWidgetShown(self.show_parent) then
            UIManager:close(self.show_parent)
        end
        return res
    end, TAG)

    safeWrap(TouchMenu, "onTapCloseAllMenus", function(orig_TouchMenu_onTapClose, self, arg, ges_ev)
        local d = (self.menu_frame and self.menu_frame.dimen and liveRect(self.menu_frame)) or self.dimen
        if ges_ev and ges_ev.pos and (not d or ges_ev.pos:notIntersectWith(d)) then
            self:closeMenu()
            return true
        end
        if orig_TouchMenu_onTapClose then
            return orig_TouchMenu_onTapClose(self, arg, ges_ev)
        end
    end, TAG)
end
