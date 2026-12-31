--[[
    aire.koplugin/styles/ui/floating.lua
    KOReader floating windows: tap outside to close with real size and thin border; with sheets
    enabled ("sheets" setting), notices, dictionary, footnotes, and keyboard windows become bottom
    sheets (section 21 and keyboard windows). Anchored menus keep floating.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua).
--]]

local B = ...
local isA = B.isA
local dockWidth = B.dockWidth
local S_ = B.S_
local SHEET_PAD = B.SHEET_PAD
local withSheetStyle = B.withSheetStyle
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"

--===========================================================================
-- 18) "TAP OUTSIDE TO CLOSE" WITH REAL WINDOW SIZE
--     (see liveRect: MovableContainer's dimen keeps the size from the
--     first time it was painted)
--===========================================================================
do
    local ok_bd, BD_ = pcall(require, "ui/widget/buttondialog")
    if ok_bd and type(BD_) == "table" and not BD_._aire_live_tapclose then
        BD_._aire_live_tapclose = true
        safeWrap(BD_, "onTapClose", function(_orig, self, arg, ges)
            local m = self.movable
            local r = m and m.dimen and m.dimen.x and m[1] and (function()
                local ok, size = pcall(m[1].getSize, m[1])
                if not ok or not size then return m.dimen end
                return Geom:new{ x = m.dimen.x, y = m.dimen.y, w = size.w, h = size.h }
            end)() or (m and m.dimen)
            if not r or (ges and ges.pos and ges.pos:notIntersectWith(r)) then
                self:onClose()
            end
            return true
        end, TAG)
    end
end

--===========================================================================
-- 19) THIN BORDER ON FLOATING WINDOWS
--     Informational (QR, progress) and input/search (InputDialog,
--     MultiInputDialog, dictionary): their thick border (Size.border.window)
--     becomes the thin sheet border (with sheets enabled, they also go
--     at the bottom: section 21 and keyboard windows).
--===========================================================================
do
    local function thinBorders(w, depth)
        if type(w) ~= "table" or depth > 7 then return end
        if isA(w, FrameContainer) and w.bordersize == Size.border.window and Size.border.window > Size.border.thin then
            w.bordersize = Size.border.thin
        end
        for i = 1, #w do thinBorders(w[i], depth + 1) end
    end
    local FLOATING = {
        { "ui/widget/inputdialog",       { "init" } },
        { "ui/widget/multiinputdialog",  { "init" } },
        { "ui/widget/dictquicklookup",   { "init", "update" } },
        { "ui/widget/progressbardialog", { "init" } },
        { "ui/widget/qrmessage",         { "init" } },
    }
    for _i, t in ipairs(FLOATING) do
        local ok, cls = pcall(require, t[1])
        if ok and type(cls) == "table" and not rawget(cls, "_aire_thin_border") then
            cls._aire_thin_border = true
            for _j, name in ipairs(t[2]) do
                local orig = rawget(cls, name)
                if type(orig) == "function" then
                    cls[name] = function(self, ...)
                        local res = { orig(self, ...) }
                        pcall(thinBorders, self, 1)
                        return unpack(res)
                    end
                end
            end
        end
    end
end

