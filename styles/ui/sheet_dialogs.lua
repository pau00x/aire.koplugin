--[[
    aire.koplugin/styles/ui/sheet_dialogs.lua
    KOReader windows as bottom sheets: option menus (ButtonDialog) and others.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua
    and what previous pieces export).
--]]

local B = ...
local uiOpt = B.uiOpt
local isA = B.isA
local dockWidth = B.dockWidth
local SHEET_MARGIN = B.SHEET_MARGIN
local SHEET_RADIUS = B.SHEET_RADIUS
local CONFIRM_BOX_AS_SHEET = B.CONFIRM_BOX_AS_SHEET
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local AS_SHEETS = uiOpt("sheets") -- sheets at bottom, full width, like Home screen sheets
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"
local S_ = function(n) return Screen:scaleBySize(n) end
local AireScreen = package.loaded.aire_screen
local SHEET_PAD = AireScreen.SHEET.PAD

-- Outer width of any sheet and usable width inside it
local sheetWidth, sheetInnerWidth = AireScreen.sheetWidth, AireScreen.sheetInnerWidth
local withSheetStyle, withSheetButtons = B.withSheetStyle, B.withSheetButtons

--===========================================================================
-- 11) OPTION MENUS (BUTTONDIALOG) AS BOTTOM SHEET
-- ButtonDialog is built as usual (buttons, disabled, hold,
-- multiple pages, keyboard…), but at sheet width, with sheet-styled
-- title and buttons, placed at bottom with thin border and
-- corners like the plugin's sheet. Anchored ones (anchor)
-- are left as is.
--===========================================================================
if AS_SHEETS and not ButtonDialog._aire_sheet_patched then
    ButtonDialog._aire_sheet_patched = true
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    safeWrap(ButtonDialog, "init", function(orig_init, self, ...)
        local as_sheet = not self.anchor
        local pad = S_(SHEET_PAD)
        if not as_sheet and not uiOpt("anchored_style") then return orig_init(self, ...) end
        if not as_sheet then
            -- Anchored (next to selected text or a button): keep
            -- floating where KOReader places them, but with sheet style
            -- (title, rounded buttons, thin border, and corners). Chosen by
            -- the user: "keep them floating but modernized".
            self.use_info_style = false
            self.title_align = "left"
            self.title_face = Font:getFace("tfont", 15)
            if rawget(self, "width") == nil and rawget(self, "width_factor") == nil then
                self.width = dockWidth() -- (with shrink_unneeded_width they shrink to content)
            end
            withSheetStyle(orig_init, self, ...)
            local ok_a, err_a = pcall(function()
                local frame = self.movable and self.movable[1]
                if not frame then return end
                local apad = S_(10)
                frame.bordersize = Size.border.thin
                frame.radius = S_(SHEET_RADIUS)
                frame.padding = apad
                frame.padding_left, frame.padding_right, frame.padding_top = apad, apad, apad
                frame.padding_bottom = math.max(0, apad - Size.span.vertical_default)
                local vg = frame[1]
                if vg and isA(vg[2], LineWidget) then
                    vg[2] = VerticalSpan:new{ width = S_(8) }
                    if vg.resetLayout then vg:resetLayout() end
                end
            end)
            if not ok_a then logger.warn("Aire/UI: estilo en menú anclado:", err_a) end
            return
        end
        -- Width to request so that, with sheet padding and border,
        -- it measures exactly sheetWidth()
        self.width = sheetWidth() + 2 * Size.border.window + 2 * Size.padding.button
            - 2 * pad - 2 * Size.border.thin
        self.width_factor = nil
        self.shrink_unneeded_width = false
        -- Title like a sheet: bold, left-aligned, no own margins
        self.use_info_style = false
        self.title_align = "left"
        self.title_face = Font:getFace("tfont", 15)
        self.title_padding = 0
        self.title_margin = 0
        -- "External link:\n\nhttps://…": title and, below, the rest unbolded
        if type(self.title) == "string" and not self._aire_title_body then
            self.title, self._aire_title_body = package.loaded.aire_sheet.splitTitle(self.title)
        end
        -- If it cannot be closed by tapping outside, keep its "Close"
        local keep_close = self.dismissable == false
        if keep_close then rawset(ButtonTable, "_aire_keep_close", true) end
        local ok_s, err_s = pcall(withSheetStyle, orig_init, self, ...)
        if keep_close then rawset(ButtonTable, "_aire_keep_close", nil) end
        if not ok_s then error(err_s, 0) end
        if not self.movable then return end
        local ok, err = pcall(function()
            local frame = self.movable[1]
            if frame then
                frame.bordersize = Size.border.thin
                frame.radius = S_(SHEET_RADIUS)
                frame.padding = pad
                frame.padding_left = pad
                frame.padding_right = pad
                frame.padding_top = pad
                -- the table already leaves a small gap below the last row
                frame.padding_bottom = math.max(0, pad - Size.span.vertical_default)
                local vg = frame[1]
                -- No line under title: a gap
                if vg and isA(vg[2], LineWidget) then
                    vg[2] = VerticalSpan:new{ width = S_(10) }
                    if self._aire_title_body then
                        table.insert(vg, 2, require("ui/widget/textboxwidget"):new{ text = self._aire_title_body,
                            face = Font:getFace("cfont", 15), width = sheetInnerWidth() })
                        table.insert(vg, 2, VerticalSpan:new{ width = S_(8) })
                    end
                    if vg.resetLayout then vg:resetLayout() end
                end
            end
            self[1] = BottomContainer:new{
                dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(),
                                  h = Screen:getHeight() - AireScreen.sheetBottom() },
                self.movable,
            }
        end)
        if not ok then logger.warn("Aire/UI: no se pudo colocar el menú como hoja:", err) end
    end, TAG)
