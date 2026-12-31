--[[
    aire.koplugin/styles/filemanager/sortwidget.lua
    KOReader sort screen (SortWidget): "Sort collections" and
    other manually sorted lists. Loaded once from main.lua,
    after styles/ui/init.lua (which already gives it Aire's title bar).

      - Each row in a rounded card; the one selected to move, in black
        (KOReader inverted the whole rectangle, with square corners).
      - Bottom: page dots (like other Aire lists; swiping
        turns pages, as before) and four buttons: Close / Cancel,
        first page or move to top, last page or move to bottom,
        and Apply. They do the same as KOReader's, which stay hidden.
--]]

local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Size = require("ui/size")
local SortWidget = require("ui/widget/sortwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _ = require("gettext")
local AireUI = package.loaded.aire_ui
local S, face, BLACK, WHITE, GRAY_DARK, GRAY_LINE = AireUI.S, AireUI.face, AireUI.BLACK, AireUI.WHITE, AireUI.GRAY_DARK, AireUI.GRAY_LINE
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- shared side margin (ui/screen.lua)
local safeWrap = AireUI.safeWrap
local TAG = "Aire/SortWidget"

if SortWidget._aire_styled then return end
SortWidget._aire_styled = true

local BTN_H = 44
local GAP = 8

-- Rows: rounded card (the one marked to move, in black)
local SortItemWidget = AireUI.getUpValue(SortWidget._populateItems, "SortItemWidget")
if SortItemWidget and not SortItemWidget._aire_card then
    SortItemWidget._aire_card = true
    safeWrap(SortItemWidget, "init", function(orig, self)
        orig(self)
        local inv = self.invert and true or false
        local w, h = self.width, self.height
        local inner_h = h - 2 * Size.border.thin
        local row = HorizontalGroup:new{ align = "center" }
        local check_w
        if self.item.checked_func or self.item.checked ~= nil then
            check_w = self.checkmark_widget:getSize().w
            table.insert(row, CenterContainer:new{ dimen = Geom:new{ w = check_w + S(8), h = inner_h }, self.checkmark_widget })
        else
            -- (list card padding: ui/screen.lua)
            table.insert(row, HorizontalSpan:new{ width = S(package.loaded.aire_screen.LIST.CARD_PAD) })
            check_w = S(package.loaded.aire_screen.LIST.CARD_PAD) - S(8)
        end
        table.insert(row, TextWidget:new{
            text = self.item.text,
            face = face(false, 15),
            fgcolor = inv and WHITE or (self.item.dim and GRAY_DARK or BLACK),
            max_width = w - check_w - S(8) - S(package.loaded.aire_screen.LIST.CARD_PAD) - 2 * Size.border.thin,
            padding = 0,
        })
        self[1] = FrameContainer:new{
            width = w,
            height = h,
            bordersize = Size.border.thin,
            color = inv and BLACK or GRAY_LINE,
            background = inv and BLACK or WHITE,
            radius = S(package.loaded.aire_screen.LIST.CARD_RADIUS), -- (list card: ui/screen.lua)
            padding = 0,
            focusable = true,
            focus_border_size = Size.border.thin,
            LeftContainer:new{ dimen = Geom:new{ w = w - 2 * Size.border.thin, h = inner_h }, row },
        }
    end, TAG)
end

-- Rounded button with text or icon; dimmed when unusable
local function pill(sw, w, label, icon, primary, enabled, cb)
    local inner
    if icon then
        inner = IconWidget:new{ icon = icon, width = S(26), height = S(26), alpha = true, dim = not enabled or nil }
    else
        inner = TextWidget:new{ text = label, face = face(primary, 15), padding = 0, max_width = w - S(10),
            fgcolor = primary and WHITE or (enabled and BLACK or GRAY_DARK) }
    end
    local h = S(BTN_H)
    local frame = FrameContainer:new{
        width = w, height = h, bordersize = Size.border.thin,
        color = BLACK,
        background = primary and BLACK or WHITE,
        radius = S(10), padding = 0,
        CenterContainer:new{ dimen = Geom:new{ w = w - 2 * Size.border.thin, h = h - 2 * Size.border.thin }, inner },
    }
    if not enabled then return frame end
    return AireUI.tappable(frame, cb)
end

local function buildFooter(sw)
    local DotPager = require("ui/widget/menu")._aire_dot_pager_cls
    local w = sw.dimen.w
    local side = S(SIDE)
    local gap = S(GAP)
    local bw = math.floor((w - 2 * side - 3 * gap) / 4)
    local marked = (sw.marked or 0) > 0
    local fu, ld = sw.footer_first_up, sw.footer_last_down
    local function tapBtn(btn) return function() if btn and btn.callback then btn.callback() end end end
    local row
    if #sw.item_table == 0 then
        -- Empty list: nothing to move or apply
        row = pill(sw, w - 2 * side, _("Close"), nil, false, true, tapBtn(sw.footer_cancel))
    elseif sw.sort_disabled then
        -- Selection-only list ("Move to book"…): nothing to move up or down, and
        -- pages change with dots or swiping. Only Close and Apply.
        local hw = math.floor((w - 2 * side - gap) / 2)
        row = HorizontalGroup:new{
            align = "center",
            pill(sw, hw, _("Close"), nil, false, true, tapBtn(sw.footer_cancel)),
            HorizontalSpan:new{ width = gap },
            pill(sw, hw, _("Apply"), nil, true, true, tapBtn(sw.footer_ok)),
        }
    else
        local up_enabled = marked and (fu and fu.enabled ~= false) or false
        local down_enabled = marked and (ld and ld.enabled ~= false) or false
        row = HorizontalGroup:new{
            align = "center",
            pill(sw, bw, marked and _("Cancel") or _("Close"), nil, false, true, tapBtn(sw.footer_cancel)),
            HorizontalSpan:new{ width = gap },
            pill(sw, bw, nil, "move.up", false, up_enabled, tapBtn(fu)),
            HorizontalSpan:new{ width = gap },
            pill(sw, bw, nil, "move.down", false, down_enabled, tapBtn(ld)),
            HorizontalSpan:new{ width = gap },
            pill(sw, bw, _("Apply"), nil, true, true, tapBtn(sw.footer_ok)),
        }
    end
    -- Like dots above the dock (ui/screen.lua): dots, same
    -- gap, buttons, and dock bottom margin
    local MT = package.loaded.aire_screen.METRICS
    local vg = VerticalGroup:new{ align = "center" }
    if DotPager then
        table.insert(vg, DotPager:new{ get_state = function() return sw.show_page or 1, sw.pages or 1 end })
        table.insert(vg, VerticalSpan:new{ width = S(MT.DOTS_BOTTOM) })
    end
    table.insert(vg, row)
    table.insert(vg, VerticalSpan:new{ width = S(MT.DOCK_MARGIN_BOTTOM) })
    return BottomContainer:new{ dimen = sw.dimen:copy(), vg }
end

-- Footer: Aire's instead of KOReader's (rebuilt on each
-- page, because buttons change when selecting a row)
local function placeFooter(sw)
    local content = sw[1] and sw[1][1]
    if type(content) ~= "table" or not content[2] then return end
    content[2] = buildFooter(sw)
end

safeWrap(SortWidget, "init", function(orig, self, ...)
    local res = { orig(self, ...) }
    local MT = package.loaded.aire_screen.METRICS
    -- Aire margins (ui/screen.lua): cards at SIDE from edges (KOReader
    -- used its padding.large) and spaced like other lists (GAP)
    self.item_width = self.dimen.w - 2 * S(SIDE)
    self.item_margin = S(GAP)
    -- Gap under title bar: shared one, accounting for the margin KOReader
    -- puts above each card. With multiple pages KOReader centered the list
    -- using a gap sized for its footer (not Aire's): list and dots
    -- ended up misaligned (e.g. vocab "Move to book")
    local top_gap = -self.item_margin -- (header already leaves CONTENT_GAP)
    local frame_content = self[1] and self[1][1] and self[1][1][1]
    local vg = frame_content and frame_content[1]
    if type(vg) == "table" and vg[2] and vg[2].width ~= nil and vg.resetLayout then
        vg[2].width = top_gap
        vg:resetLayout()
    end
    -- Rows per page with this footer (KOReader computed them with its own) and
    -- shared gap between last card and dots
    local footer_h = buildFooter(self)[1]:getSize().h
    local th = self.title_bar and self.title_bar:getHeight() or 0
    local line_h = (self.item_height or S(48)) + self.item_margin
    local per = math.max(1, math.floor((self.dimen.h - th - top_gap - footer_h - S(MT.DOTS_GAP)) / line_h))
    self.items_per_page = per
    self.pages = math.max(1, math.ceil(#self.item_table / per))
    self.show_page = math.min(self.show_page or 1, self.pages)
    self:_populateItems()
    placeFooter(self)
    return unpack(res)
end, TAG)

safeWrap(SortWidget, "_populateItems", function(orig, self, ...)
    local res = { orig(self, ...) }
    placeFooter(self)
    -- Empty list (e.g. no dictionaries): same notice as in others
    if #self.item_table == 0 and self.main_content then
        self.main_content:clear()
        local top = self.title_bar and self.title_bar:getHeight() or 0
        table.insert(self.main_content, CenterContainer:new{
            dimen = require("ui/geometry"):new{ w = self.dimen.w, h = math.max(S(120), self.dimen.h - 2 * top) },
            TextWidget:new{ text = _("No items"), face = AireUI.face(false, 15), fgcolor = AireUI.GRAY_DARK, padding = 0 },
        })
        self.main_content:resetLayout()
    end
    return unpack(res)
end, TAG)

-- SortWidget ≡ menu ("Sort A to Z"…): as an Aire bottom sheet
-- instead of a floating popup anchored to the icon.
if type(SortWidget.onShowWidgetMenu) == "function" then
    local ButtonDialog = require("ui/widget/buttondialog")
    safeWrap(SortWidget, "onShowWidgetMenu", function(orig, self, ...)
        return AireUI.withTemporaryNew(ButtonDialog, function(base_new, cls, o)
            if type(o) == "table" then
                o.anchor = nil
                o.shrink_unneeded_width = nil
                if not o.title or o.title == "" then
                    o.title = self.title
                end
            end
            return base_new(cls, o)
        end, orig, self, ...)
    end, TAG)
end

logger.dbg("Aire/SortWidget: aplicado desde el plugin")
