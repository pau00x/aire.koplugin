--[[
    aire.koplugin/styles/ui/lightsheet.lua
    Custom Frontlight sheet (design 1B): brightness and warmth steps (sun icon toggles on and off); replaces Device.showLightDialog.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua
    and what sheet_*.lua export).
--]]

local B = ...
local uiOpt = B.uiOpt
local S_ = B.S_
local sheetInnerWidth = B.sheetInnerWidth
local Tap = B.Tap
local StepBar = B.StepBar
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Blitbuffer = require("ffi/blitbuffer")
local BLACK = Blitbuffer.COLOR_BLACK

if not uiOpt("sheets") then return end

-------------------------------------------------------------------------
-- Frontlight (design 1B): brightness and warmth steps,
-- − Brightness / + Brightness and Done
-------------------------------------------------------------------------
-- Shared sheet (ui/sheet.lua): frame, tap outside / Back, and refresh
local Sheet = package.loaded.aire_sheet.Sheet
local LightSheet = Sheet:extend{ full_refresh = true }

function LightSheet:init()
    self.powerd = Device:getPowerDevice()
    Sheet.init(self)
    self:build()
end

function LightSheet:flSteps()
    local p = self.powerd
    local min, max = p.fl_min or 0, p.fl_max or 24
    local stride = math.max(1, math.ceil((max - min + 1) / 25))
    return min, max, stride, math.ceil((max - min) / stride)
end

function LightSheet:setBrightness(v)
    local p = self.powerd
    local min, max = self:flSteps()
    v = math.max(min, math.min(max, v))
    if v <= min then
        if p:isFrontlightOn() then p:turnOffFrontlight() end
    else
        p:setIntensity(v)
    end
    if p.updateResumeFrontlightState then p:updateResumeFrontlightState() end
    self:refresh()
end

function LightSheet:setWarmth(v)
    local p = self.powerd
    v = math.max(p.fl_warmth_min, math.min(p.fl_warmth_max, v))
    p:setWarmth(p:fromNativeWarmth(v))
    self:refresh()
end

function LightSheet:build()
    local p = self.powerd
    local border = Size.border.thin
    local inner = sheetInnerWidth()
    local face_t = Font:getFace("tfont", 15)
    local face = Font:getFace("cfont", 15)
    local on = p:isFrontlightOn()
    local min, _max, stride, steps = self:flSteps()
    local cur = on and p:frontlightIntensity() or min

    local content = VerticalGroup:new{ align = "left" }
    -- Title (no toggle: sun icon turns off and back on)
    table.insert(content, TextWidget:new{ text = _("Frontlight"), face = face_t, fgcolor = BLACK,
        max_width = inner, padding = 0 })
    table.insert(content, VerticalSpan:new{ width = S_(10) })

    local icon_d, val_w, gap = S_(40), S_(44), S_(10)
    local bar_w = inner - icon_d - val_w - 2 * gap
    local function stepRow(icon, n, k, value_text, on_step, on_icon)
        local bar = StepBar:new{ width = bar_w, height = S_(30), n = n, k = k }
        local ic = FrameContainer:new{ bordersize = border, radius = math.floor(icon_d / 2), padding = 0,
            width = icon_d, height = icon_d,
            CenterContainer:new{ dimen = Geom:new{ w = icon_d - 2 * border, h = icon_d - 2 * border },
                IconWidget:new{ icon = icon, width = S_(22), height = S_(22), alpha = true } } }
        local val = CenterContainer:new{ dimen = Geom:new{ w = val_w, h = icon_d },
            TextWidget:new{ text = value_text, face = face, fgcolor = BLACK, padding = 0 } }
        -- Tap icon: set bar to 0
        return HorizontalGroup:new{ align = "center",
            Tap:new{ callback = function() on_icon() end, ic }, HorizontalSpan:new{ width = gap },
            Tap:new{ callback = function(ges)
                local i = ges and ges.pos and bar:stepAt(ges.pos.x)
                if i then on_step(i) end
            end, bar },
            HorizontalSpan:new{ width = gap }, val }
    end
    table.insert(content, stepRow("aire.widget.sun", steps, on and math.floor((cur - min) / stride + 0.5) or 0,
        tostring(cur), function(i)
            local target = min + i * stride
            -- tapping the last lit step turns it off (drops by one)
            if on and target == cur then target = target - stride end
            self:setBrightness(target)
        end, function()
            -- Icon: to 0 and, if tapped again, back to previous value
            if on and cur > min then
                self._prev_fl = cur
                self:setBrightness(min)
            elseif self._prev_fl then
                local v = self._prev_fl
                self._prev_fl = nil
                self:setBrightness(v)
            else
                -- off when opening the sheet: turn on with last brightness KOReader remembers
                p:toggleFrontlight()
                if p.updateResumeFrontlightState then p:updateResumeFrontlightState() end
                self:refresh()
            end
        end))
    if Device:hasNaturalLight() and p.fl_warmth_max then
        local wmin, wmax = p.fl_warmth_min or 0, p.fl_warmth_max
        local wcur = p:toNativeWarmth(p:frontlightWarmth())
        local wstride = math.max(1, math.ceil((wmax - wmin + 1) / 25))
        local wsteps = math.ceil((wmax - wmin) / wstride)
        table.insert(content, VerticalSpan:new{ width = S_(12) })
        table.insert(content, stepRow("aire.widget.warmth", wsteps, math.floor((wcur - wmin) / wstride + 0.5),
            tostring(wcur), function(i)
                local target = wmin + i * wstride
                if target == wcur then target = target - wstride end
                self:setWarmth(target)
            end, function()
                if wcur > wmin then
                    self._prev_nl = wcur
                    self:setWarmth(wmin)
                elseif self._prev_nl then
                    local v = self._prev_nl
                    self._prev_nl = nil
                    self:setWarmth(v)
                end
            end))
    end
    table.insert(content, VerticalSpan:new{ width = S_(16) })

    -- Buttons matching the sheet
    -- Shared sheet buttons (ui/sheet.lua)
    table.insert(content, package.loaded.aire_sheet.buttons({
        { text = _("− Brightness"), callback = function() self:setBrightness((on and cur or min) - stride) end },
        { text = _("+ Brightness"), callback = function() self:setBrightness((on and cur or min) + stride) end },
    }, inner))

    self:setContent(content)
end

function LightSheet:refresh()
    local old = self.sheet and self.sheet.dimen
    self:build()
    UIManager:setDirty(self, function()
        return "ui", old or self.sheet.dimen
    end)
end

function LightSheet:onCloseWidget()
    Sheet.onCloseWidget(self)
    UIManager:nextTick(function() UIManager:broadcastEvent(Event:new("HomeWidgetsRefresh")) end)
end

if Device:hasFrontlight() then
    Device.showLightDialog = function() UIManager:show(LightSheet:new{}, "ui") end
end
