--[[
    aire.koplugin/styles/ui/base.lua
    Functions shared by pieces of styles/ui/. Loaded first:
    TouchMenuItem is captured here BEFORE anyone wraps TouchMenu.
--]]

local Device = require("device")
local Geom = require("ui/geometry")
local TouchMenu = require("ui/widget/touchmenu")
local logger = require("logger")
local userpatch = require("userpatch")
local Screen = Device.screen
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- shared side margin (ui/screen.lua)

-- (Interface menu options were removed: everything always enabled)
local function uiOpt(_key) return true end

local function isA(w, class) return type(w) == "table" and getmetatable(w) == class end

-- Safe getUpValue: userpatch.getUpValue crashes (and KOReader fails to start) if the
-- function does not exist, e.g. when a method name changes in a release.
-- Actual bounding box of a painted widget. FrameContainer and MovableContainer
-- only save width and height the FIRST time they paint (afterward they only
-- update x/y), so if content changes size their dimen keeps
-- the old size and "tap outside to close" fails in the leftover area.
local function liveRect(w)
    local d = w and w.dimen
    if not (d and d.x and d.y) then return d end
    local ok, size = pcall(w.getSize, w)
    if not ok or not size then return d end
    return Geom:new{ x = d.x, y = d.y, w = size.w, h = size.h }
end

-- File sizes ("33.3 kB"): decimals formatted for the chosen locale
package.loaded.aire_ui.safeWrap(require("util"), "getFriendlySize", function(orig, ...)
    return package.loaded.aire_ui.decimal(orig(...))
end, "Aire/UI")

-- Home screen dock width (screen - 2 × SIDE): maximum width for
-- windows that still float
local function dockWidth()
    return Screen:getWidth() - 2 * Screen:scaleBySize(SIDE)
end

local getUpValue = package.loaded.aire_ui.getUpValue

-- Capture upvalues BEFORE wrapping any function: once wrapped,
-- the new function no longer holds the original module's locals.
local TouchMenuItem = getUpValue(TouchMenu.updateItems, "TouchMenuItem")

-- Plugin patches run inside FileManager:init; if they fail
-- unprotected, KOReader cannot start. Here they only log a warning.
local function safePluginPatch(plugin_name, fn)
    userpatch.registerPatchPluginFunc(plugin_name, function(plugin)
        local ok, err = pcall(fn, plugin)
        if not ok then logger.warn("Aire/UI: fallo parcheando el plugin", plugin_name, err) end
    end)
end

-- Metrics shared by several pieces (bottom sheets and top menu)
-- stylua: ignore start
local SHEET = package.loaded.aire_screen.SHEET -- sheet metrics (ui/screen.lua)
local SHEET_MARGIN              = SHEET.MARGIN
local SHEET_RADIUS              = SHEET.RADIUS
local MENU_SIDE_INSET           = SHEET.MENU_SIDE_INSET
local CONFIRM_BOX_AS_SHEET      = uiOpt("confirm_sheet")   -- confirmations (have options) as bottom sheet, left-aligned text
-- stylua: ignore end

return {
    uiOpt = uiOpt,
    isA = isA,
    liveRect = liveRect,
    dockWidth = dockWidth,
    getUpValue = getUpValue,
    safePluginPatch = safePluginPatch,
    TouchMenuItem = TouchMenuItem,
    SHEET_MARGIN = SHEET_MARGIN,
    SHEET_RADIUS = SHEET_RADIUS,
    MENU_SIDE_INSET = MENU_SIDE_INSET,
    CONFIRM_BOX_AS_SHEET = CONFIRM_BOX_AS_SHEET,
}