--===========================================================================
-- 20) FLOATING WINDOWS AS WIDE AS THE DOCK
--     Messages, input / search, and dictionary: same width as the Home
--     screen dock (previously 2/3 or 0.8 of screen). Full-screen windows
--     and the large dictionary window are untouched.
--===========================================================================
do
    -- InfoMessage: cfont 15 font and width fitted to content (up to dockWidth)
    safeWrap(InfoMessage, "init", function(orig_im_init, self, ...)
        if not self.face then
            self.face = Font:getFace(self.monospace_font and "infont" or "cfont", 15)
        end
        if B.uiOpt("sheets") and rawget(self, "width") == nil and not self.image then
            -- As bottom sheet (section 21): text full width of the sheet,
            -- left-aligned
            self.width = package.loaded.aire_screen.sheetInnerWidth()
            if rawget(self, "alignment") == nil then self.alignment = "left" end
        elseif rawget(self, "width") == nil and not self.image and type(self.text) == "string" then
            local max_w = dockWidth() - 2 * (Size.padding.fullscreen + Size.border.thin)
            local longest = 0
            for line in (self.text .. "\n"):gmatch("(.-)\n") do
                local tw = TextWidget:new{ text = line, face = self.face, padding = 0 }
                local w = tw:getSize().w
                tw:free()
                if w > longest then longest = w end
            end
            self.width = math.min(max_w, math.max(Screen:scaleBySize(120), longest + Screen:scaleBySize(8)))
        end
        return orig_im_init(self, ...)
    end, TAG)

    local INPUT_FACE = Font:getFace("cfont", package.loaded.aire_screen.SHEET.BODY_FONT) -- text inside boxes
    local FIELD_LABEL_FACE = Font:getFace("cfont", package.loaded.aire_screen.SHEET.ROW_FONT) -- field titles (MultiInputDialog)
    local NOTE_BOX_HEIGHT = 150                        -- note box: ~6 lines (previously full height)

    local function patchInputDialog(mod_path, flag, is_multi)
        local ok_id, Cls = pcall(require, mod_path)
        if ok_id and type(Cls) == "table" and not rawget(Cls, flag) then
            Cls[flag] = true
            safeWrap(Cls, "init", function(orig_init, self, ...)
                local pad = S_(SHEET_PAD)
                -- As sheet (above keyboard): sheet width; otherwise dock width
                local as_sheet = B.uiOpt("sheets") and not self.fullscreen
                local w = as_sheet and package.loaded.aire_screen.sheetWidth() or dockWidth()
                if not self.fullscreen then
                    local inner_w = w - 2 * pad - 2 * Size.border.thin
                    self.width = w
                    self.button_padding = pad
                    self.input_margin = pad
                    self.input_padding = Size.padding.default
                    self.text_width = inner_w - 2 * self.input_padding - 2 * (Size.border.input or Size.border.thin)
                    if rawget(self, "text_face") == nil then
                        self.text_face = Font:getFace("cfont", 15)
                    end
                    -- "   2026-11-17 10:00:00 • Page 1" (with direction marks) -> "17 Nov 2026 · Page 1"
                    if type(self.description) == "string" then
                        local y, mo, d, rest = self.description:match("(%d%d%d%d)%-(%d%d)%-(%d%d) %d%d:%d%d:%d%d[^ ]*(.*)$")
                        if y then
                            self.description = package.loaded.aire_ui.shortDate(os.time{
                                year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 }) .. rest:gsub(" • ", " · ")
                        end
                    end
                    if rawget(self, "description_face") == nil then
                        self.description_face = Font:getFace("cfont", 13)
                    end
                    -- Box text: KOReader's x_smallinfofont is very large
                    if rawget(self, "input_face") == nil then
                        self.input_face = INPUT_FACE
                    end
                    -- Without fixed spaces above and below the box
                    if not is_multi and rawget(self, "condensed") == nil then
                        self.condensed = true
                    end
                    -- "Use full height" (bookmark note, editing highlighted
                    -- text…): box took all space above the keyboard and the
                    -- window stuck to the top. Box of ~6 lines (scrolling
                    -- if more text) and the whole window stays in view.
                    if not is_multi and rawget(self, "use_available_height") then
                        self.use_available_height = false
                        if rawget(self, "text_height") == nil then
                            self.text_height = S_(NOTE_BOX_HEIGHT)
                        end
                    end
                end
                if self.fullscreen and not is_multi and B.withSheetButtons then
                    -- Full-screen text editor: box and buttons with screen
                    -- margin and same style as other buttons
                    local side = S_(package.loaded.aire_screen.METRICS.SIDE)
                    self.button_padding, self.input_margin = side, side
                    self.text_width = Screen:getWidth() - 2 * (side + Size.padding.default + Size.border.inputtext)
                    return B.withSheetButtons(orig_init, self, ...)
                end
                local res
                -- (arguments are captured here: never use ... inside a closure)
                local args, nargs = { ... }, select("#", ...)
                local multi_layout = is_multi and not self.fullscreen
                local orig_getFace
                if multi_layout then
                    -- MultiInputDialog makes fields 90 % wide and centered
                    -- (more indent than title and buttons). Its init first calls
                    -- InputDialog.init: that init (below, is_multi = false)
                    -- leaves a width whose 90 % matches fields
                    -- aligned with the title. Restored here when done.
                    self._aire_multi_dock_w = w
                    -- Field titles: KOReader uses a fixed font (x_smallinfofont)
                    orig_getFace = Font.getFace
                    Font.getFace = function(font, name, ...)
                        if name == "x_smallinfofont" then return FIELD_LABEL_FACE end
                        return orig_getFace(font, name, ...)
                    end
                end
                local ok_init, err = pcall(function()
                    if not self.fullscreen and withSheetStyle then
                        res = { withSheetStyle(orig_init, self, unpack(args, 1, nargs)) }
                    else
                        res = { orig_init(self, unpack(args, 1, nargs)) }
                    end
                end)
                if orig_getFace then Font.getFace = orig_getFace end
                if multi_layout then
                    self.width = w
                    self._aire_multi_dock_w = nil
                end
                if not ok_init then error(err, 0) end
                -- Each field label: aligned with its box and closer to it than
                -- to the previous one
                if multi_layout and self.dialog_frame and self.input_fields then
                    local ok_l, err_l = pcall(function()
                        local field_w = w - 2 * pad - 2 * Size.border.thin
                        for _i, row in ipairs(self.dialog_frame[1]) do
                            local label = row[1]
                            if isA(label, FrameContainer) and label[1] and label[1].text and label.bordersize == 0
                                    and label.padding == self.description_padding then
                                label.margin, label.padding = 0, 0
                                label.padding_left, label.padding_top, label.padding_bottom = 0, S_(8), S_(4)
                                label.padding_right = math.max(0, field_w - label[1]:getSize().w)
                                row.dimen.h = label:getSize().h
                            end
                        end
                        self.dialog_frame[1]:resetLayout()
                    end)
                    if not ok_l then require("logger").warn("Aire/UI: campos:", err_l) end
                end
                if not self.fullscreen and self.dialog_frame then
                    self.dialog_frame.padding_bottom = math.max(0, pad - Size.span.vertical_default)
                    if self.dialog_frame.resetLayout then self.dialog_frame:resetLayout() end
                end
                -- InputDialog.init inside MultiInputDialog: the width whose
                -- 90 % places the box (width + 2·(padding + border)) between the sheet's
                -- paddings, aligned with title and buttons
                if not is_multi and self._aire_multi_dock_w then
                    local field_w = self._aire_multi_dock_w - 2 * pad
                        - 2 * (Size.padding.default + Size.border.inputtext)
                    self.width = math.ceil((field_w + 0.5) / 0.9)
                end
                -- Sheet docked above the keyboard (or at bottom if absent), with sheet
                -- margin and corners. If it does not fit, centered as in
                -- KOReader (BottomContainer would clip the top).
                if as_sheet then
                    local ok_p, err_p = pcall(function()
                        local SH = package.loaded.aire_screen.SHEET
                        if self.dialog_frame then self.dialog_frame.radius = S_(SH.RADIUS) end
                        -- (multi-field dialog builds its own frame; self.movable is
                        -- the one InputDialog built earlier, with a single empty box)
                        local frame = is_multi and self.dialog_frame or self.movable or self.dialog_frame
                        local root = self[1]
                        if not (frame and root and root.dimen) then return end
                        -- (with keyboard, above it; without, not covering reader bar)
                        local avail = root.dimen.h
                            - (self.keyboard_visible and S_(SH.MARGIN) or package.loaded.aire_screen.sheetBottom())
                        local frame_h = frame:getSize().h
                        -- Measuring caches layout: the window's caller
                        -- may add rows afterward (addWidget) and they would lack
                        -- positions (VerticalGroup:paintTo, _offsets nil)
                        local rows = is_multi and self.dialog_frame[1] or self.vgroup
                        if rows and rows.resetLayout then rows:resetLayout() end
                        if frame_h > avail then return end
                        local BottomContainer = require("ui/widget/container/bottomcontainer")
                        self[1] = BottomContainer:new{
                            dimen = Geom:new{ x = 0, y = 0, w = root.dimen.w, h = avail },
                            frame,
                        }
                        -- Gap down to the keyboard, in white (background showed through)
                        if self.keyboard_visible then
                            local r = S_(SH.RADIUS)
                            local strip = Geom:new{ x = 0, y = avail - r, w = root.dimen.w, h = r + S_(SH.MARGIN) }
                            safeWrap(self[1], "paintTo", function(orig_paint, box, bb, ...)
                                bb:paintRect(strip.x, strip.y, strip.w, strip.h, package.loaded.aire_ui.WHITE)
                                if not box._aire_strip then
                                    box._aire_strip = strip -- (on close it repaints: sheet_widgets.lua)
                                    require("ui/uimanager"):setDirty(nil, "ui", strip)
                                end
                                return orig_paint(box, bb, ...)
                            end, TAG)
                        end
                    end)
                    if not ok_p then require("logger").warn("Aire/UI: ventana con teclado como hoja:", err_p) end
                end
                return unpack(res)
            end, TAG)
        end
    end
    patchInputDialog("ui/widget/inputdialog", "_aire_dock_width", false)
    patchInputDialog("ui/widget/multiinputdialog", "_aire_dock_width", true)

    local DICT_BOTTOM_GAP = 10

    -- Runs fn with Size.padding.large changed (inner margins of some
    -- KOReader windows, which read it when built)
    local function withLargePadding(v, fn, ...)
        local old = Size.padding.large
        Size.padding.large = v
        local res = { pcall(fn, ...) }
        Size.padding.large = old
        if not res[1] then error(res[2], 0) end
        table.remove(res, 1)
        return unpack(res)
    end
    B.withLargePadding = withLargePadding
    local ok_dq, DictQuickLookup = pcall(require, "ui/widget/dictquicklookup")
    if ok_dq and type(DictQuickLookup) == "table" and not DictQuickLookup._aire_dock_width then
        DictQuickLookup._aire_dock_width = true
        safeWrap(DictQuickLookup, "init", function(orig_dq_init, self, ...)
            local large = self.is_wiki_fullpage or G_reader_settings:isTrue("dict_largewindow") or self.temp_large_window
            if large then return orig_dq_init(self, ...) end
            -- As bottom sheet (chosen: always at bottom): sheet width and
            -- shared header (ui/sheet.lua); otherwise floating at dock width
            local as_sheet = B.uiOpt("sheets")
            if rawget(self, "width") == nil then
                self.width = as_sheet and package.loaded.aire_screen.sheetWidth() or dockWidth()
            end
            local init = orig_dq_init
            local pad = S_(package.loaded.aire_screen.SHEET.PAD)
            -- Definition font: sheet body font (BODY_FONT) if
            -- the user has not chosen another in KOReader (Dictionary → Font
            -- size); set only while building, without saving it
            local body_tmp = as_sheet and G_reader_settings:hasNot("dict_font_size")
            if body_tmp then
                G_reader_settings:saveSetting("dict_font_size", package.loaded.aire_screen.SHEET.BODY_FONT)
            end
            if as_sheet then
                -- Sheet margins inside: title, word, definition, and
                -- buttons at SHEET.PAD from edge (and same gap between blocks)
                init = function(d, ...)
                    return withLargePadding(pad, package.loaded.aire_sheet.withSheetTitleBarAt, pad, orig_dq_init, d, ...)
                end
            end
            -- Gap below buttons (and, as sheet, side margin)
            local gap_b = as_sheet and math.max(0, pad - Size.span.vertical_default) or S_(DICT_BOTTOM_GAP)
            -- Floating dictionary window (holding a word):
            -- rounded buttons and corners like Aire sheets
            local res
            if B.withSheetButtons then
                -- (without widening buttons: window is narrower than a
                -- sheet and they overflowed right). Side margin = bottom one
                -- (final VerticalSpan of table + DICT_BOTTOM_GAP): table
                -- narrows by the difference from Size.padding.default
                local ButtonTable = require("ui/widget/buttontable")
                local side = Size.span.vertical_default + gap_b
                rawset(ButtonTable, "_aire_shrink", 2 * math.max(0, side - Size.padding.default))
                -- As sheet, no "Close" (closed by tapping outside or Back)
                if as_sheet then rawset(ButtonTable, "_aire_drop_close", true) end
                local ok_i, r = pcall(function(...) return { B.withSheetButtons(init, self, ...) } end, ...)
                rawset(ButtonTable, "_aire_shrink", nil)
                rawset(ButtonTable, "_aire_drop_close", nil)
                if body_tmp then G_reader_settings:delSetting("dict_font_size") end
                if not ok_i then error(r, 0) end
                res = r
            else
                local ok_i, r = pcall(function(...) return { init(self, ...) } end, ...)
                if body_tmp then G_reader_settings:delSetting("dict_font_size") end
                if not ok_i then error(r, 0) end
                res = r
            end
            if as_sheet and self[1] and self.region then
                -- At bottom, with sheet margin (overlapping the reader
                -- status bar, like other sheets)
                local bottom = package.loaded.aire_screen.sheetBottom()
                self.align = "bottom"
                self.region = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() - bottom }
                self[1].align = "bottom"
                self[1].dimen = self.region
                safeWrap(self[1], "paintTo", function(orig_paint, container, bb, ...)
                    if B.coverReaderFooter then B.coverReaderFooter(container, bb) end
                    return orig_paint(container, bb, ...)
                end, TAG)
            end
            if self.dict_frame then
                self.dict_frame.radius = S_(B.SHEET_RADIUS or 14)
                -- (The "edit" icon resolves to aire.edit in core/icons.lua)
                -- Gap below buttons (they sat flush against the window border)
                local vg = self.dict_frame[1]
                if type(vg) == "table" and vg.resetLayout and not vg._aire_bottom_gap then
                    vg._aire_bottom_gap = true
                    table.insert(vg, VerticalSpan:new{ width = gap_b })
                    vg:resetLayout()
                end
            end
            return unpack(res)
        end, TAG)
    end
