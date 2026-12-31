--[[
    aire.koplugin/styles/ui/keyboard.lua
    Teclado en pantalla de KOReader (VirtualKeyboard) con el estilo de Aire:
    teclas redondeadas con borde fino, la letra de la interfaz e iconos aire.key.*.

      - Las que no escriben (mayúsculas, borrar, símbolos, idioma, flechas,
        intro), en gris; la de mayúsculas o símbolos, en negro mientras está activa.
      - Al pulsar, la tecla sale un momento en negro.
      - Variantes al mantener pulsada una tecla: las mismas teclas en una hoja.
    Las distribuciones, el sitio de las teclas, los gestos y los ajustes de
    KOReader (bordes, compacto, negrita, tamaño de letra) siguen siendo los suyos.
--]]

local B = ...

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VirtualKeyboard = require("ui/widget/virtualkeyboard")
local logger = require("logger")
local AireUI = package.loaded.aire_ui
local S, BLACK, WHITE, safeWrap, getUpValue = AireUI.S, AireUI.BLACK, AireUI.WHITE, AireUI.safeWrap, AireUI.getUpValue
local TAG = "Aire/Keyboard"

if VirtualKeyboard._aire_styled then return end

local VirtualKey = getUpValue(VirtualKeyboard.addKeys, "VirtualKey")
local VirtualKeyPopup = VirtualKey and getUpValue(VirtualKey.init, "VirtualKeyPopup")
if not (VirtualKey and VirtualKeyPopup and B.ToneIcon) then
    logger.warn(TAG .. ": no se encuentran las teclas; se queda el de KOReader")
    return
end
VirtualKeyboard._aire_styled = true
VirtualKeyboard.key_padding = S(4)

-- Rótulos de KOReader (los tres primeros, de su letra de símbolos) -> icono
local ICONS = {
    ["\u{ED35}"] = "aire.key.shift", ["\u{ED31}"] = "aire.key.capslock", ["\u{E76D}"] = "aire.key.backspace",
    ["⮠"] = "aire.key.enter", ["←"] = "aire.key.left", ["→"] = "aire.key.right",
    ["↑"] = "aire.key.up", ["↓"] = "aire.key.down", ["🌐"] = "aire.widget.globe",
}

local function setTone(key, bg, fg)
    key[1].background = bg
    if key._aire_label then key._aire_label.fgcolor = fg end
end

local function isSpecial(key)
    local kb = key.keyboard
    if ICONS[key.label] then return true end
    for _i, keys in ipairs({ kb.shiftmode_keys, kb.symbolmode_keys, kb.umlautmode_keys, kb.utf8mode_keys }) do
        if keys[key.label] ~= nil or (key.key and keys[key.key] ~= nil) then return true end
    end
    return false
end

safeWrap(VirtualKey, "init", function(orig, self, ...)
    local borders = G_reader_settings:nilOrTrue("keyboard_key_border")
    if borders then self.bordersize = Size.border.thin end
    -- Letra de la interfaz en vez de la de máquina de escribir
    local own, get = rawget(Font, "getFace"), Font.getFace
    Font.getFace = function(font, name, ...)
        return get(font, name == "infont" and "cfont" or name, ...)
    end
    local ok, err = pcall(orig, self, ...)
    Font.getFace = own
    if not ok then error(err, 0) end

    local frame = self[1]
    local center = frame[1]
    frame.color = AireUI.GRAY
    frame.radius = S(7)
    local label = center[1]
    if self.alt_label then
        -- Rótulo y signo de la esquina, uno sobre otro. El signo, más pequeño
        -- que en KOReader: con la letra de la interfaz chocaba con el rótulo
        local corner, old = label[2], label[2][1]
        corner[1] = TextWidget:new{ text = self.alt_label, bold = self.bold or false, fgcolor = old.fgcolor, padding = 0,
            face = Font:getFace("cfont", math.max(8, math.floor(self.face.orig_size * 0.6))) }
        old:free()
        corner.dimen.w = corner[1]:getSize().w
        label = label[1][1]
    elseif not self.icon and ICONS[self.label] then
        label:free()
        -- (el globo ocupa todo su dibujo; los demás dejan margen)
        local scale = self.label == "🌐" and 0.9 or 1.4
        local size = math.min(math.ceil(self.face.size * scale), center.dimen.w, center.dimen.h)
        label = B.ToneIcon:new{ icon = ICONS[self.label], size = size }
        center[1] = label
    end
    self._aire_label = not self.icon and label or nil
    -- (KOReader marca con COLOR_LIGHT_GRAY la que está activa)
    if frame.background == Blitbuffer.COLOR_LIGHT_GRAY then
        setTone(self, BLACK, WHITE)
    elseif isSpecial(self) then
        frame.background = AireUI.GRAY_CARD
    end
end, TAG)

-- Al pulsar: en negro. KOReader dibujaba un recuadro cuadrado por dentro
safeWrap(VirtualKey, "invert", function(orig, self, invert, hold)
    if invert then
        self._aire_rest = self._aire_rest or { self[1].background, self._aire_label and self._aire_label.fgcolor }
        setTone(self, BLACK, WHITE)
    elseif self._aire_rest then
        setTone(self, self._aire_rest[1], self._aire_rest[2] or BLACK)
        self._aire_rest = nil
    end
    self:update_keyboard(hold, true)
end, TAG)

-- Con botones de dirección: la tecla elegida, con el borde negro y grueso
safeWrap(VirtualKey, "onFocus", function(orig, self)
    self[1].color = BLACK
    return orig(self)
end, TAG)
safeWrap(VirtualKey, "onUnfocus", function(orig, self)
    self[1].color = AireUI.GRAY
    return orig(self)
end, TAG)

safeWrap(VirtualKeyPopup, "init", function(orig, self, ...)
    orig(self, ...)
    local frame = self[1] and self[1][1]
    if not frame then return end
    frame.background = WHITE
    frame.color = BLACK
    frame.radius = S(10)
    -- La letra original (KOReader la pone en gris oscuro)
    for _i, row in ipairs(self.layout) do
        for _j, key in ipairs(row) do
            if key[1].background == Blitbuffer.COLOR_LIGHT_GRAY then key[1].background = AireUI.GRAY_CARD end
        end
    end
end, TAG)

safeWrap(VirtualKeyboard, "addKeys", function(orig, self, ...)
    orig(self, ...)
    local frame = self[1] and self[1][1]
    if not frame then return end
    frame.background = WHITE
    frame.color = WHITE
    -- Raya de arriba solo si encima no hay una hoja (editor a pantalla completa)
    safeWrap(frame, "paintTo", function(orig_paint, fr, bb, x, y)
        orig_paint(fr, bb, x, y)
        local parent = self.inputbox and self.inputbox.parent
        if not (parent and parent.dialog_frame and not parent.fullscreen) then
            bb:paintRect(x, y, self.width, Size.line.thin, AireUI.GRAY)
        end
    end, TAG)
end, TAG)
