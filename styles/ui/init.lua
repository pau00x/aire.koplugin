--[[
    aire.koplugin/styles/ui/init.lua
    General Aire styling across KOReader. Loaded once from main.lua and
    loads the pieces of styles/ui/ in order:

      base         shared functions and metrics (goes first: captures
                   TouchMenuItem before anyone wraps TouchMenu)
      dialogs      dialogs and notices, "Opening «Title»…", toasts
      pagination   dot pagination and empty-list notice
      touchmenu    top menu: submenus with chevron, tabs, and footer
      checkmarks   checkboxes and radio buttons with SVG icons
      titlebar     title bars, status bar, dock, and full-screen views
      menulists    KOReader lists without custom style, in cards
      progress     capsule-shaped progress bars
      sheet_buttons  bottom sheets: button metrics and styling
      sheet_dialogs  ButtonDialog and other KOReader windows as sheets
      sheet_widgets  sheet components (bars, steps, round button)
      sheet_confirm  font picker and confirmations, rebuilt as sheets
      arrows       button arrows (◁ ▷ △ ▽ ⇱ ⇲) with icons
      pickers      numbers, date, lists, and titles inside sheets
      lightsheet   custom Frontlight sheet (brightness and warmth steps)
      readermenu   reader bottom menu (ConfigDialog) as sheet
      floating     windows that still float (tap outside, border, width)
      network      Wi-Fi network list as sheet

    ORDER MATTERS: several pieces wrap the same KOReader methods
    (e.g. ButtonDialog.init). Each piece receives table B (base.lua plus what
    sheet_* export). If one fails, it logs a warning and the rest continue.
--]]

local logger = require("logger")

local UI_DIR = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$") or ""
local B

local function loadPart(name)
    local fn, err = loadfile(UI_DIR .. "/" .. name .. ".lua")
    if not fn then
        logger.warn("Aire/UI: no se pudo cargar", name, err)
        return nil
    end
    local ok, res = pcall(fn, B)
    if not ok then
        logger.warn("Aire/UI: error en", name, res)
        return nil
    end
    return res
end

B = loadPart("base") or {}
loadPart("dialogs")
loadPart("pagination")
loadPart("touchmenu")
loadPart("checkmarks")
loadPart("titlebar")
loadPart("menulists")
loadPart("progress")
for _i, name in ipairs({ "sheet_buttons", "sheet_dialogs", "sheet_widgets", "sheet_confirm" }) do
    local exported = loadPart(name) -- (what they export also goes into B)
    if type(exported) == "table" then
        for k, v in pairs(exported) do B[k] = v end
    end
end
loadPart("arrows")
loadPart("keyboard")
loadPart("pickers")
loadPart("lightsheet")
loadPart("readermenu")
loadPart("floating")
loadPart("network")

logger.dbg("Aire/UI: interfaz general aplicada desde el plugin")