end

--===========================================================================
-- 21) NOTICES AS BOTTOM SHEET
--     Messages (InfoMessage), QR code, and progress bar: at bottom, with
--     sheet width, border, corners, and padding (ui/screen.lua,
--     SHEET). Closed as usual (tap or wait).
--===========================================================================
if B.uiOpt("sheets") then
    local AireScreen = package.loaded.aire_screen
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local logger = require("logger")

    local function sheetFrame(frame)
        local SH = AireScreen.SHEET
        local pad = S_(SH.PAD)
        frame.bordersize = Size.border.thin
        frame.radius = S_(SH.RADIUS)
        frame.padding = pad
        frame.padding_top, frame.padding_bottom, frame.padding_left, frame.padding_right = pad, pad, pad, pad
        frame.width = AireScreen.sheetWidth()
    end
    local function atBottom(dlg, inner)
        dlg[1] = BottomContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(),
                h = Screen:getHeight() - AireScreen.sheetBottom() },
            inner,
        }
    end

    -- Default notice title: "Notice", or whatever the caller passes
    -- (aire_title; false = no title)
    local _ = require("gettext")
    local VerticalGroup = require("ui/widget/verticalgroup")

    safeWrap(InfoMessage, "init", function(orig_init, self, ...)
        local res = { orig_init(self, ...) }
        local ok, err = pcall(function()
            local frame = self.movable and self.movable[1]
            if not frame then return end
            local title = self.aire_title
            if title == nil then title = _("Notice") end
            if title and frame[1] then
                frame[1] = VerticalGroup:new{ align = "left",
                    package.loaded.aire_sheet.title(title, AireScreen.sheetInnerWidth()), frame[1] }
            end
            sheetFrame(frame)
            atBottom(self, self.movable)
        end)
        if not ok then logger.warn("Aire/UI: aviso como hoja:", err) end
        return unpack(res)
    end, TAG)

    local ok_qr, QRMessage = pcall(require, "ui/widget/qrmessage")
    if ok_qr and type(QRMessage) == "table" then
        safeWrap(QRMessage, "init", function(orig_init, self, ...)
            local res = { orig_init(self, ...) }
            local ok, err = pcall(function()
                local frame = self[1] and self[1][1]
                if not (frame and frame[1]) then return end
                -- Code centered in the sheet
                local inner = AireScreen.sheetInnerWidth()
                frame[1] = VerticalGroup:new{ align = "left",
                    package.loaded.aire_sheet.title(require("gettext")("QR code"), inner),
                    require("ui/widget/verticalspan"):new{ width = S_(12) },
                    CenterContainer:new{
                        dimen = Geom:new{ w = inner, h = frame[1]:getSize().h }, frame[1] } }
                sheetFrame(frame)
                atBottom(self, frame) -- (onCloseWidget usa self[1][1])
            end)
            if not ok then logger.warn("Aire/UI: QR como hoja:", err) end
            return unpack(res)
        end, TAG)
    end

    -- Footnotes (tapping a note in the book): KOReader places them
    -- full width, with a top line and book margins. As sheet:
    -- built thinking screen width is sheet width, with sheet padding
    -- on the sides, then placed at bottom with its frame
    local ok_fw, FootnoteWidget = pcall(require, "ui/widget/footnotewidget")
    if ok_fw and type(FootnoteWidget) == "table" then
        local LineWidget = require("ui/widget/linewidget")
        local Blitbuffer = require("ffi/blitbuffer")
        safeWrap(FootnoteWidget, "init", function(orig_init, self, ...)
            local SH = AireScreen.SHEET
            local sw = Screen:getWidth()
            local inner_w = AireScreen.sheetWidth() - 2 * Size.border.thin
            local dm = self.doc_margins
            if type(dm) == "table" then
                self.doc_margins = { left = S_(SH.PAD), right = S_(SH.PAD), top = dm.top, bottom = dm.bottom }
            end
            local had = rawget(Screen, "getWidth")
            Screen.getWidth = function() return inner_w end
            -- (above and below text, sheet padding)
            local res = { pcall(B.withLargePadding, S_(SH.PAD), orig_init, self, ...) }
            Screen.getWidth = had
            if not res[1] then error(res[2], 0) end
            table.remove(res, 1)
            local ok, err = pcall(function()
                -- Taps across the full screen (built with sheet width)
                for _k, ev in pairs(self.ges_events or {}) do
                    local r = ev[1] and ev[1].range
                    if type(r) == "table" and r.w then r.w = sw end
                end
                local c = self.container
                if not c then return end
                -- Without thick top line: sheet already has its border
                local vg = c[1]
                if vg and not isA(vg[1], LineWidget) then vg = vg[1] end
                if vg and isA(vg[1], LineWidget) then vg[1].background = Blitbuffer.COLOR_WHITE end
                c.bordersize = Size.border.thin
                c.color = Blitbuffer.COLOR_BLACK
                c.radius = S_(SH.RADIUS)
                atBottom(self, c)
            end)
            if not ok then logger.warn("Aire/UI: nota al pie como hoja:", err) end
            return unpack(res)
        end, TAG)
    end

    local ok_pb, ProgressbarDialog = pcall(require, "ui/widget/progressbardialog")
    if ok_pb and type(ProgressbarDialog) == "table" then
        safeWrap(ProgressbarDialog, "init", function(orig_init, self, ...)
            -- Sheet fonts: title (TITLE_FONT, bold) and subtitle (SUB_FONT)
            local SH = AireScreen.SHEET
            local orig_getFace = Font.getFace
            Font.getFace = function(font, name, ...)
                if name == "ffont" then return orig_getFace(font, "cfont", SH.TITLE_FONT) end
                if name == "smallffont" then return orig_getFace(font, "cfont", SH.SUB_FONT) end
                return orig_getFace(font, name, ...)
            end
            local res = { pcall(orig_init, self, ...) }
            Font.getFace = orig_getFace
            if not res[1] then error(res[2], 0) end
            table.remove(res, 1)
            local ok, err = pcall(function()
                local frame = self[1]
                local vg = frame and frame[1]
                if not vg then return end
                -- Title and subtitle left-aligned; bar at sheet width
                local LeftContainer = require("ui/widget/container/leftcontainer")
                local inner = AireScreen.sheetInnerWidth()
                vg.align = "left"
                if self.progress_bar then
                    self.progress_bar.width = inner
                    self.progress_bar.margin_h, self.progress_bar.margin_v = 0, 0
                    self.progress_bar.height = S_(8)
                    table.insert(vg, #vg, package.loaded.aire_sheet.gap("title"))
                end
                vg:resetLayout()
                frame[1] = LeftContainer:new{ dimen = Geom:new{ w = inner, h = vg:getSize().h }, vg }
                sheetFrame(frame)
                atBottom(self, frame)
            end)
            if not ok then logger.warn("Aire/UI: progreso como hoja:", err) end
            return unpack(res)
        end, TAG)
    end
end
