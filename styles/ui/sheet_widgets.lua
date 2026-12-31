--[[
    aire.koplugin/styles/ui/sheet_widgets.lua
    Piezas de las hojas (zona tocable, barra con bolita, escalones, botón redondo) y
    la franja de la barra de estado del lector, que las hojas tapan.
    Lo carga styles/ui/init.lua en su orden (recibe la tabla de styles/ui/base.lua
    y lo que exportan las piezas anteriores).
--]]

local B = ...
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local Device = require("device")
local Geom = require("ui/geometry")
local Size = require("ui/size")
local _ = require("gettext")
local Screen = Device.screen
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
local Widget = require("ui/widget/widget")
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/UI"
local S_ = function(n) return Screen:scaleBySize(n) end
local AireScreen = package.loaded.aire_screen

--===========================================================================
-- Hojas en el lector: tapan entera la barra de estado del libro (antes asomaba
-- un trozo de "177 / 312" por el hueco de debajo de la hoja)
--===========================================================================
do
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    -- Franja de la barra de estado del lector, si se ve
    local function footerStrip()
        local RUI = package.loaded["apps/reader/readerui"]
        local ui = RUI and RUI.instance
        local footer = ui and ui.view and ui.view.footer_visible and ui.view.footer
        if not footer then return nil end
        local h = footer:getHeight()
        if not h or h <= 0 then return nil end
        return Geom:new{ x = 0, y = Screen:getHeight() - h, w = Screen:getWidth(), h = h }
    end
    -- container: el que lleva la hoja (la ventana lo tiene en [1])
    local function coverFooter(container, bb)
        local strip = footerStrip()
        if not strip then return end
        bb:paintRect(strip.x, strip.y, strip.w, strip.h, WHITE)
        if not container._aire_strip then
            container._aire_strip = strip
            UIManager:setDirty(nil, "ui", strip)
        end
    end
    safeWrap(BottomContainer, "paintTo", function(orig, self, bb, x, y)
        if x == 0 and y == 0 and self.dimen and self.dimen.w == Screen:getWidth()
                and self.dimen.h == Screen:getHeight() - AireScreen.sheetBottom() then
            coverFooter(self, bb)
        end
        return orig(self, bb, x, y)
    end, TAG)
    B.coverReaderFooter = coverFooter -- (el diccionario usa otro contenedor: floating.lua)
    -- Al cerrarla, esa franja vuelve a pintarse
    safeWrap(UIManager, "close", function(orig, self, widget, ...)
        local root = type(widget) == "table" and widget[1]
        local strip = type(root) == "table" and rawget(root, "_aire_strip")
        local res = orig(self, widget, ...)
        if strip then
            root._aire_strip = nil
            self:setDirty(nil, "ui", strip)
        end
        return res
    end, TAG)
end

--===========================================================================
-- Componentes de las hojas (antes al principio de la sección 13): zona
-- tocable, barra con bolita, escalones y botón redondo
--===========================================================================

-- Zona tocable genérica: callback(ges)
local Tap = InputContainer:extend{ callback = nil }
function Tap:init()
    local s = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = s.w, h = s.h }
    self.ges_events = {
        AireTap = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
    }
end
function Tap:onAireTap(_args, ges)
    if self.callback then self.callback(ges) end
    return true
end

-- Barra fina redondeada con bolita (valor entre 0 y 1)
local SliderBar = Widget:extend{ width = 0, height = 0, ratio = 0 }
function SliderBar:getSize() return Geom:new{ w = self.width, h = self.height } end
function SliderBar:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.width, h = self.height }
    local th = S_(10)
    local ty = y + math.floor((self.height - th) / 2)
    bb:paintRoundedRect(x, ty, self.width, th, Blitbuffer.COLOR_GRAY_D, math.floor(th / 2))
    local r = math.max(0, math.min(1, self.ratio))
    local kx = x + math.floor(r * (self.width - self.height)) + math.floor(self.height / 2)
    if kx - x > th then
        bb:paintRoundedRect(x, ty, kx - x, th, Blitbuffer.COLOR_DARK_GRAY, math.floor(th / 2))
    end
    local kr = math.floor(self.height / 2) - 1
    bb:paintCircle(kx, y + math.floor(self.height / 2), kr, WHITE)
    bb:paintCircle(kx, y + math.floor(self.height / 2), kr, BLACK, S_(2))
end

-- Escalones tocables: n escalones, los k primeros rellenos
local StepBar = Widget:extend{ width = 0, height = 0, n = 1, k = 0 }
function StepBar:getSize() return Geom:new{ w = self.width, h = self.height } end
function StepBar:stepAt(px)
    local d = self.dimen
    if not d then return nil end
    local i = math.floor((px - d.x) / (d.w / self.n)) + 1
    return math.max(1, math.min(self.n, i))
end
function StepBar:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.width, h = self.height }
    local gap = self.n > 16 and S_(3) or S_(5)
    local sw = (self.width - (self.n - 1) * gap) / self.n
    for i = 1, self.n do
        local sx = x + math.floor((i - 1) * (sw + gap))
        local w = math.floor(sw)
        if i <= self.k then
            bb:paintRoundedRect(sx, y, w, self.height, Blitbuffer.COLOR_DARK_GRAY, S_(4))
        else
            bb:paintRoundedRect(sx, y, w, self.height, Blitbuffer.COLOR_GRAY_D, S_(4))
        end
    end
end

-- Botón redondo con texto (− / +)
local function roundButton(text, size, cb, hold_cb, show_parent, enabled)
    return Button:new{
        text = text, text_font_size = 22, text_font_bold = false,
        bordersize = Size.border.thin, radius = math.floor(size / 2),
        padding = 0, margin = 0, width = size, height = size - 2 * Size.border.thin,
        enabled = enabled ~= false, callback = cb, hold_callback = hold_cb, show_parent = show_parent,
        _aire_sheet_btn = true,
    }
end

return {
    Tap = Tap,
    SliderBar = SliderBar,
    StepBar = StepBar,
    roundButton = roundButton,
}
