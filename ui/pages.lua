--[[
    aire.koplugin/ui/pages.lua
    Shared pieces for screens Aire rebuilds completely (Book
    stats, Time range, Today's timeline, Gestures overview,
    Bookmark details…), so they all look and behave the same:

      Page      full-screen with Aire title bar (title and
                subtitle), paginated content (horizontal swipe, dots
                below), close with X, swipe down, or Back, and
                dock in file browser (not reader), like KeyValuePage.
      card      rounded card (white or gray)
      label     small uppercase gray label ("READING")
      bar       rounded progress bar
      dataCards data cards (title and key / value rows), one or more
                per row
      row       key (gray) / value (black) row, with › if it opens something
      pill      rounded button (black if primary)
      tappable  wrapper with tap / long press
      packPages splits widgets into pages by available height

    Usage: local P = require-like from main (see getPages() in each style).
--]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local Screen = Device.screen

local P = {}

-- Metrics, font, and palette: shared (ui/theme.lua)
local AireUI = package.loaded.aire_ui
P.BLACK = AireUI.BLACK
P.WHITE = AireUI.WHITE
P.GRAY_DARK = AireUI.GRAY_DARK
P.GRAY_CARD = AireUI.GRAY_CARD
P.GRAY_BORDER = AireUI.GRAY
P.GRAY_LINE = AireUI.GRAY_LIGHT
local METRICS = package.loaded.aire_screen.METRICS
P.SIDE = METRICS.SIDE -- side margin (like the rest of Aire: ui/screen.lua)
P.GAP = 8   -- gap between cards

P.S = AireUI.S
local S = P.S
P.face = AireUI.face
local face = P.face

local ok_up, Utf8Proc = pcall(require, "ffi/utf8proc")
-- (in Greek, uppercase letters have no accents)
local GREEK = { ["Ά"] = "Α", ["Έ"] = "Ε", ["Ή"] = "Η", ["Ί"] = "Ι", ["Ό"] = "Ο", ["Ύ"] = "Υ", ["Ώ"] = "Ω" }
function P.upper(str)
    str = tostring(str or "")
    if ok_up and Utf8Proc and Utf8Proc.uppercase_dumb then
        local ok, res = pcall(Utf8Proc.uppercase_dumb, str)
        if ok and type(res) == "string" then return (res:gsub("[\206\207][\128-\191]", GREEK)) end
    end
    return str:upper()
end

-- Shared touch zone; if no actions, return widget as is (does not swallow
-- taps), and with hold only, taps pass through
function P.tappable(widget, on_tap, on_hold)
    if not on_tap and not on_hold then return widget end
    local ic = AireUI.tappable(widget, on_tap, on_hold)
    if not on_tap then ic.ges_events.AireTap = nil end
    return ic
end

function P.label(text, max_w)
    return TextWidget:new{ text = P.upper(text), face = Font:getFace("cfont", 11), bold = true,
        fgcolor = P.GRAY_DARK, max_width = max_w, padding = 0 }
end

-- Card: content inside a rounded frame of width w (outer)
function P.card(content, w, opts)
    opts = opts or {}
    return FrameContainer:new{
        width = w,
        height = opts.height,
        bordersize = Size.border.thin,
        color = opts.color or opts.gray and P.GRAY_BORDER or Blitbuffer.COLOR_GRAY_D,
        background = opts.gray and P.GRAY_CARD or P.WHITE,
        radius = S(10),
        padding = opts.padding or S(10),
        content,
    }
end
-- Usable width inside a card of width w
function P.cardInner(w, padding) return w - 2 * ((padding or S(10)) + Size.border.thin) end

local Bar = Widget:extend{ width = 0, height = 0, pct = 0, track = nil }
function Bar:getSize() return Geom:new{ w = self.width, h = self.height } end
function Bar:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.width, h = self.height }
    local r = math.floor(self.height / 2)
    bb:paintRoundedRect(x, y, self.width, self.height, self.track or Blitbuffer.COLOR_GRAY_D, r)
    local fill = math.floor(self.width * math.max(0, math.min(1, self.pct or 0)))
    if fill > 0 then
        bb:paintRoundedRect(x, y, math.max(self.height, fill), self.height, P.BLACK, r)
    end
