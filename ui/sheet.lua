--[[
    aire.koplugin/ui/sheet.lua
    Aire bottom sheets: what they all share, in one place.

      frame(content, owner)  sheet frame (sheet width, thin border, corners,
                             padding) placed at bottom with its margin. If content is
                             a function (w -> widget) and does not fit on screen,
                             it scrolls (ScrollableContainer). Also used by
                             KOReader windows that Aire builds as sheets.
      Sheet                  custom sheet: frame + close (tap outside, Back;
                             swiping does not close or pass through to underneath) and
                             refresh on open and close.

    Metrics come from ui/screen.lua (SHEET). Loaded once from
    main.lua into package.loaded.aire_sheet, after ui/screen.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local Screen = Device.screen
local AireScreen = package.loaded.aire_screen
local AireUI = package.loaded.aire_ui

local M = {}

local function S(n) return Screen:scaleBySize(n) end

-- Actual bounding box of a painted widget: FrameContainer only saves size
-- on the first paint (handoff rule 9)
local function liveRect(w)
    local d = w and w.dimen
    if not (d and d.x and d.y) then return d end
    local ok, size = pcall(w.getSize, w)
    if not ok or not size then return d end
    return Geom:new{ x = d.x, y = d.y, w = size.w, h = size.h }
end
M.liveRect = liveRect

-- Maximum content height of a sheet (screen minus margins, padding, and border)
function M.maxContentHeight()
    local SH = AireScreen.SHEET
    return Screen:getHeight() - S(SH.MARGIN) - AireScreen.sheetBottom() - 2 * (S(SH.PAD) + Size.border.thin)
end

--===========================================================================
-- frame(content, owner, opts) -> frame, root
--   content  already-built widget, or function(w) -> widget (w = usable width); with
--            function, if it does not fit, rebuilds narrower and scrolls
--   owner    window being shown (for scrolling: cropping_widget)
--   opts.padding_bottom  custom bottom padding (e.g. if inner content already
--                        leaves a gap below the last button row)
--   opts.wrap            function(frame) -> widget placed inside root (e.g.
--                        MovableContainer KOReader expects in ConfirmBox)
--   opts.footer          widget (usable width) always visible below
--                        content: if content scrolls, footer does not
--===========================================================================
function M.frame(content, owner, opts)
    opts = opts or {}
    local SH = AireScreen.SHEET
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local body = content
    local footer_h = 0
    if opts.footer then footer_h = opts.footer:getSize().h + S(SH.GROUP_GAP) end
    if type(content) == "function" then
        local inner = AireScreen.sheetInnerWidth()
        body = content(inner)
        local max_h = M.maxContentHeight() - footer_h
        if body:getSize().h > max_h then
            local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
            if body.free then body:free() end
            local narrow = content(inner - ScrollableContainer:getScrollbarWidth())
            body = ScrollableContainer:new{
                dimen = Geom:new{ w = inner, h = max_h },
                show_parent = owner,
                narrow,
            }
            if owner then owner.cropping_widget = body end
        end
    end
    if opts.footer then
        local VerticalGroup = require("ui/widget/verticalgroup")
        body = VerticalGroup:new{ align = "left", body, M.gap("group"), opts.footer }
    end
    local frame = FrameContainer:new{
        width = AireScreen.sheetWidth(),
        bordersize = Size.border.thin,
        color = Blitbuffer.COLOR_BLACK,
        background = Blitbuffer.COLOR_WHITE,
        radius = S(SH.RADIUS),
        padding = S(SH.PAD),
        padding_bottom = opts.padding_bottom,
        body,
    }
    local root = BottomContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh - AireScreen.sheetBottom() },
        opts.wrap and opts.wrap(frame) or frame,
    }
    return frame, root
end

--===========================================================================
-- Sheet: Aire custom sheet
--   Sheet:new{ content = widget | function(w), footer = widget, close_callback,
--              dismissable, full_refresh }
--   footer       buttons always visible (do not scroll with content)
--   or, in a subclass, call Sheet.init(self) and then self:setContent(...)
--   dismissable  false: neither tap outside nor Back closes it (e.g. downloading)
--   full_refresh on close, refresh full screen (underneath changed)
--   close()      closes it (and calls close_callback); onClose respects dismissable
--===========================================================================
local Sheet = InputContainer:extend{
    modal = true,
    dismissable = true,
    full_refresh = false,
    close_callback = nil,
    content = nil,
}
M.Sheet = Sheet

