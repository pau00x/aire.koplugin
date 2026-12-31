--[[
    aire.koplugin/styles/ui/sheet_buttons.lua
    Estilo común de las hojas inferiores: medidas y botones (ButtonTable, Button).
    Lo carga styles/ui/init.lua en su orden (recibe la tabla de styles/ui/base.lua
    y lo que exportan las piezas anteriores).
--]]

local B = ...
local uiOpt = B.uiOpt
local isA = B.isA
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local AS_SHEETS = uiOpt("sheets") -- hojas abajo, a todo el ancho, como las de la Pantalla de inicio

--===========================================================================
-- ESTILO DE HOJA COMÚN (secciones 11 y 12)
-- Todas las hojas miden lo mismo: el ancho de la pantalla menos SHEET_MARGIN a
-- cada lado, da igual el ancho que pida quien las abre. Dentro, el título va en
-- negrita a la izquierda sin línea debajo y los botones son rectángulos
-- redondeados de borde fino con un hueco entre ellos (como en la hoja de la
-- Pantalla de inicio); el botón principal (el de Intro) va en negro.
--===========================================================================
local Widget = require("ui/widget/widget")
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"
local S_ = function(n) return Screen:scaleBySize(n) end
-- Medidas de las hojas: ui/screen.lua (SHEET), la única fuente
local AireScreen = package.loaded.aire_screen
local SHEET_PAD = AireScreen.SHEET.PAD
local SHEET_BTN_H = AireScreen.SHEET.BTN_H
local SHEET_BTN_RADIUS = AireScreen.SHEET.BTN_RADIUS
local SHEET_BTN_GAP = AireScreen.SHEET.BTN_GAP
local SHEET_BTN_FONT = AireScreen.SHEET.BTN_FONT

-- Ancho exterior de cualquier hoja y ancho útil dentro de ella
local sheetWidth, sheetInnerWidth = AireScreen.sheetWidth, AireScreen.sheetInnerWidth
-- (para parches de la comunidad que los leían de aquí; Aire usa ui/screen.lua)
ButtonDialog.aire_sheetWidth = sheetWidth
ButtonDialog.aire_sheetInnerWidth = sheetInnerWidth

-- > 0 mientras se monta una hoja: las tablas de botones que se creen entonces
-- toman el estilo de hoja
local sheet_depth = 0
-- true mientras se monta una ventana que no es una hoja (p. ej. el diccionario):
-- botones con el estilo de hoja, pero sin ensanchar la tabla al ancho de hoja
local keep_table_width = false
-- Fondo del botón principal (objeto propio para reconocerlo después)
local PRIMARY_BG = Blitbuffer.Color8(0)
local in_sheet_table = false

local function withSheetStyle(fn, ...)
    sheet_depth = sheet_depth + 1
    local res = { pcall(fn, ...) }
    sheet_depth = sheet_depth - 1
    if not res[1] then error(res[2], 0) end
    table.remove(res, 1)
    return unpack(res)
end

-- Botones con el estilo de hoja en una ventana con su propio ancho
local function withSheetButtons(fn, ...)
    local prev = keep_table_width
    keep_table_width = true
    local res = { pcall(withSheetStyle, fn, ...) }
    keep_table_width = prev
    if not res[1] then error(res[2], 0) end
    table.remove(res, 1)
    return unpack(res)
end

-- Hueco entre filas de botones; con line = true lleva una línea fina gris en
-- medio (separador de grupo)
local SheetGap = Widget:extend{ width = 0, height = 0, line = false }
function SheetGap:getSize() return Geom:new{ w = self.width, h = self.height } end
function SheetGap:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.width, h = self.height }
    if self.line then
        local lh = Size.line.thin
        bb:paintRect(x, y + math.floor((self.height - lh) / 2), self.width, lh, Blitbuffer.COLOR_LIGHT_GRAY)
    end
end