end
function P.bar(w, pct, h) return Bar:new{ width = w, height = h or S(5), pct = pct } end

-- Key / value row (or › if it opens something and has no value). Thin line below.
-- Key / value row: shared list row (ui/list.lua: row)
function P.row(key, value, w, on_tap, opts)
    opts = opts or {}
    return package.loaded.aire_list.row({
        key = key, value = value, callback = on_tap, line = not opts.no_line,
    }, w)
end

-- Data cards: small top title (optional) and key / value rows
-- with a line between them. groups = { { title, rows = { { key, value,
-- callback } } }, … } go on the same row, per_row per row, equal height
function P.dataCards(groups, w, per_row)
    per_row = per_row or #groups
    local gap = S(P.GAP)
    local cw = math.floor((w - (per_row - 1) * gap) / per_row)
    local in_w = P.cardInner(cw)
    -- Titles: if any does not fit on one line, use two (others leave the space)
    local heads, head_h, max_h = {}, 0, 0
    for i, g in ipairs(groups) do
        if g.title and g.title ~= "" then
            heads[i] = P.label(g.title)
            if heads[i]:getSize().w > in_w then
                heads[i]:free()
                heads[i] = P.text(P.upper(g.title), in_w, { face = Font:getFace("cfont", 11), bold = true,
                    color = P.GRAY_DARK, max_lines = 2 })
            end
            head_h = math.max(head_h, heads[i]:getSize().h)
        end
    end
    local cols, out = {}, HorizontalGroup:new{ align = "top" }
    for i, g in ipairs(groups) do
        local vg = VerticalGroup:new{ align = "left" }
        if heads[i] then
            table.insert(vg, heads[i])
            table.insert(vg, VerticalSpan:new{ width = S(6) + head_h - heads[i]:getSize().h })
        end
        for j, r in ipairs(g.rows) do
            if j > 1 then table.insert(vg, P.line(in_w)) end
            local val = TextWidget:new{ text = tostring(r[2] or "—"), face = face(true, 13), fgcolor = P.BLACK,
                max_width = math.floor(in_w * 0.75), padding = 0 }
            local key = TextWidget:new{ text = tostring(r[1] or ""), face = face(false, 13), fgcolor = P.GRAY_DARK,
                max_width = math.max(S(30), in_w - val:getSize().w - S(12)), padding = 0 }
            local rh = math.max(key:getSize().h, val:getSize().h) + S(12)
            table.insert(vg, P.tappable(AireUI.sides(in_w, rh, key, val), r.callback))
        end
        cols[i] = vg
        max_h = math.max(max_h, vg:getSize().h)
    end
    for i, vg in ipairs(cols) do
        local missing = max_h - vg:getSize().h
        if missing > 0 then
            table.insert(vg, VerticalSpan:new{ width = missing })
            vg:resetLayout()
        end
        if i > 1 then table.insert(out, HorizontalSpan:new{ width = gap }) end
        table.insert(out, P.card(vg, cw, { color = P.BLACK }))
    end
    return out
end

local Line = Widget:extend{ width = 0 }
function Line:getSize() return Geom:new{ w = self.width, h = Size.line.thin } end
function Line:paintTo(bb, x, y) bb:paintRect(x, y, self.width, Size.line.thin, P.GRAY_LINE) end
function P.line(w) return Line:new{ width = w } end