function Sheet:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.ges_events = {
        AireSheetTapOut = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        AireSheetSwipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    if self.content then self:setContent(self.content) end
end

function Sheet:setContent(content, footer)
    self.frame, self[1] = M.frame(content, self, { footer = footer or self.footer })
    self.sheet = self.frame -- (name some sheets used)
end

-- Tap inside sheet without hitting a button: nothing; outside: close
function Sheet:onAireSheetTapOut(_arg, ges)
    local fd = self.frame and liveRect(self.frame)
    if ges and ges.pos and fd and fd.x and ges.pos:intersectWith(fd) then return true end
    return self:onClose()
end

-- Swiping does not close the sheet or reach the screen underneath
function Sheet:onAireSheetSwipe()
    return true
end

function Sheet:onClose()
    if not self.dismissable then return true end
    return self:close()
end

function Sheet:close()
    if self._closed then return true end
    self._closed = true
    UIManager:close(self, self.full_refresh and "ui" or nil)
    if self.close_callback then self.close_callback() end
    return true
end

-- Without a refresh type, UIManager:show only paints in memory and on Kindle the
-- sheet did not always appear (handoff 4.19)
function Sheet:onShow()
    UIManager:setDirty(self, function() return "ui", self.frame and liveRect(self.frame) end)
end

function Sheet:onCloseWidget()
    if self.full_refresh then
        UIManager:setDirty(nil, "ui")
    else
        UIManager:setDirty(nil, function() return "ui", self.frame and liveRect(self.frame) end)
    end
end

--===========================================================================
-- KOReader title bars inside a sheet (dictionary, text
-- viewer, input…): like the shared header. Title on left (TITLE_FONT,
-- bold), subtitle SUB_FONT, no underline, menu icon on the
-- right, and no X (sheet closes by
-- tapping outside or Back).
--   sheetTitleOpts(o)              adjusts TitleBar:new options
--   withSheetTitleBarAt(inset, fn, ...)  runs fn with non-fullscreen
--                                  TitleBars created inside styled this way,
--                                  using that title margin (nil: KOReader's)
--===========================================================================
function M.sheetTitleOpts(o, inset)
    if type(o) ~= "table" or o.fullscreen then return o end
    -- inset: title margin from its window edge (nil: KOReader's).
    -- 0 if sheet already adds padding; SHEET.PAD if window has no padding
    -- With inset, sheet sets gaps: same top margin as sides
    -- and none below (caller sets gap to content).
    -- Otherwise KOReader added its own padding on top of the sheet's
    if inset then
        o.title_h_padding = inset
        -- Icon (≡) with that same margin: KOReader aligns the title with it,
        -- so this is enough (its margin of 11 left a large gap)
        o.button_padding = inset
        o.bottom_v_padding = 0
        if not (o.left_icon or o.right_icon) then o.title_top_padding = inset end
    end
    local Font = require("ui/font")
    local SH = AireScreen.SHEET
    o.align = "left"
    o.with_bottom_line = false
    o.title_face = Font:getFace("tfont", SH.TITLE_FONT)
    o.subtitle_face = Font:getFace("cfont", SH.SUB_FONT)
    o.info_text_face = Font:getFace("cfont", SH.SUB_FONT)
    if o.left_icon and not o.right_icon then
        o.right_icon = AireScreen.menuIcon(o.left_icon)
        o.right_icon_tap_callback = o.left_icon_tap_callback
        o.right_icon_hold_callback = o.left_icon_hold_callback
        o.left_icon, o.left_icon_tap_callback, o.left_icon_hold_callback = nil, nil, nil
    end
    o.close_callback, o.close_hold_callback = nil, nil
    return o
end

function M.withSheetTitleBarAt(inset, fn, ...)
    local TitleBar = require("ui/widget/titlebar")
    return AireUI.withTemporaryNew(TitleBar, function(base_new, cls, o)
        local moved = type(o) == "table" and not o.fullscreen and o.left_icon ~= nil and o.right_icon == nil
        local tb = base_new(cls, M.sheetTitleOpts(o, inset))
        -- KOReader anchors its menus to the left icon (titlebar.left_button):
        -- now it is on the right, so left_button is that same button
        if moved and type(tb) == "table" and tb.left_button == nil and tb.right_button then
            tb.left_button = tb.right_button
        end
        return tb
    end, fn, ...)
end

--===========================================================================
-- Content pieces (all width w; metrics from SHEET)
--   title(text, w)              sheet title, with its bottom gap
--   header(title, lines, w, o)  title and subtitle (one or more lines, gray),
--                               with bottom gap (o.no_gap: omit it)
--   subtitleLines(lines, w)     subtitle lines only (wrapping text)
--   section(text, w)            group label ("SORT BY"), with its gap
--   separator(w)                thin line between groups, with gap on each side
--   gap(kind)                   shared gap: "title" | "label" | "group"
--   button(text, w, cb, opts)   button: opts.primary (black), opts.disabled,
--                               opts.active (selected: filled), opts.on_hold
--   buttons(list, w)            row of equal-width buttons:
--                               { { text, callback, primary, disabled, hold_callback } }
--   choices(list, w, opts)      picker: buttons in columns (opts.columns, 2),
--                               { { text, active, callback } }
--   row(r, w)                   option row: r.text, r.icon | r.checked (+ r.radio),
--                               r.value (gray on right), r.enabled,
--                               r.callback, r.hold_callback
--===========================================================================
local function SHM() return AireScreen.SHEET end

function M.gap(kind)
    local VerticalSpan = require("ui/widget/verticalspan")
    local key = ({ title = "TITLE_GAP", label = "LABEL_GAP", group = "GROUP_GAP" })[kind] or "GROUP_GAP"
    return VerticalSpan:new{ width = S(SHM()[key]) }
end

function M.title(text, w)
    local TextWidget = require("ui/widget/textwidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    return VerticalGroup:new{
        align = "left",
        TextWidget:new{ text = text or "", face = AireUI.face(true, SHM().TITLE_FONT),
            fgcolor = Blitbuffer.COLOR_BLACK, max_width = w, padding = 0 },
        M.gap("title"),
    }
end

function M.subtitleLines(lines, w)
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local vg = VerticalGroup:new{ align = "left" }
    for i, line in ipairs(lines or {}) do
        if line and line ~= "" then
            if i > 1 then table.insert(vg, VerticalSpan:new{ width = S(SHM().SUB_GAP) }) end
            table.insert(vg, TextBoxWidget:new{ text = line, width = w,
                face = AireUI.face(false, SHM().SUB_FONT), fgcolor = Blitbuffer.COLOR_DARK_GRAY })
        end
    end
    return vg
end

function M.header(title, lines, w, o)
    o = o or {}
    local TextWidget = require("ui/widget/textwidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local vg = VerticalGroup:new{
        align = "left",
        TextWidget:new{ text = title or "", face = AireUI.face(true, SHM().TITLE_FONT),
            fgcolor = Blitbuffer.COLOR_BLACK, max_width = w, padding = 0 },
    }
    if lines and #lines > 0 then
        table.insert(vg, VerticalSpan:new{ width = S(SHM().SUB_GAP) })
        table.insert(vg, M.subtitleLines(lines, w))
    end
    if not o.no_gap then table.insert(vg, M.gap("title")) end
    return vg
end

function M.section(text, w)
    local TextWidget = require("ui/widget/textwidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local P = package.loaded.aire_pages
    local label = P and P.upper and P.upper(text) or tostring(text or ""):upper()
    return VerticalGroup:new{
        align = "left",
        TextWidget:new{ text = label, face = AireUI.face(true, SHM().LABEL_FONT),
            fgcolor = Blitbuffer.COLOR_DARK_GRAY, max_width = w, padding = 0 },
        M.gap("label"),
    }
end

function M.separator(w)
    local LineWidget = require("ui/widget/linewidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    return VerticalGroup:new{
        align = "left",
        M.gap("group"),
        LineWidget:new{ dimen = Geom:new{ w = w, h = Size.line.thin }, background = Blitbuffer.COLOR_LIGHT_GRAY },
        M.gap("group"),
    }
end

-- Button text: one line; if it does not fit, two with the same font (never
-- shrinks, like KOReader buttons inside sheets)
function M.buttonLabel(text, max_w, max_h, face, fg, bg)
    local TextWidget = require("ui/widget/textwidget")
    local tw = TextWidget:new{ text = text or "", face = face, fgcolor = fg, max_width = max_w, padding = 0 }
    if not (tw.isTruncated and tw:isTruncated()) then return tw end
    tw:free()
    local TextBoxWidget = require("ui/widget/textboxwidget")
    return TextBoxWidget:new{ text = text or "", face = face, fgcolor = fg, bgcolor = bg, width = max_w,
        height = max_h, height_adjust = true, height_overflow_show_ellipsis = true,
        alignment = "center", line_height = 0 }
end

function M.button(text, w, cb, opts)
    opts = opts or {}
    local CenterContainer = require("ui/widget/container/centercontainer")
    local SH = SHM()
    local h = S(SH.BTN_H)
    local filled = opts.primary or opts.active
    local bsize = Size.border.thin
    local fg = opts.disabled and Blitbuffer.COLOR_GRAY or (filled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK)
    local box = FrameContainer:new{
        width = w, height = h,
        bordersize = bsize,
        color = opts.disabled and Blitbuffer.COLOR_GRAY or Blitbuffer.COLOR_BLACK,
        background = filled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
        radius = S(SH.BTN_RADIUS), padding = 0,
        CenterContainer:new{
            dimen = Geom:new{ w = w - 2 * bsize, h = h - 2 * bsize },
            M.buttonLabel(text, w - S(16), h - 2 * bsize, AireUI.face(opts.active == true, SH.BTN_FONT), fg,
                filled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE),
        },
    }
    if opts.disabled or not (cb or opts.on_hold) then return box end
    return AireUI.tappable(box, cb, opts.on_hold)
end

function M.buttons(list, w)
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local gap = S(SHM().BTN_GAP)
    local n = math.max(1, #list)
    local bw = math.floor((w - (n - 1) * gap) / n)
    local row = HorizontalGroup:new{ align = "center" }
    for i, b in ipairs(list) do
        if i > 1 then table.insert(row, HorizontalSpan:new{ width = gap }) end
        -- last one gets the remainder from division
        local this_w = (i == n) and (w - (n - 1) * (bw + gap)) or bw
        table.insert(row, M.button(b.text, this_w, b.callback, {
            primary = b.primary, disabled = b.disabled, on_hold = b.hold_callback,
        }))
    end
    return row
end

--- KOReader notice text -> title (bold) and explanation (regular):
-- split on first paragraph or, for a long paragraph, first sentence.
function M.splitTitle(text)
    text = tostring(text or "")
    local title, body = text:match("^%s*(.-)%s*\n%s*\n%s*(.+)$")
    if not title and #text > 110 then
        title, body = text:match("^(.-[%.%?!])%s+(.+)$")
    end
    if not title or title == "" then title, body = text, nil end
    return (title:gsub("%s*:$", "")), body
end

function M.choices(list, w, opts)
    opts = opts or {}
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local cols = opts.columns or 2
    local gap = S(SHM().BTN_GAP)
    local vg = VerticalGroup:new{ align = "left" }
    local i = 1
    while i <= #list do
        -- last row, if only one option remains, spans full width
        local n = math.min(cols, #list - i + 1)
        local bw = math.floor((w - (n - 1) * gap) / n)
        local row = HorizontalGroup:new{ align = "center" }
        for col = 1, n do
            local c = list[i + col - 1]
            if col > 1 then table.insert(row, HorizontalSpan:new{ width = gap }) end
            local this_w = (col == n) and (w - (n - 1) * (bw + gap)) or bw
            -- Short name (short) if full one does not fit on one line
            local text = c.text
            if c.short then
                local tw = require("ui/widget/textwidget"):new{ text = text, padding = 0,
                    face = AireUI.face(c.active == true, SHM().BTN_FONT) }
                if tw:getSize().w > this_w - S(16) then text = c.short end
                tw:free()
            end
            table.insert(row, M.button(text, this_w, c.callback, {
                active = c.active,
            }))
        end
        if i > 1 then table.insert(vg, VerticalSpan:new{ width = gap }) end
        table.insert(vg, row)
        i = i + n
    end
    return vg
end

function M.row(r, w)
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local IconWidget = require("ui/widget/iconwidget")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local OverlapGroup = require("ui/widget/overlapgroup")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local TextWidget = require("ui/widget/textwidget")
    local SH = SHM()
    local h = S(SH.ROW_H)
    local enabled = r.enabled ~= false
    local color = enabled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_GRAY
    local line = HorizontalGroup:new{ align = "center" }
    local lead = 0
    local icon = r.icon
    if r.checked ~= nil then
        icon = r.radio and (r.checked and "aire.radio.on" or "aire.radio.off")
            or (r.checked and "aire.checkbox.on" or "aire.checkbox.off")
    end
    if icon then
        local isz = S(SH.ICON)
        table.insert(line, IconWidget:new{ icon = icon, width = isz, height = isz, alpha = true, dim = not enabled or nil })
        table.insert(line, HorizontalSpan:new{ width = S(10) })
        lead = isz + S(10)
    end
    local value_w
    if r.value ~= nil and tostring(r.value) ~= "" then
        value_w = TextWidget:new{ text = tostring(r.value), face = AireUI.face(false, 13),
            fgcolor = Blitbuffer.COLOR_DARK_GRAY, max_width = math.floor(w * 0.45), padding = 0 }
    end
    local text_max = w - lead - (value_w and (value_w:getSize().w + S(12)) or 0)
    table.insert(line, TextWidget:new{ text = r.text or "", face = AireUI.face(false, SH.ROW_FONT),
        fgcolor = color, max_width = math.max(S(40), text_max), padding = 0 })
    local og = OverlapGroup:new{
        dimen = Geom:new{ w = w, h = h },
        LeftContainer:new{ dimen = Geom:new{ w = w, h = h }, line },
    }
    if value_w then table.insert(og, RightContainer:new{ dimen = Geom:new{ w = w, h = h }, value_w }) end
    if not enabled or not (r.callback or r.hold_callback) then return og end
    return AireUI.tappable(og, r.callback, r.hold_callback)
end

--===========================================================================
-- showMessage(title, text, buttons, color): title, explanation, and buttons
-- ({ { text, callback, primary } }); any button closes the sheet.
--===========================================================================
function M.showMessage(title, text, buttons, color)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dlg
    local row = {}
    for _i, b in ipairs(buttons) do
        table.insert(row, { text = b.text, is_enter_default = b.primary, callback = function()
            UIManager:close(dlg)
            if b.callback then b.callback() end
        end })
    end
    dlg = ButtonDialog:new{
        title = title,
        title_align = "left",
        -- ButtonDialog has no info_text: text goes as an added widget
        _added_widgets = { AireUI.textBox(text, AireScreen.sheetInnerWidth(),
            { face = AireUI.face(false, 15), color = color }) },
        buttons = { row },
    }
    UIManager:show(dlg)
    return dlg
end

--===========================================================================
-- showChoices(spec): picker sheet (filter, sort, mode…). Selected
-- option is filled; tapping one closes the sheet and applies it.
--   spec.title
--   spec.groups = { { heading = "SORT BY" | nil, columns = 2,
--                     items = { { text, active, callback } } }, … }
--   (separator between groups)
--===========================================================================
function M.showChoices(spec)
    local VerticalGroup = require("ui/widget/verticalgroup")
    local sheet
    -- Content as a function of width: if it does not fit, the sheet scrolls it
    local function build(inner)
        local content = VerticalGroup:new{ align = "left" }
        if spec.title then table.insert(content, M.title(spec.title, inner)) end
        for gi, g in ipairs(spec.groups or {}) do
            if gi > 1 then table.insert(content, M.separator(inner)) end
            if g.heading then table.insert(content, M.section(g.heading, inner)) end
            local list = {}
            for _i, it in ipairs(g.items or {}) do
                local cb = it.callback
                table.insert(list, { text = it.text, short = it.short, active = it.active, callback = function()
                    UIManager:close(sheet, "ui")
                    if cb then cb() end
                end })
            end
            table.insert(content, M.choices(list, inner, {
                columns = g.columns or 2,
            }))
        end
        return content
    end
    sheet = Sheet:new{ content = build }
    UIManager:show(sheet, "ui")
    return sheet
end

return M