if AS_SHEETS and not ButtonTable._aire_sheet_style_patched then
    ButtonTable._aire_sheet_style_patched = true

    safeWrap(ButtonTable, "init", function(orig_bt_init, self, ...)
        if sheet_depth <= 0 or self._aire_no_sheet_style then return orig_bt_init(self, ...) end
        local inner = sheetInnerWidth()
        if not keep_table_width and self.width and self.width < inner and self.width >= inner - 3 * Size.padding.default then
            self.width = inner
        end
        -- (diccionario: tabla algo más estrecha para igualar el margen lateral al de abajo)
        local shrink = keep_table_width and rawget(ButtonTable, "_aire_shrink")
        if shrink and self.width then self.width = self.width - shrink end
        -- Casuística de botones en hojas:
        --   · aceptar / principal -> negro
        --   · resto (opciones, acciones, cancelar) -> blanco
        local function isPrimaryBtn(b)
            if type(b) ~= "table" then return false end
            return b.is_enter_default or b.id == "ok" or b.id == "apply" or b.id == "save"
        end
        local orig_buttons = self.buttons
        local styled = {}
        -- Sin el botón "Cerrar": las hojas se cierran tocando fuera o con Atrás
        -- ("Cancelar", junto a otra acción, se queda). El de id "close" se
        -- deja: InputDialog y KeyboardLayoutDialog lo pulsan por dentro al tocar
        -- fuera o con Atrás (onCloseDialog), salvo donde se pide quitarlo
        -- (diccionario: _aire_drop_close, se cierra por su cuenta)
        local CLOSE_TEXT = _("Close")
        local drop_close_id = rawget(ButtonTable, "_aire_drop_close")
        local function isCloseBtn(b)
            return type(b) == "table" and b.text == CLOSE_TEXT and (b.id ~= "close" or drop_close_id)
                and not rawget(ButtonTable, "_aire_keep_close")
        end
        for _i, row in ipairs(orig_buttons or {}) do
            local new_row = {}
            for _j, b in ipairs(row) do
                if not isCloseBtn(b) then table.insert(new_row, b) end
            end
            -- una fila que solo tenía "Cerrar" desaparece
            if #new_row > 0 or #row == 0 then table.insert(styled, new_row) end
        end
        local filtered = styled
        styled = {}
        -- Ventanas de "Cancelar | Acción" que no marcan cuál es la principal
        -- (renombrar, buscar en colecciones, guardar un catálogo…) y las de un
        -- solo botón (temporizador): la acción va en negro como en las demás
        local auto_primary
        do
            local cancel_text, has_primary, has_cancel, actions, only = _("Cancel"), false, false, 0, nil
            for _i, row in ipairs(filtered) do
                for _j, b in ipairs(row) do
                    if isPrimaryBtn(b) then has_primary = true
                    elseif type(b) == "table" and (b.id == "close" or b.text == cancel_text) then has_cancel = true
                    else actions, only = actions + 1, b end
                end
            end
            local had_close = false
            for _i, row in ipairs(orig_buttons or {}) do
                for _j, b in ipairs(row) do if isCloseBtn(b) then had_close = true end end
            end
            if not has_primary and actions == 1 and type(only) == "table" and only.text
                    and (has_cancel or had_close) then
                auto_primary = only
            end
            -- Formularios (con teclado): "Cancelar … Aplicar" en la última fila; la
            -- última es la que los envía (Wallabag, Buscar metadatos de Calibre)
            local last_row = filtered[#filtered]
            if not has_primary and not auto_primary and last_row and #last_row > 1
                    and type(self.show_parent) == "table" and type(self.show_parent.getInputText) == "function" then
                local first, last = last_row[1], last_row[#last_row]
                if type(first) == "table" and (first.id == "close" or first.text == cancel_text)
                        and type(last) == "table" and last.text then
                    auto_primary = last
                end
            end
        end
        for i, row in ipairs(filtered) do
            local new_row = {}
            for j, b in ipairs(row) do
                local set_font = type(b) == "table" and (b.text or b.text_func)
                local primary = (isPrimaryBtn(b) or rawequal(b, auto_primary)) and rawequal(b.background, nil)
                if set_font or primary then
                    local c = setmetatable({}, { __index = b })
                    if set_font then c.font_size = SHEET_BTN_FONT end
                    if primary then c.background = PRIMARY_BG end
                    new_row[j] = c
                else
                    new_row[j] = b
                end
            end
            styled[i] = new_row
        end
        self.buttons = styled
        self.sep_width = S_(SHEET_BTN_GAP)
        in_sheet_table = true
        local ok, err = pcall(orig_bt_init, self, ...)
        in_sheet_table = false
        self.buttons = orig_buttons
        self.sep_width = Size.line.medium -- para las líneas que se añaden al desplazar
        if not ok then error(err, 0) end
        -- Líneas entre filas -> huecos (o línea fina si separan grupos);
        -- líneas entre columnas -> en blanco
        local ok2, err2 = pcall(function()
            local c = self.container
            local uniform = keep_table_width -- (diccionario) mismo hueco entre filas que entre columnas
            for i = 1, #c do
                local w = c[i]
                if uniform and i > 1 and i < #c and isA(w, VerticalSpan) then
                    c[i] = SheetGap:new{ width = 0, height = 0 }
                elseif isA(w, LineWidget) and w.dimen then
                    local is_group = w._aire_group_sep
                    c[i] = SheetGap:new{ width = w.dimen.w, height = is_group and S_(18) or w.dimen.h, line = is_group }
                elseif isA(w, HorizontalGroup) then
                    for _k, x in ipairs(w) do
                        if isA(x, LineWidget) then x.background = Blitbuffer.COLOR_WHITE end
                    end
                end
            end
            if c.resetLayout then c:resetLayout() end
        end)
        if not ok2 then logger.warn("Aire/UI: estilo de hoja en botones:", err2) end
    end, TAG)

    -- Botón principal: negro; desactivado, como los demás desactivados (blanco
    -- con el texto gris)
    local function stylePrimary(btn)
        btn.frame.color = Blitbuffer.COLOR_BLACK
        btn.frame.background = btn.enabled and PRIMARY_BG or Blitbuffer.COLOR_WHITE
        if btn.label_widget and btn.text then
            btn.label_widget.fgcolor = btn.enabled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_DARK_GRAY
        end
    end
    safeWrap(Button, "init", function(orig_btn_init, self, ...)
        local sheet_text = false
        if in_sheet_table and (self.bordersize or 0) == 0 then
            self.bordersize = Size.border.thin
            self.radius = S_(SHEET_BTN_RADIUS)
            if (self.text or (keep_table_width and self.text_func)) and not self.height then
                local pv = self.padding_v or self.padding or 0
                self.height = math.max(S_(20), S_(SHEET_BTN_H) - 2 * pv - 2 * self.bordersize)
            end
            self._aire_primary = rawequal(self.background, PRIMARY_BG)
            self._aire_sheet_btn = true
            -- Todos los botones de hoja con la misma letra (BTN_FONT, sin
            -- negrita, como los de Aire). KOReader encogía la de cada botón que
            -- no cabía: aquí no se encoge (abajo, si no cabe, va en dos líneas)
            if self.text and not self.menu_style then
                self.text_font_face = "cfont"
                self.text_font_size = SHEET_BTN_FONT
                self.text_font_bold = false
                self.avoid_text_truncation = false
                sheet_text = true
            end
        end
        orig_btn_init(self, ...)
        if sheet_text and self.label_widget and self.label_container
                and self.label_widget.isTruncated and self.label_widget:isTruncated() then
            -- No cabe en una línea: dos líneas con la misma letra
            local ok_l, err_l = pcall(function()
                local TBW = require("ui/widget/textboxwidget")
                local d = self.label_container.dimen
                local lw = TBW:new{
                    text = self.label_widget.text, lang = self.lang, width = self.label_widget.max_width or d.w,
                    height = d.h, height_adjust = true, height_overflow_show_ellipsis = true,
                    alignment = self.align == "left" and "left" or "center", line_height = 0,
                    -- (el color va al crearlo: un TextBoxWidget no lo cambia después)
                    fgcolor = self._aire_primary
                        and (self.enabled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_DARK_GRAY)
                        or self.label_widget.fgcolor,
                    bgcolor = self._aire_primary and not self.enabled and Blitbuffer.COLOR_WHITE or self.background, bold = false,
                    face = Font:getFace("cfont", SHEET_BTN_FONT),
                }
                self.label_widget:free(true)
                self.label_widget = lw
                self.label_container[1] = lw
            end)
            if not ok_l then logger.warn("Aire/UI: botón en dos líneas:", err_l) end
        end
        if self._aire_primary and self.frame then stylePrimary(self) end
    end, TAG)
    -- Resaltado al tocar: KOReader invierte el rectángulo entero (esquinas
    -- cuadradas negras fuera del borde redondeado). En los botones de las hojas
    -- se invierten el fondo y el texto, respetando las esquinas.
    safeWrap(Button, "_doFeedbackHighlight", function(orig_do_hl, self, ...)
        if not (self._aire_sheet_btn and self.text and self[1] and self.label_widget) then
            return orig_do_hl(self, ...)
        end
        if not self._aire_hl then
            self._aire_hl = true
            self[1].background = self[1].background:invert()
            self.label_widget.fgcolor = self.label_widget.fgcolor:invert()
        end
        local UIManager = require("ui/uimanager")
        UIManager:widgetRepaint(self[1], self[1].dimen.x, self[1].dimen.y)
        UIManager:setDirty(nil, "fast", self[1].dimen)
    end, TAG)
    safeWrap(Button, "_undoFeedbackHighlight", function(orig_undo_hl, self, is_translucent, ...)
        if not (self._aire_sheet_btn and self.text and self[1] and self.label_widget) then
            return orig_undo_hl(self, is_translucent, ...)
        end
        if self._aire_hl then
            self._aire_hl = nil
            self[1].background = self[1].background:invert()
            self.label_widget.fgcolor = self.label_widget.fgcolor:invert()
        end
        local UIManager = require("ui/uimanager")
        UIManager:widgetRepaint(self[1], self[1].dimen.x, self[1].dimen.y)
        if is_translucent then
            UIManager:setDirty(self.show_parent, "ui", self[1].dimen)
        else
            UIManager:setDirty(nil, self.enabled and "fast" or "ui", self[1].dimen)
        end
    end, TAG)

    -- Que el texto del botón negro siga en blanco al activarlo/desactivarlo
    for _i, name in ipairs({ "enable", "disable" }) do
        local orig = Button[name]
        Button[name] = function(btn, ...)
            local res = orig(btn, ...)
            if btn._aire_primary and btn.text and btn.label_widget then
                if btn.frame then stylePrimary(btn) end
                if btn.label_widget.update then btn.label_widget:update() end
            end
            return res
        end
    end
end

return {
    SHEET_PAD = SHEET_PAD,
    SHEET_BTN_H = SHEET_BTN_H,
    SHEET_BTN_RADIUS = SHEET_BTN_RADIUS,
    SHEET_BTN_GAP = SHEET_BTN_GAP,
    SHEET_BTN_FONT = SHEET_BTN_FONT,
    S_ = S_,
    sheetWidth = sheetWidth,
    sheetInnerWidth = sheetInnerWidth,
    withSheetStyle = withSheetStyle,
    withSheetButtons = withSheetButtons,
    -- Contador vivo: se lee con una función (un valor copiado se quedaría en 0)
    sheetDepth = function() return sheet_depth end,
}