-- Rounded button; primary = black
function P.pill(text, w, on_tap, opts)
    opts = opts or {}
    local h = opts.height or S(40)
    local primary = opts.primary
    local lbl = TextWidget:new{ text = text, face = face(primary, opts.font or 14),
        fgcolor = opts.disabled and Blitbuffer.COLOR_GRAY or (primary and P.WHITE or P.BLACK),
        max_width = w - S(10), padding = 0 }
    local frame = FrameContainer:new{
        width = w, height = h, bordersize = Size.border.thin,
        color = primary and P.BLACK or Blitbuffer.COLOR_GRAY,
        background = primary and P.BLACK or P.WHITE,
        radius = S(10), padding = 0,
        CenterContainer:new{ dimen = Geom:new{ w = w - 2 * Size.border.thin, h = h - 2 * Size.border.thin }, lbl },
    }
    if opts.disabled then return frame end
    return P.tappable(frame, on_tap, opts.on_hold)
end

-- Multi-line text (with … if it does not fit in max_lines)
function P.text(str, w, opts)
    opts = opts or {}
    return AireUI.textBox(str, w, { face = opts.face or face(opts.bold, opts.size or 14),
        bold = opts.face and opts.bold, color = opts.color, bgcolor = opts.bgcolor, lines = opts.max_lines })
end

