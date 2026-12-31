--[[
    aire.koplugin/styles/ui/arrows.lua
    Flechas de los botones de KOReader (◁ ▷ △ ▽ ⇱ ⇲…: búsqueda en el libro, visor
    y editor de texto) con los iconos aire.chevron.*.
    El botón sigue siendo de texto para KOReader (activar, desactivar, resaltar):
    solo cambia lo que se pinta.
--]]

local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local Widget = require("ui/widget/widget")
local AireUI = package.loaded.aire_ui
local S = AireUI.S

local B = ...
if Button._aire_arrows then return end
Button._aire_arrows = true

local ICONS = {
    ["◁"] = "aire.chevron.left", ["▷"] = "aire.chevron.right",
    ["△"] = "aire.chevron.up", ["▽"] = "aire.chevron.down",
    ["⇱"] = "aire.chevron.top", ["⇲"] = "aire.chevron.bottom",
    ["▕◁"] = "aire.chevron.first", ["▷▏"] = "aire.chevron.last",
}
for glyph, icon in pairs({ ["▕◁"] = "aire.chevron.first", ["▷▏"] = "aire.chevron.last" }) do
    ICONS[BD.ltr(glyph)] = icon -- (así llegan con la interfaz de derecha a izquierda)
end

-- Icono que obedece a fgcolor, como un TextWidget: negro, blanco o desactivado
local ArrowIcon = Widget:extend{ icon = nil, size = nil, fgcolor = nil }

function ArrowIcon:init()
    self.img = IconWidget:new{ icon = self.icon, width = self.size, height = self.size, alpha = true }
end

function ArrowIcon:getSize() return Geom:new{ w = self.size, h = self.size } end

function ArrowIcon:paintTo(bb, x, y)
    local tone = self.fgcolor and self.fgcolor:getColor8().a or 0
    self.img.dim = tone > 0x40 and tone < 0xC0 or nil
    if tone >= 0xC0 then
        -- Blanco sobre negro: se pinta sobre blanco y se invierte su recuadro
        bb:paintRect(x, y, self.size, self.size, Blitbuffer.COLOR_WHITE)
        self.img:paintTo(bb, x, y)
        bb:invertRect(x, y, self.size, self.size)
    else
        self.img:paintTo(bb, x, y)
    end
end

function ArrowIcon:free() self.img:free() end

B.ToneIcon = ArrowIcon -- (también las teclas: keyboard.lua)

AireUI.safeWrap(Button, "init", function(orig, self, ...)
    orig(self, ...)
    local icon = type(self.text) == "string" and ICONS[self.text]
    if not (icon and self.label_container and self.label_widget) then return end
    local d = self.label_container.dimen
    local size = math.min(S(26), math.max(d.h, S(16)))
    local arrow = ArrowIcon:new{ icon = icon, size = size, fgcolor = self.label_widget.fgcolor }
    self.label_widget:free()
    self.label_widget = arrow
    self.label_container[1] = arrow
end, "Aire/UI")
