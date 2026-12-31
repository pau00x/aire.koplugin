--[[
    aire.koplugin/styles/ui/sheet_confirm.lua
    Ventanas de KOReader rehechas como hoja: elegir letra (FontChooser) y
    confirmaciones (MultiConfirmBox, ConfirmBox).
    Lo carga styles/ui/init.lua en su orden (recibe la tabla de styles/ui/base.lua
    y lo que exportan las piezas anteriores).
--]]

local B = ...
local uiOpt = B.uiOpt
local SHEET_RADIUS = B.SHEET_RADIUS
local CONFIRM_BOX_AS_SHEET = B.CONFIRM_BOX_AS_SHEET
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local Screen = Device.screen
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
local AS_SHEETS = uiOpt("sheets") -- hojas abajo, a todo el ancho, como las de la Pantalla de inicio
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"
local S_ = function(n) return Screen:scaleBySize(n) end
local AireScreen = package.loaded.aire_screen
local SHEET_PAD = AireScreen.SHEET.PAD

-- Ancho exterior de cualquier hoja y ancho útil dentro de ella
local sheetInnerWidth = AireScreen.sheetInnerWidth
local withSheetStyle = B.withSheetStyle

--===========================================================================
-- Confirmación de 3 botones (MultiConfirmBox) como hoja (antes en la sección 13)
--===========================================================================
if AS_SHEETS then
    local ok_fc, FontChooser = pcall(require, "ui/widget/fontchooser")
    if ok_fc and type(FontChooser) == "table" and not FontChooser._aire_compact_patched then
        FontChooser._aire_compact_patched = true
        local MovableContainer = require("ui/widget/container/movablecontainer")
        local RadioButtonTable = require("ui/widget/radiobuttontable")
        local FontList = require("fontlist")
        local InfoMessage = require("ui/widget/infomessage")
        local ffiUtil = require("ffi/util")
        safeWrap(FontChooser, "init", function(_orig, self)
            if Device:hasKeys() then
                self.key_events.Close = { { Device.input.group.Back } }
            end
            if Device:isTouchDevice() then
                self.ges_events.TapClose = {
                    GestureRange:new{
                        ges = "tap",
                        range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
                    },
                }
            end
            self.layout = {}
            local inner = sheetInnerWidth()
            local pad = S_(SHEET_PAD)
            local title_w = TextWidget:new{
                text = self.title or _("Fonts"),
                face = Font:getFace("tfont", 15),
                fgcolor = BLACK,
                max_width = inner,
                padding = 0,
            }
            local radio_buttons = {}
            for font_file, _font_info in pairs(FontList.fontinfo) do
                local name_text, name = self.getFontNameText(font_file)
                if self.default_font_file and self.default_font_file == font_file then
                    name_text = name_text .. "  ★"
                end
                table.insert(radio_buttons, { {
                    text = name_text,
                    name = name,
                    checked = font_file == self.font_file,
                    provider = font_file,
                    face = Font:getFace(font_file, 16),
                    hold_callback = function()
                        UIManager:show(InfoMessage:new{ text = font_file, aire_title = _("Font file"), show_icon = false })
                    end,
                } })
            end
            if #radio_buttons > 1 then
                table.sort(radio_buttons, function(a, b)
                    if a[1].name ~= b[1].name then
                        return ffiUtil.strcoll(a[1].name, b[1].name)
                    end
                    return ffiUtil.strcoll(a[1].text, b[1].text)
                end)
            end
            local sb_w = ScrollableContainer:getScrollbarWidth()
            local list_w = inner - sb_w
            local radio_button_table = withSheetStyle(function()
                return RadioButtonTable:new{
                    radio_buttons = radio_buttons,
                    width = list_w,
                    button_single_line = true,
                    no_sep = true,
                    focused = true,
                    parent = self,
                    show_parent = self,
                }
            end)
            self:mergeLayoutInVertical(radio_button_table)
            local buttons = { {
                -- (sin "Cerrar": se cierra tocando fuera o con Atrás, como las demás)
                {
                    text = _("Set font"),
                    is_enter_default = true,
                    callback = function()
                        if not self.keep_shown_on_apply then UIManager:close(self) end
                        self.callback(radio_button_table.checked_button.provider)
                    end,
                },
            } }
            local button_table = withSheetStyle(function()
                return ButtonTable:new{
                    width = inner,
                    buttons = buttons,
                    zero_sep = true,
                    show_parent = self,
                }
            end)
            self:mergeLayoutInVertical(button_table)

            self.radio_button_table_height = radio_button_table:getSize().h
            local btn_h = (radio_button_table.checked_button and radio_button_table.checked_button:getSize().h) or S_(38)
            local max_rows = 6
            local max_h = max_rows * btn_h
            if self.radio_button_table_height > max_h then
                self.is_scrollable = true
                self.radio_buttons_per_page = max_rows
                self.radio_button_container_height = max_h
            else
                self.radio_button_container_height = self.radio_button_table_height
            end
            self.cropping_widget = ScrollableContainer:new{
                dimen = Geom:new{ w = inner, h = self.radio_button_container_height },
                show_parent = self,
                LeftContainer:new{
                    dimen = Geom:new{ w = list_w, h = self.radio_button_table_height },
                    radio_button_table,
                },
            }
            self:scrollToCheckedButton()

            local frame = FrameContainer:new{
                background = WHITE,
                bordersize = Size.border.thin,
                radius = S_(SHEET_RADIUS),
                padding = pad,
                padding_bottom = math.max(0, pad - Size.span.vertical_default),
                VerticalGroup:new{
                    align = "left",
                    title_w,
                    VerticalSpan:new{ width = S_(10) },
                    self.cropping_widget,
                    VerticalSpan:new{ width = S_(12) },
                    button_table,
                },
            }
            self.movable = MovableContainer:new{ frame }
            self[1] = BottomContainer:new{
                dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() - AireScreen.sheetBottom() },
                self.movable,
            }
        end, TAG)
    end

    local ok_mcb, MultiConfirmBox = pcall(require, "ui/widget/multiconfirmbox")
    if ok_mcb and type(MultiConfirmBox) == "table" and not MultiConfirmBox._aire_sheet_init then
        MultiConfirmBox._aire_sheet_init = true
        local MovableContainer = require("ui/widget/container/movablecontainer")
        local splitTitle = package.loaded.aire_sheet.splitTitle
        local function buildConfirmSheet(self, button_row)
            if self.dismissable and Device:isTouchDevice() then
                self.ges_events.TapClose = {
                    GestureRange:new{ ges = "tap",
                        range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } },
                }
            end
            if self.dismissable and Device:hasKeys() then
                self.key_events.Close = { { Device.input.group.Back } }
            end
            local inner = sheetInnerWidth()
            local pad = S_(SHEET_PAD)
            local title, body_text = splitTitle(self.text)
            local function buildText(w)
                local vg = VerticalGroup:new{ align = "left",
                    TextBoxWidget:new{ text = title, face = Font:getFace("tfont", 15), width = w } }
                if body_text then
                    table.insert(vg, VerticalSpan:new{ width = S_(8) })
                    table.insert(vg, TextBoxWidget:new{ text = body_text, face = Font:getFace("cfont", 15), width = w })
                end
                if self.aire_bold_text then
                    table.insert(vg, VerticalSpan:new{ width = S_(8) })
                    table.insert(vg, TextBoxWidget:new{ text = self.aire_bold_text, face = Font:getFace("cfont", 15), width = w })
                end
                return vg
            end
            local bt = withSheetStyle(function()
                return ButtonTable:new{
                    width = inner,
                    show_parent = self,
                    buttons = button_row,
                }
            end)
            -- Texto muy largo: se desplaza solo el texto y los botones siguen a
            -- la vista (ui/sheet.lua: alto máximo de una hoja)
            local text = buildText(inner)
            -- Casillas que añade quien abre la ventana (ConfirmBox:addWidget:
            -- "Borrar también los ajustes"…), entre el texto y los botones
            self.text_widget_width = inner
            self.text_group = VerticalGroup:new{ align = "left" }
            for _i, widget in ipairs(self._added_widgets or {}) do
                table.insert(self.text_group, widget)
            end
            local body = VerticalGroup:new{ align = "left" }
            if self._added_widgets then
                table.insert(body, VerticalSpan:new{ width = S_(10) })
                table.insert(body, self.text_group)
            end
            local max_text_h = package.loaded.aire_sheet.maxContentHeight() - bt:getSize().h - S_(16) - body:getSize().h
            if text:getSize().h > max_text_h then
                text:free()
                text = ScrollableContainer:new{
                    dimen = Geom:new{ w = inner, h = math.max(S_(80), max_text_h) },
                    show_parent = self,
                    buildText(inner - ScrollableContainer:getScrollbarWidth()),
                }
                self.cropping_widget = text
            end
            -- Marco y posición de hoja comunes (ui/sheet.lua), dentro del
            -- MovableContainer que KOReader espera; la tabla ya deja un hueco
            -- bajo la última fila de botones
            local _frame
            _frame, self[1] = package.loaded.aire_sheet.frame(
                VerticalGroup:new{ align = "left", text, body, VerticalSpan:new{ width = S_(16) }, bt },
                self, {
                    padding_bottom = math.max(0, pad - Size.span.vertical_default),
                    wrap = function(f)
                        self.movable = MovableContainer:new{ f }
                        return self.movable
                    end,
                })
        end

        safeWrap(MultiConfirmBox, "init", function(_orig, self)
            buildConfirmSheet(self, { {
                { text = self.cancel_text, id = "close", callback = function()
                    self.cancel_callback()
                    UIManager:close(self)
                end },
                { text = self.choice1_text, text_func = self.choice1_text_func,
                  enabled = self.choice1_enabled, callback = function()
                    self.choice1_callback()
                    UIManager:close(self)
                end },
                { text = self.choice2_text, text_func = self.choice2_text_func,
                  enabled = self.choice2_enabled, callback = function()
                    self.choice2_callback()
                    UIManager:close(self)
                end },
            } })
        end, TAG)

        if CONFIRM_BOX_AS_SHEET then
            local ok_cb, ConfirmBox = pcall(require, "ui/widget/confirmbox")
            if ok_cb and type(ConfirmBox) == "table" and not ConfirmBox._aire_sheet_like_mcb then
                ConfirmBox._aire_sheet_like_mcb = true
                safeWrap(ConfirmBox, "init", function(_orig, self)
                    -- Mismos botones que ConfirmBox:init de KOReader: other_buttons
                    -- son FILAS (arriba si other_buttons_first), cada botón extra
                    -- cierra salvo keep_dialog_open, y no_ok_button quita OK
                    local buttons = { {
                        { text = self.cancel_text, id = "close", callback = function()
                            if self.cancel_callback then self.cancel_callback() end
                            UIManager:close(self)
                        end },
                        { text = self.ok_text, is_enter_default = true, callback = function()
                            if self.ok_callback then self.ok_callback() end
                            if self.keep_dialog_open then return end
                            UIManager:close(self)
                        end },
                    } }
                    if self.no_ok_button then
                        table.remove(buttons[1], 2)
                    end
                    if type(self.other_buttons) == "table" then
                        local rownum = self.other_buttons_first and 0 or 1
                        for i, buttons_row in ipairs(self.other_buttons) do
                            local row = {}
                            for _j, button in ipairs(buttons_row) do
                                table.insert(row, {
                                    text = button.text,
                                    callback = function()
                                        if button.callback then button.callback() end
                                        if self.keep_dialog_open then return end
                                        UIManager:close(self)
                                    end,
                                })
                            end
                            table.insert(buttons, rownum + i, row)
                        end
                    end
                    buildConfirmSheet(self, buttons)
                end, TAG)
            end
        end
    end
end