-- Splits widgets (already built) into pages of height h with gap between them
function P.packPages(widgets, h, gap)
    gap = gap or S(P.GAP)
    local pages, cur, used = {}, nil, 0
    for i, w in ipairs(widgets) do
        local wh = w:getSize().h
        -- _aire_keep_next: title (or its gap) that must not stay alone at bottom: moves
        -- to next page with what it heads
        local need, j = wh, i
        while widgets[j] and widgets[j]._aire_keep_next and widgets[j + 1] do
            j = j + 1
            need = need + (widgets[j]._aire_gap or gap) + widgets[j]:getSize().h
        end
        -- (including its preceding gap: otherwise page exceeds h
        -- and pushes dots down)
        if not cur or (#cur > 0 and used + (w._aire_gap or gap) + need > h) then
            cur = VerticalGroup:new{ align = "left" }
            table.insert(pages, cur)
            used = 0
        end
        if #cur > 0 then
            -- _aire_gap: custom gap (e.g. 0 between consecutive rows)
            local g = w._aire_gap or gap
            if g > 0 then table.insert(cur, VerticalSpan:new{ width = g }) end
            used = used + g
        end
        table.insert(cur, w)
        used = used + wh
    end
    if #pages == 0 then pages[1] = VerticalGroup:new{ align = "left" } end
    return pages
end

--===========================================================================
-- Page: full-screen
--   title, subtitle, build = function(page, w, h) -> { widget, … } (pages)
--   page:refresh() calls build again (e.g. after editing something)
--===========================================================================
local Page = InputContainer:extend{
    title = "",
    subtitle = nil,
    build = nil,
    close_callback = nil,
    covers_fullscreen = true,
    page_no = 1,
    in_reader = false,
}
P.Page = Page

function Page:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.ges_events = {
        AireSwipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self:refresh(true)
end

-- Dock (ui/screen.lua decides if shown); never in reader
function Page:_dock()
    if self.in_reader then return nil, 0 end
    return package.loaded.aire_screen.fullscreenDock(self)
end

function Page:_freePages()
    if self._page_slot then self._page_slot[1] = nil end
    if self[1] and self[1].free then self[1]:free() end
    self[1] = nil
    if self.pages then
        for _i, p in ipairs(self.pages) do
            if p and p.free then p:free() end
        end
    end
    self.pages = nil
    self._page_slot = nil
    self._fill_span = nil
    self._body = nil
end

function Page:_mountPage(first)
    local cur_page = self.pages[self.page_no]
    self._page_slot[1] = cur_page
    self._page_slot.dimen = nil
    self._fill_span.width = math.max(0, self.content_h - cur_page:getSize().h) + self._dots_gap
    self._body:resetLayout()
    if not first then UIManager:setDirty(self, "ui") end
end

function Page:refresh(first)
    self:_freePages()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local TitleBar = require("ui/widget/titlebar")
    self.title_bar = TitleBar:new{
        fullscreen = true,
        width = sw,
        title = self.title,
        _aire_subtitle = self.subtitle,
        close_callback = function() self:onClose() end,
        show_parent = self,
    }
    local dock, dock_h = self:_dock()
    local side = S(P.SIDE)
    local w = sw - 2 * side
    local dots_h, dots_gap = S(METRICS.DOTS_H), S(METRICS.DOTS_GAP)
    -- Bottom, like Library: gap, dots, and dock (or bottom margin)
    local bottom = dock and dock_h or S(METRICS.DOTS_BOTTOM)
    local content_h = sh - self.title_bar:getHeight() - dots_gap - dots_h - bottom
    self.content_w, self.content_h, self._dots_gap = w, content_h, dots_gap
    local ok, pages = pcall(self.build, self, w, content_h)
    if not ok then
        require("logger").warn("Aire/Pages:", self.title, pages)
        pages = { TextWidget:new{ text = tostring(pages), face = face(false, 12), max_width = w } }
    end
    self.pages = pages or {}
    if #self.pages == 0 then self.pages = { VerticalGroup:new{} } end
    self.page_no = math.max(1, math.min(self.page_no or 1, #self.pages))
    local Pager = package.loaded.aire_screen.Pager
    local dots
    if Pager and #self.pages > 1 then
        dots = Pager:new{ height = dots_h, get_state = function() return self.page_no, #self.pages end }
    end
    -- Content always fills content_h (dots at the very bottom)
    local cur_page = self.pages[self.page_no]
    self._page_slot = FrameContainer:new{
        bordersize = 0, padding = 0, padding_left = side, padding_right = side,
        cur_page,
    }
    self._fill_span = VerticalSpan:new{ width = math.max(0, content_h - cur_page:getSize().h) + dots_gap }
    self._body = VerticalGroup:new{
        align = "left",
        self.title_bar,
        self._page_slot,
        self._fill_span,
        CenterContainer:new{ dimen = Geom:new{ w = sw, h = dots_h }, dots or VerticalSpan:new{ width = 0 } },
    }
    self[1] = package.loaded.aire_screen.root(self._body, dock)
    if not first then UIManager:setDirty(self, "ui") end
end

-- If painting fails, log it (with traceback) instead of
-- crashing KOReader
function Page:paintTo(bb, x, y)
    local ok, err = xpcall(InputContainer.paintTo, debug.traceback, self, bb, x, y)
    if not ok then require("logger").warn("Aire/Pages: al pintar", self.title, err) end
end

function Page:goPage(n)
    if not self.pages or n < 1 or n > #self.pages or n == self.page_no then return end
    self.page_no = n
    if self._page_slot and self._fill_span and self._body then
        self:_mountPage(false)
    else
        self:refresh()
    end
end

function Page:onAireSwipe(_arg, ges)
    local dir = ges and ges.direction
    if dir == "west" then self:goPage(self.page_no + 1) return true end
    if dir == "east" then self:goPage(self.page_no - 1) return true end
    if dir == "south" then self:onClose() return true end
    return false
end

function Page:onClose()
    UIManager:close(self)
    if self.close_callback then self.close_callback() end
    return true
end

function Page:onCloseWidget()
    if self.pages then
        local active = self._page_slot and self._page_slot[1]
        for _i, p in ipairs(self.pages) do
            if p and p ~= active and p.free then p:free() end
        end
    end
    UIManager:setDirty(nil, "flashui")
end

function Page:show()
    UIManager:show(self)
    return self
end

-- On show (also when shown by KOReader, e.g. book stats):
-- full screen refresh. Without it e-ink did not always
-- update when opening from the menu (leftovers from previous screen)
function Page:onShow()
    UIManager:setDirty(self, "flashui", self.dimen)
end

return P