end

--===========================================================================
-- 12) OTHER WINDOWS AS BOTTOM SHEET
-- All build their content inside a screen-sized container
-- that centers it (self[1]). After building, and each time they rebuild (when
-- moving a slider, changing a number…), that container is swapped for one
-- placing it at bottom, and its frame gets a thin border with radius 14.
-- Width: those accepting a width receive it; those computing it from
-- screen size are rebuilt once with the corrected calculation.
--===========================================================================
if AS_SHEETS then
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    local MovableContainer = require("ui/widget/container/movablecontainer")

    -- First visible frame (with border or background) descending through containers
    local function findFrame(w, depth)
        if type(w) ~= "table" or depth > 4 then return nil end
        if isA(w, FrameContainer) and ((w.bordersize or 0) > 0 or (w.radius or 0) > 0) then return w end
        if isA(w, MovableContainer) or isA(w, FrameContainer) then return findFrame(w[1], depth + 1) end
        return nil
    end

    local function frameOf(dlg)
        local root = dlg[1]
        return type(root) == "table" and findFrame(root[1], 1) or nil
    end

    -- Content width of the frame (excluding border and padding)
    local function contentWidth(dlg)
        local f = frameOf(dlg)
        local ok, size = pcall(function() return f and f[1] and f[1]:getSize() end)
        return ok and size and size.w or nil
    end

    -- Width the content should have. KOReader windows place their
    -- buttons and title at Size.padding.default from their border; with this width
    -- they sit at SHEET_PAD from the sheet border, like in other sheets.
    local function targetContentWidth()
        return sheetWidth() - 2 * Size.border.thin - 2 * (S_(SHEET_PAD) - Size.padding.default)
    end

    local function toSheet(dlg, add_pad)
        local root = dlg[1]
        if type(root) ~= "table" or root._aire_sheet or isA(root, BottomContainer) then return end
        local child = root[1]
        if type(child) ~= "table" then return end
        local frame = findFrame(child, 1)
        -- Invisible frames that only add padding around the real one
        -- (e.g. Date and time): remove, the sheet already provides padding
        while frame and child ~= frame and isA(child, FrameContainer)
            and (child.bordersize or 0) == 0 and (child.radius or 0) == 0 do
            child = child[1]
        end
        if frame then
            frame.bordersize = Size.border.thin
            frame.radius = S_(SHEET_RADIUS)
            if add_pad then
                -- Trim the excess space (4 * Size.padding.large) added by
                -- SpinWidget, DoubleSpinWidget, RadioButtonWidget, and DateTimeWidget
                -- around their content to match the gap under the title
                local CenterContainer = require("ui/widget/container/centercontainer")
                if isA(frame[1], VerticalGroup) then
                    local trimmed = false
                    for _i, w in ipairs(frame[1]) do
                        if isA(w, CenterContainer) and w.dimen and w[1] then
                            local cs = w[1]:getSize()
                            local target_h = cs.h + S_(8)
                            if w.dimen.h > target_h + S_(4) then
                                w.dimen.h = target_h
                                trimmed = true
                            end
                        end
                    end
                    if trimmed and frame[1].resetLayout then frame[1]:resetLayout() end
                end
                -- Frame measures exactly like any sheet and content is
                -- centered inside (extra or missing space is
                -- split on the sides); top and bottom get sheet padding
                local pad = S_(SHEET_PAD)
                local pad_b = math.max(0, pad - Size.span.vertical_default)
                local outer = sheetWidth()
                local cw = frame[1] and frame[1]:getSize().w or 0
                local free = math.max(0, outer - 2 * frame.bordersize - 2 * (frame.margin or 0) - cw)
                frame.width = outer
                frame.padding = 0
                frame.padding_left = math.floor(free / 2)
                frame.padding_right = free - math.floor(free / 2)
                frame.padding_top, frame.padding_bottom = pad, pad_b
                -- Never taller than the screen: if it does not fit, less padding
                local max_h = Screen:getHeight() - S_(SHEET_MARGIN) - AireScreen.sheetBottom()
                local h = frame:getSize().h
                if h > max_h then
                    local cut = math.ceil((h - max_h) / 2)
                    frame.padding_top = math.max(0, pad - cut)
                    frame.padding_bottom = math.max(0, pad_b - cut)
                end
            end
        end
        local sheet = BottomContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() - AireScreen.sheetBottom() },
            child,
        }
        sheet._aire_sheet = true
        dlg[1] = sheet
    end

    -- Run fn pretending the screen is w wide
    local function withScreenWidth(w, fn, ...)
        local had = rawget(Screen, "getWidth")
        Screen.getWidth = function() return w end
        local res = { pcall(fn, ...) }
        Screen.getWidth = had
        if not res[1] then error(res[2], 0) end
        table.remove(res, 1)
        return unpack(res)
    end

    -- { module, methods that (re)build self[1], width }
    --   width = "param": accepts self.width (forced and fixed if needed)
    --   width = number : computed as number × screen width
    --   width = "once" : accepts self.width, without rebuilding
    local TARGETS = {
        { "ui/widget/frontlightwidget",     { "init", "layout", "update" }, false }, -- own width: it overflowed
        { "ui/widget/naturallightwidget",   { "init", "update" },           false },
        { "ui/widget/spinwidget",           { "init", "update" },           "param" },
        { "ui/widget/doublespinwidget",     { "init", "update" },           "param" },
        { "ui/widget/datetimewidget",       { "init", "update" },           "param" },
        { "ui/widget/radiobuttonwidget",    { "init", "update" },           "param" },
        { "ui/widget/openwithdialog",       { "init" },                     "once" },
        { "ui/widget/keyboardlayoutdialog", { "init" },                     "param" },
        -- (Document skim: built completely by styles/reader/skim.lua)
        { "ui/widget/textviewer",           { "init" },                     "once" }, -- width: usable sheet width
        -- (Wi-Fi network list: built completely by styles/ui/network.lua)
    }
    -- ConfirmBox with added widgets uses toSheet; regular one is built as MultiConfirmBox
    if CONFIRM_BOX_AS_SHEET then
        table.insert(TARGETS, { "ui/widget/confirmbox", { "init" }, 2 / 3 })
    end

    local function clearShadowed(dlg)
        local mt = getmetatable(dlg)
        local cls = mt and mt.__index
        if type(cls) ~= "table" then return end
        for k, v in pairs(dlg) do
            if type(v) ~= "function" and type(cls[k]) == "function" then dlg[k] = nil end
        end
    end

    -- Width correction that worked, by window|target width|screen width
    local sheet_width_corr = {}

    local function sheetInit(dlg, orig, mode, mod, ...)
        -- Request sheet content width; if the window comes out with
        -- another, rebuild once correcting the difference. Any
        -- remaining difference is absorbed by toSheet (fixed-width frame).
        local target = targetContentWidth()
        -- Text viewer: almost full height; leave room for sheet padding
        if mod == "ui/widget/textviewer" then
            if type(dlg.text) == "string" and (dlg.title == _("Description") or dlg.title == "Descripción") then
                dlg.text = package.loaded.aire_ui.plainHtml(dlg.text, true)
            end
            if rawget(dlg, "height") == nil then
                dlg.height = Screen:getHeight() - S_(SHEET_MARGIN) - AireScreen.sheetBottom() - 2 * S_(SHEET_PAD)
                    - 2 * Size.border.thin - S_(40)
            end
        end
        -- Custom fonts of some windows (margin labels, date
        -- hyphens): match sheets
        if rawget(dlg, "title_face") == nil then
            if mod == "ui/widget/doublespinwidget" then dlg.title_face = Font:getFace("cfont", 15)
            elseif mod == "ui/widget/datetimewidget" then dlg.title_face = Font:getFace("tfont", 24) end
        end
        if mode == "param" or mode == "once" then
            dlg.width = target
            dlg.width_factor = nil
        end
        if mode == "once" then return withSheetStyle(orig, dlg, ...) end
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        local args, nargs = { ... }, select("#", ...)
        local base_width = dlg.width
        -- Build with a width correction (0 = as is)
        local function build(corr)
            if corr == 0 then
                dlg.width = base_width
                return { withSheetStyle(orig, dlg, unpack(args, 1, nargs)) }
            elseif mode == "param" then
                dlg.width = base_width + corr
                return { withSheetStyle(orig, dlg, unpack(args, 1, nargs)) }
            else
                dlg.width = base_width
                local fake = math.floor(sw + corr / mode + 0.5)
                return { withScreenWidth(fake, withSheetStyle, orig, dlg, unpack(args, 1, nargs)) }
            end
        end
        local can_correct = mode == "param" or type(mode) == "number"
        if mod == "ui/widget/skimtowidget" and sw >= sh then can_correct = false end -- landscape: already wide
        -- The correction needed last time (same window, width, and
        -- orientation) is applied on the first build: so it only builds
        -- once instead of twice
        local key = mod .. "|" .. target .. "|" .. sw
        local corr = can_correct and sheet_width_corr[key] or 0
        local res
        local ok, err = pcall(function() res = build(corr) end)
        if not ok then
            if corr == 0 then error(err, 0) end
            sheet_width_corr[key] = nil
            clearShadowed(dlg)
            corr = 0
            res = build(0)
        end
        if not can_correct then return unpack(res) end
        local cur = contentWidth(dlg)
        local delta = cur and (target - cur) or 0
        if math.abs(delta) < 2 then return unpack(res) end
        local total = corr + delta
        if math.abs(total) > target / 2 then return unpack(res) end
        logger.dbg("Aire/UI: ajustando ancho de hoja:", mod, cur, "->", target)
        clearShadowed(dlg)
        ok, err = pcall(function() res = build(total) end)
        if ok then
            local now = contentWidth(dlg)
            if now and math.abs(target - now) < 2 then sheet_width_corr[key] = total end
        else
            logger.warn("Aire/UI: no se pudo ajustar el ancho:", mod, err)
            sheet_width_corr[key] = nil
            clearShadowed(dlg)
            res = build(0)
        end
        return unpack(res)
    end

    -- KOReader separators (dark gray and thick, e.g. "Open with…"):
    -- like Aire's, thin and light gray
    local function thinSeparators(w, depth)
        depth = depth or 0
        if type(w) ~= "table" or depth > 8 then return end
        if isA(w, LineWidget) and w.dimen and rawequal(w.background, Blitbuffer.COLOR_DARK_GRAY) then
            w.background = Blitbuffer.COLOR_LIGHT_GRAY
            w.dimen.h = Size.line.thin
            return
        end
        for _k, c in ipairs(w) do thinSeparators(c, depth + 1) end
        if w.vgroup and depth == 0 then thinSeparators(w.vgroup, 1) end
    end

    -- Text viewer: sheet body font (BODY_FONT) by default.
    -- If the user picks another in the viewer, KOReader saves it in
    -- textviewer_text_types and that is used. (Code stays monospace.)
    do
        local ok_tv, TV = pcall(require, "ui/widget/textviewer")
        if ok_tv and type(TV) == "table" and type(TV.text_types) == "table" then
            for _k, v in pairs(TV.text_types) do
                if type(v) == "table" and not v.monospace_font then v.font_size = AireScreen.SHEET.BODY_FONT end
            end
        end
    end

    -- Windows with KOReader's own title bar: shared sheet
    -- header (ui/sheet.lua: left-aligned title, no line or X)
    local SHEET_TITLE = { ["ui/widget/textviewer"] = true }

    -- Keyboard layout: left-aligned title, at most 9 languages in
    -- view (others by scrolling), opened at the active one
    do
        local ok_kl, KLD = pcall(require, "ui/widget/keyboardlayoutdialog")
        if ok_kl and type(KLD) == "table" and not KLD._aire_compact then
            KLD._aire_compact = true
            local MAX_ROWS = 9
            safeWrap(KLD, "init", function(orig, self, ...)
                local res = { package.loaded.aire_sheet.withSheetTitleBarAt(Size.padding.default, orig, self, ...) }
                local ok_c, err_c = pcall(function()
                    local vg, sc, rt = self.dialog_frame[1], self.cropping_widget, self.radio_button_table
                    vg[2].width, vg[4].width = S_(AireScreen.SHEET.TITLE_GAP), S_(AireScreen.SHEET.GROUP_GAP)
                    local total = rt:getSize().h
                    local row_h = math.floor(total / math.max(1, #rt.radio_buttons))
                    local view_h = math.min(sc.dimen.h, MAX_ROWS * row_h)
                    sc.dimen.h = view_h
                    vg:resetLayout()
                    for i, row in ipairs(rt.radio_buttons) do
                        if row[1].checked and total > view_h then
                            local y = math.max(0, math.min((i - 1 - math.floor(MAX_ROWS / 2)) * row_h, total - view_h))
                            sc:setScrolledOffset({ x = 0, y = y })
                        end
                    end
                end)
                if not ok_c then logger.warn("Aire/UI: distribución del teclado:", err_c) end
                return unpack(res)
            end, TAG)
        end
    end

    -- Manual PDF crop: "Cancel" and "Apply" with the style and
    -- margins of other buttons
    do
        local ok_rc, ReaderCropping = pcall(require, "apps/reader/modules/readercropping")
        if ok_rc and type(ReaderCropping) == "table" and not ReaderCropping._aire_buttons then
            ReaderCropping._aire_buttons = true
            safeWrap(ReaderCropping, "onPageCrop", function(orig, self, ...)
                rawset(ButtonTable, "_aire_shrink", 2 * S_(AireScreen.METRICS.SIDE))
                local res = { pcall(withSheetButtons, orig, self, ...) }
                rawset(ButtonTable, "_aire_shrink", nil)
                if not res[1] then error(res[2], 0) end
                return unpack(res, 2)
            end, TAG)
        end
    end

    local adapted = 0
    for _i, t in ipairs(TARGETS) do
        local ok, cls = pcall(require, t[1])
        if ok and type(cls) == "table" and not cls._aire_sheet_patched then
            cls._aire_sheet_patched = true
            for _j, name in ipairs(t[2]) do
                local orig = rawget(cls, name) or cls[name]
                if type(orig) == "function" and name == "init" and SHEET_TITLE[t[1]] then
                    local plain = orig
                    orig = function(d, ...)
                        -- Text viewer (synopsis…): the sheet already adds side
                        -- padding, so title, text, and buttons have no own
                        -- margin; shared gaps above and below text
                        local SH = package.loaded.aire_screen.SHEET
                        -- Exact usable width of the sheet (other windows
                        -- include a KOReader margin that is absent here)
                        d.width = package.loaded.aire_screen.sheetInnerWidth()
                        if rawget(d, "text_padding") == nil then d.text_padding = 0 end
                        if rawget(d, "text_margin") == nil then d.text_margin = 0 end
                        if rawget(d, "button_padding") == nil then d.button_padding = 0 end
                        local r = { package.loaded.aire_sheet.withSheetTitleBarAt(0, plain, d, ...) }
                        -- Tight height: if text fits with room to spare, rebuild
                        -- shorter (KOReader always gives it almost the whole
                        -- screen); if not, stay tall and scroll
                        local stw = d.scroll_widget
                        local tbw = stw and stw.text_widget
                        if d.is_txt and tbw and tbw.getAllLineCount and tbw.getLineHeight and stw.getSize then
                            -- (getTextHeight returns visible height, not full text height)
                            local ok_h, need = pcall(function() return tbw:getAllLineCount() * tbw:getLineHeight() end)
                            local have = stw:getSize().h
                            if ok_h and type(need) == "number" and need > 0 and need < have then
                                d.height = math.max(S_(120), d.height - (have - need))
                                d:free()
                                r = { package.loaded.aire_sheet.withSheetTitleBarAt(0, plain, d, ...) }
                            end
                        end
                        local tw = d.textw
                        if tw and tw.padding == 0 then
                            tw.padding_top = S_(SH.TITLE_GAP)
                            tw.padding_bottom = S_(SH.GROUP_GAP)
                            local vg = d.frame and d.frame[1]
                            local cc = vg and vg[2]
                            if cc and cc.dimen then cc.dimen.h = tw:getSize().h end
                            if vg and vg.resetLayout then vg:resetLayout() end
                        end
                        return unpack(r)
                    end
                end
                if type(orig) == "function" then
                    cls[name] = function(dlg, ...)
                        local res
                        if name == "init" then
                            res = { sheetInit(dlg, orig, t[3], t[1], ...) }
                        else
                            res = { withSheetStyle(orig, dlg, ...) }
                        end
                        if name == "init" then pcall(thinSeparators, dlg) end
                        local ok2, err = pcall(toSheet, dlg, t[3] ~= false)
                        if not ok2 then logger.warn("Aire/UI: no se pudo colocar como hoja:", t[1], err) end
                        return unpack(res)
                    end
                end
            end
            adapted = adapted + 1
        end
    end
    logger.dbg("Aire/UI: ventanas como hoja:", adapted)

    -- Rows added after opening (reading timer, auto
    -- brightness…): sheet was already measured and without re-measuring the new row
    -- has no space and KOReader crashes when painting it
    for mod, group in pairs({
        ["ui/widget/datetimewidget"] = function(d) return d.date_frame and d.date_frame[1] end,
        ["ui/widget/spinwidget"] = function(d) return d.vgroup end,
    }) do
        local ok, cls = pcall(require, mod)
        if ok and type(cls) == "table" and not cls._aire_add_widget then
            cls._aire_add_widget = true
            safeWrap(cls, "addWidget", function(orig, dlg, ...)
                local res = orig(dlg, ...)
                local vg = group(dlg)
                if vg and vg.resetLayout then vg:resetLayout() end
                return res
            end, TAG)
        end
    end
end
