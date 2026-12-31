--[[
    aire.koplugin/styles/ui/readermenu.lua
    Reader bottom menu (ConfigDialog) as bottom sheet, with Aire-styled controls and tabs.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua
    and what sheet_*.lua export).
--]]

local B = ...
local uiOpt = B.uiOpt
local getUpValue = B.getUpValue
local SHEET_MARGIN = B.SHEET_MARGIN
local SHEET_RADIUS = B.SHEET_RADIUS
local MENU_SIDE_INSET = B.MENU_SIDE_INSET
local SHEET_PAD = B.SHEET_PAD
local Device = require("device")
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local C_ = _.pgettext
local Screen = Device.screen
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"

--===========================================================================
-- 17) READER BOTTOM MENU (ConfigDialog) AS BOTTOM SHEET
--     Chosen design A: card inset SHEET_MARGIN from edges, thin
--     border and SHEET_RADIUS corners, tab name at top
--     left, options in the middle, and tabs at the bottom (like the dock), with
--     the active one in a black pill. Part 1: sheet and tabs; controls
--     (switches, bars) remain KOReader's.
--===========================================================================
do
    local ok_cd, ConfigDialog = pcall(require, "ui/widget/configdialog")
    if ok_cd and type(ConfigDialog) == "table" and not ConfigDialog._aire_sheet_style and uiOpt("reader_menu_sheet") then
        ConfigDialog._aire_sheet_style = true
        local BottomContainer = require("ui/widget/container/bottomcontainer")

        -- Name of each tab (KOReader has none: icon only)
        -- Tab icons (appbar.*) are resolved in core/icons.lua.
        local TAB_TITLES = {
            ["appbar.rotation"] = _("Orientation"),
            ["appbar.crop"]     = _("Margins"),
            ["appbar.pagefit"]  = _("Page fit"),
            ["appbar.pageview"] = _("Layout"),
            ["appbar.textsize"] = _("Text"),
            ["appbar.contrast"] = _("Contrast"),
            ["appbar.settings"] = _("More settings"),
        }

        -- Run fn pretending the screen is w wide: ConfigOption
        -- sizes labels and controls as a fraction of Screen:getWidth()
        local function withWidth(w, fn, ...)
            local had = rawget(Screen, "getWidth")
            Screen.getWidth = function() return w end
            local ok, err = pcall(fn, ...)
            Screen.getWidth = had
            if not ok then error(err, 0) end
        end

        local function styleSheet(self)
            local sw, sh = Screen:getWidth(), Screen:getHeight()
            local margin = Screen:scaleBySize(SHEET_MARGIN)
            local border = Size.border.thin
            local card_w = sw - 2 * margin
            local inner_w = card_w - 2 * border
            local edge = Screen:scaleBySize(MENU_SIDE_INSET)
            local options = self.config_options or {}
            local cur = options[self.panel_index] or {}

            -- Title: active tab name
            local title = TextWidget:new{
                text = TAB_TITLES[cur.icon] or "",
                face = Font:getFace("tfont", 15),
                fgcolor = Blitbuffer.COLOR_BLACK,
                max_width = inner_w - 2 * edge,
                padding = 0,
            }

            -- Tabs: equal cells with centered pill (like top menu)
            local items = self.config_menubar and self.config_menubar.menu_items or {}
            local n = #items
            local tabs = HorizontalGroup:new{ align = "center" }
            if n > 0 then
                local avail = inner_w - 2 * edge
                local slot_w = math.floor(avail / n)
                local extra = avail - slot_w * n
                local icon_sz = Screen:scaleBySize(24)
                local pill_w = math.min(Screen:scaleBySize(56), slot_w - Screen:scaleBySize(4))
                local pill_h = Screen:scaleBySize(38)
                local vpad = Screen:scaleBySize(4)
                local slot_h = pill_h + 2 * vpad
                table.insert(tabs, HorizontalSpan:new{ width = edge + math.floor(extra / 2) })
                for idx, ib in ipairs(items) do
                    local opt = options[idx] or {}
                    local icon_name = opt.icon or ib.icon
                    local active = (idx == self.panel_index)
                    if ib.image and ib.image.free then ib.image:free() end
                    local iw = IconWidget:new{ icon = icon_name, width = icon_sz, height = icon_sz, alpha = true }
                    ib.image = iw
                    local holder = WidgetContainer:new{
                        dimen = Geom:new{ w = icon_sz, h = icon_sz },
                        iw,
                    }
                    if active then
                        -- Icono blanco sobre negro: pintar sobre blanco e invertir
                        holder.paintTo = function(_self, bb, x, y)
                            bb:paintRect(x, y, icon_sz, icon_sz, Blitbuffer.COLOR_WHITE)
                            iw:paintTo(bb, x, y)
                            bb:invertRect(x, y, icon_sz, icon_sz)
                        end
                    end
                    ib[1] = CenterContainer:new{
                        dimen = Geom:new{ w = slot_w, h = slot_h },
                        FrameContainer:new{
                            width = pill_w, height = pill_h,
                            bordersize = 0, padding = 0,
                            radius = Screen:scaleBySize(10),
                            background = active and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                            CenterContainer:new{ dimen = Geom:new{ w = pill_w, h = pill_h }, holder },
                        },
                    }
                    -- IconButton flash and touch zone fitted to the cell
                    ib.padding_left = math.floor((slot_w - icon_sz) / 2)
                    ib.padding_right = slot_w - icon_sz - ib.padding_left
                    ib.padding_top = math.floor((slot_h - icon_sz) / 2)
                    ib.padding_bottom = slot_h - icon_sz - ib.padding_top
                    if ib.dimen then
                        ib.dimen.w, ib.dimen.h = slot_w, slot_h
                    else
                        ib.dimen = Geom:new{ x = 0, y = 0, w = slot_w, h = slot_h }
                    end
                    table.insert(tabs, ib)
                end
            end

            if self.config_panel then
                self.config_panel.padding = 0
                self.config_panel.padding_left, self.config_panel.padding_right = 0, 0
            end
            local content = VerticalGroup:new{
                align = "left",
                HorizontalSpan:new{ width = inner_w }, -- fixed width: sheet is always card_w wide
                VerticalSpan:new{ width = Screen:scaleBySize(SHEET_PAD) },
                HorizontalGroup:new{ HorizontalSpan:new{ width = edge }, title },
                -- Options panel at exact sheet width: ConfigPanel brings its
                -- own padding (padding.default on each side) and made the sheet 10 px
                -- wider, so BottomContainer shifted it to the left
                CenterContainer:new{
                    dimen = Geom:new{ w = inner_w, h = self.config_panel:getSize().h },
                    self.config_panel,
                },
                HorizontalGroup:new{
                    HorizontalSpan:new{ width = edge },
                    LineWidget:new{
                        dimen = Geom:new{ w = inner_w - 2 * edge, h = Size.line.thin },
                        background = Blitbuffer.COLOR_LIGHT_GRAY,
                    },
                },
                VerticalSpan:new{ width = Screen:scaleBySize(4) },
                tabs,
                VerticalSpan:new{ width = Screen:scaleBySize(6) },
            }
            self.dialog_frame = FrameContainer:new{
                bordersize = border,
                color = Blitbuffer.COLOR_BLACK,
                background = Blitbuffer.COLOR_WHITE,
                radius = Screen:scaleBySize(SHEET_RADIUS),
                padding = 0,
                width = card_w,
                content,
            }
            self[1] = BottomContainer:new{
                dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh - margin },
                self.dialog_frame,
            }
        end

        -----------------------------------------------------------------
        -- Part 2: controls. Only those created while building this
        -- menu (building_sheet); in other dialogs they stay KOReader's.
        -----------------------------------------------------------------
        local building_sheet = false
        local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

        -- Switches: thin black outline and chosen option in black
        -- (KOReader: outline and chosen in dark gray)
        local ok_ts, ToggleSwitch = pcall(require, "ui/widget/toggleswitch")
        if ok_ts and type(ToggleSwitch) == "table" and not ToggleSwitch._aire_sheet_style then
            ToggleSwitch._aire_sheet_style = true
            safeWrap(ToggleSwitch, "init", function(orig_ts_init, self, ...)
                local styled = building_sheet
                if styled then
                    self.fgcolor = BLACK
                    self.bgcolor = WHITE
                    -- Options capitalized, like other Aire buttons, and
                    -- using the same font across all: the size that fits the longest one
                    local texts = {}
                    self.font_size = self.font_size or 16
                    -- (Text direction in PDFs: KOReader's names do not fit)
                    local short = {
                        [_("LTR")] = C_("aire", "Left → right"),
                        [_("RTL")] = C_("aire", "Right → left"),
                        [_("TBRTL")] = C_("aire", "Vertical"),
                    }
                    for i, t in ipairs(self.toggle or {}) do
                        texts[i] = package.loaded.aire_ui.capitalize(short[t] or t)
                    end
                    self.toggle = texts
                    local cell = (self.width - 2 * (Size.padding.small + Size.border.thin))
                        / math.max(1, math.ceil(#texts / (self.row_count or 1))) - 2 * Size.border.thin - Size.padding.default
                    local longest
                    repeat
                        longest = 0
                        for _i, t in ipairs(texts) do
                            local tw = TextWidget:new{ text = t, bold = true, face = Font:getFace(self.font_face, self.font_size) }
                            longest = math.max(longest, tw:getWidth())
                            tw:free()
                        end
                        if longest > cell then self.font_size = self.font_size - 1 end
                    until longest <= cell or self.font_size <= 11
                end
                orig_ts_init(self, ...)
                if not styled or not self.toggle_frame then return end
                local fr = self.toggle_frame
                fr.color = BLACK
                local r_items = math.max(0, (fr.radius or 0) - (fr.padding or 0))
                for _, row in ipairs(self.toggle_content or {}) do
                    for _, cell in ipairs(row) do
                        cell.radius = r_items
                    end
                end
            end, TAG)
        end

        -- Value bars: rounded pills with thin black border; selected
        -- ones in dark gray (like plugin progress bars), default
        -- value with thick border. No "invert": on a rounded
        -- button it would paint the corners black.
        local ok_bp, ButtonProgressWidget = pcall(require, "ui/widget/buttonprogresswidget")
        if ok_bp and type(ButtonProgressWidget) == "table" and not ButtonProgressWidget._aire_sheet_style then
            ButtonProgressWidget._aire_sheet_style = true
            safeWrap(ButtonProgressWidget, "init", function(orig_bp_init, self, ...)
                if building_sheet then self._aire_sheet_ctl = true end
                return orig_bp_init(self, ...)
            end, TAG)
            safeWrap(ButtonProgressWidget, "update", function(orig_bp_update, self, ...)
                orig_bp_update(self, ...)
                if not self._aire_sheet_ctl or not self.buttonprogress_content then return end
                local r = Screen:scaleBySize(6)
                local vi = 0
                for _, w in ipairs(self.buttonprogress_content) do
                    local b = w
                    -- Thin gray style: selected button goes inside another frame
                    if type(b) == "table" and not b.frame and type(b[1]) == "table" and b[1].frame then b = b[1] end
                    if type(b) == "table" and b.frame then
                        local f = b.frame
                        local is_value = b.text == ""
                        local marked = false
                        if is_value then
                            vi = vi + 1
                            marked = vi <= (tonumber(self.position) or 0)
                        end
                        f.radius = r
                        f.invert = false
                        f.color = BLACK
                        f.bordersize = (is_value and vi == self.default_position) and Size.border.thick or Size.border.thin
                        f.background = marked and Blitbuffer.COLOR_DARK_GRAY or WHITE
                    end
                end
            end, TAG)
        end

        -----------------------------------------------------------------
        -- Part 3: tab contents (option rows)
        --   · labels on the left, cfont 15 (KOReader: 20, on the right)
        --   · letters / icons: chosen option in a pill (not underlined)
        --   · thin gray separators between rows, MENU_SIDE_INSET margin
        --   · row height: KOReader's (44 felt cramped)
        -----------------------------------------------------------------
        local ConfigPanel = getUpValue(ConfigDialog.update, "ConfigPanel")
        local ConfigOption = ConfigPanel and ConfigPanel.init and getUpValue(ConfigPanel.init, "ConfigOption")
        local OptionTextItem = ConfigOption and getUpValue(ConfigOption.init, "OptionTextItem")
        local OptionIconItem = ConfigOption and getUpValue(ConfigOption.init, "OptionIconItem")
        local LeftContainer_ = require("ui/widget/container/leftcontainer")
        local RightContainer_ = require("ui/widget/container/rightcontainer")

        -- Pill instead of underline: paint content on white and
        -- invert only its box, with the rounded pill around it
        local function pillPaint(uc, bb, x, y)
            local size = uc:getSize()
            if not uc.dimen then
                uc.dimen = Geom:new{ x = x, y = y, w = size.w, h = size.h }
            else
                uc.dimen.x, uc.dimen.y = x, y
            end
            local content = uc[1]
            local cs = content:getSize()
            local cy = y + math.floor((size.h - cs.h) / 2)
            local selected = not rawequal(uc.color, nil) and uc.color ~= WHITE
            if selected then
                local ph, pv = Screen:scaleBySize(4), Screen:scaleBySize(3)
                bb:paintRoundedRect(x - ph, cy - pv, cs.w + 2 * ph, cs.h + 2 * pv, BLACK, Screen:scaleBySize(8))
                bb:paintRect(x, cy, cs.w, cs.h, WHITE)
                -- (in black so inverting makes it white, even when
                -- disabled: KOReader paints it gray and it was unreadable)
                local fg, dim = content.fgcolor, content.dim
                if not rawequal(fg, nil) then content.fgcolor = BLACK end
                content.dim = false
                content:paintTo(bb, x, cy)
                if not rawequal(fg, nil) then content.fgcolor = fg end
                content.dim = dim
                bb:invertRect(x, cy, cs.w, cs.h)
                -- Disabled: entire pill in gray
                if uc.color ~= BLACK then
                    bb:lightenRect(x - ph, cy - pv, cs.w + 2 * ph, cs.h + 2 * pv, 0.5)
                end
            else
                content:paintTo(bb, x, cy)
            end
        end
        for _, cls in ipairs({ OptionTextItem or false, OptionIconItem or false }) do
            if cls and not cls._aire_sheet_style then
                cls._aire_sheet_style = true
                local orig_item_init = cls.init
                cls.init = function(item, ...)
                    orig_item_init(item, ...)
                    if building_sheet and item.underline_container then
                        item.underline_container.paintTo = pillPaint
                    end
                end
            end
        end

        if ConfigOption and not ConfigOption._aire_sheet_style then
            ConfigOption._aire_sheet_style = true
            safeWrap(ConfigOption, "init", function(orig_co_init, self, ...)
                if not building_sheet then return orig_co_init(self, ...) end
                -- Defaults for this sheet, only while building (option
                -- tables belong to KOReader: leave them as they were)
                local touched = {}
                for _, opt in ipairs(self.options or {}) do
                    local t = {}
                    if opt.name_font_size == nil then opt.name_font_size = 15; t.nfs = true end
                    touched[opt] = t
                end
                local ok, err = pcall(orig_co_init, self, ...)
                for opt, t in pairs(touched) do
                    if t.nfs then opt.name_font_size = nil end
                end
                if not ok then error(err, 0) end

                local vg = self[1]
                if type(vg) ~= "table" then return end
                local total_w = Screen:getWidth() -- (sheet width: ConfigDialog changes it)
                local edge = Screen:scaleBySize(MENU_SIDE_INSET)
                local new_vg = VerticalGroup:new{ align = "left" }
                local rows = 0
                local first_opt = self.options and self.options[1]
                local first_is_font_size = first_opt and first_opt.name == "font_size"
                for _, child in ipairs(vg) do
                    if type(child) == "table" and child[1] and getmetatable(child[1]) == RightContainer_ then
                        -- Label on the left, with the sheet's side margin
                        local rc = child[1]
                        local btn = rc[1]
                        if btn then
                            local pad_small = Size.padding.small
                            child[1] = LeftContainer_:new{
                                dimen = rc.dimen,
                                HorizontalGroup:new{
                                    align = "center",
                                    HorizontalSpan:new{ width = math.max(0, edge - pad_small) },
                                    btn,
                                },
                            }
                            child:resetLayout()
                        end
                    end
                    if type(child) == "table" and getmetatable(child) == HorizontalGroup then
                        rows = rows + 1
                        if rows > 1 then
                            if rows == 2 and first_is_font_size then
                                -- Text tab: sizes row sat flush against the line
                                table.insert(new_vg, VerticalSpan:new{ width = Screen:scaleBySize(8) })
                            end
                            table.insert(new_vg, HorizontalGroup:new{
                                HorizontalSpan:new{ width = edge },
                                LineWidget:new{
                                    dimen = Geom:new{ w = total_w - 2 * edge, h = Size.line.thin },
                                    background = Blitbuffer.COLOR_LIGHT_GRAY,
                                },
                            })
                        end
                    end
                    table.insert(new_vg, child)
                end
                self[1] = new_vg
                self.dimen = new_vg:getSize()
            end, TAG)
        end

        safeWrap(ConfigDialog, "update", function(orig_cd_update, self)
            -- Previous height: KOReader only repaints behind if row count
            -- changes (in its layout all rows have equal height). Not here, so if the sheet
            -- gets shorter repaint the old region (otherwise its top
            -- stayed on screen, including on close)
            local old_dimen = self.dialog_frame and self.dialog_frame.dimen
                and self.dialog_frame.dimen.h and self.dialog_frame.dimen:copy()
            local sw = Screen:getWidth()
            local inner_w = sw - 2 * Screen:scaleBySize(SHEET_MARGIN) - 2 * Size.border.thin
            -- Options are calculated for the inner width of the sheet
            building_sheet = true
            local ok = pcall(withWidth, inner_w, orig_cd_update, self)
            building_sheet = false
            if not ok then
                -- If anything fails with the changed width, fall back to default menu
                logger.warn("Aire/UI: menú inferior sin estilo de hoja (error al calcular)")
                return orig_cd_update(self)
            end
            local ok_s, err = pcall(styleSheet, self)
            if not ok_s then
                logger.warn("Aire/UI: no se pudo dar estilo de hoja al menú inferior:", err)
                return orig_cd_update(self)
            end
            if old_dimen and self.dialog_frame and self.dialog_frame:getSize().h < old_dimen.h then
                local UIManager_ = require("ui/uimanager")
                UIManager_:setDirty("all", function() return "ui", old_dimen end)
            end
        end, TAG)
    end
end
