--[[
    aire.koplugin/styles/ui/network.lua
    Wi-Fi network list (NetworkSetting) as an Aire sheet: title, one row per
    network with its signal icon, and action on the right ("Disconnect",
    "Edit"). KOReader used a fixed-height window with gray stripes.
    Connecting, saving password, and forgetting remain KOReader's.
    Loaded by styles/ui/init.lua in order (receives the table from styles/ui/base.lua).
--]]

local B = ...
if not B.uiOpt("sheets") then return end
local Blitbuffer = require("ffi/blitbuffer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ListView = require("ui/widget/listview")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local AireScreen = package.loaded.aire_screen
local AireUI = package.loaded.aire_ui
local safeWrap, S, face = AireUI.safeWrap, AireUI.S, AireUI.face
local TAG = "Aire/Network"

local ok, NetworkSetting = pcall(require, "ui/widget/networksetting")
if not ok or type(NetworkSetting) ~= "table" or NetworkSetting._aire_styled then return end
local NetworkItem = B.getUpValue(NetworkSetting.init, "NetworkItem")
if type(NetworkItem) ~= "table" then
    logger.warn("Aire/Network: no se encontró NetworkItem")
    return
end
NetworkSetting._aire_styled = true

local MAX_ROWS = 8

local function signalIcon(info)
    local q, level = info.signal_quality or 0, 0
    if q > 80 then level = 100 elseif q > 55 then level = 75 elseif q > 30 then level = 50 elseif q > 5 then level = 25 end
    return string.format(info.flags:find("WPA") and "wifi.secure.%d" or "wifi.open.%d", level)
end

safeWrap(NetworkItem, "init", function(_orig, self)
    local L = AireScreen.LIST
    self.height = S(AireScreen.SHEET.ROW_H)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.info.ssid = self.info.ssid or "[hidden]"
    self.info.flags = self.info.flags or ""
    self.display_ssid = util.fixUtf8(self.info.ssid, "�")
    self.btn_disconnect, self.btn_edit_nw = nil, nil

    -- Right zone: slightly taller and wider than its text, for touch
    local function action(text)
        return FrameContainer:new{ bordersize = 0, padding = 0, padding_left = S(16),
            padding_top = S(12), padding_bottom = S(12),
            TextWidget:new{ text = text, face = face(false, L.VALUE), fgcolor = Blitbuffer.COLOR_DARK_GRAY, padding = 0 } }
    end
    local right
    if self.info.connected then
        self.btn_disconnect = action(_("Disconnect"))
        right = self.btn_disconnect
        self.setting_ui:setConnectedItem(self)
    elseif self.info.password then
        self.btn_edit_nw = action(_("Edit"))
        right = self.btn_edit_nw
    end
    local icon_w = S(AireScreen.SHEET.ICON)
    self.content_container = OverlapGroup:new{
        dimen = self.dimen:copy(),
        LeftContainer:new{ dimen = self.dimen:copy(), HorizontalGroup:new{
            IconWidget:new{ icon = signalIcon(self.info), width = icon_w, height = icon_w, alpha = true },
            HorizontalSpan:new{ width = S(L.ICON_GAP) },
            TextWidget:new{ text = self.display_ssid, padding = 0,
                face = face(self.info.connected == true, AireScreen.SHEET.ROW_FONT),
                max_width = self.width - icon_w - S(L.ICON_GAP) - (right and right:getSize().w or 0) },
        } },
    }
    -- (KOReader removes this item, #2, when forgetting a network)
    if right then
        table.insert(self.content_container, RightContainer:new{ dimen = self.dimen:copy(), right })
    end
    self[1] = FrameContainer:new{ padding = 0, margin = 0, bordersize = 0, width = self.width,
        background = Blitbuffer.COLOR_WHITE, self.content_container }
    self.ges_events.TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } }
end, TAG)

safeWrap(NetworkSetting, "init", function(orig, self, ...)
    -- KOReader init: tap-outside close and auto-connect. Rows
    -- are rebuilt here at sheet width
    local Sheet = package.loaded.aire_sheet
    local inner = AireScreen.sheetInnerWidth()
    self.width = inner
    local res = { orig(self, ...) }
    local items = {}
    for _i, info in ipairs(self.network_list) do
        table.insert(items, NetworkItem:new{ width = inner, info = info, setting_ui = self })
    end
    local row_h = S(AireScreen.SHEET.ROW_H)
    local rows = math.min(MAX_ROWS, #items)
    local content = VerticalGroup:new{ align = "left", Sheet.title(_("Wi-Fi networks"), inner) }
    if #items == 0 then
        table.insert(content, TextWidget:new{ text = _("No networks found"), padding = 0,
            face = face(false, AireScreen.SHEET.BODY_FONT), fgcolor = Blitbuffer.COLOR_DARK_GRAY })
    else
        local pages, pager
        if #items > rows then
            pages = TextWidget:new{ text = "1 / 1", padding = 0,
                face = face(false, AireScreen.SHEET.SUB_FONT), fgcolor = Blitbuffer.COLOR_DARK_GRAY }
            pager = RightContainer:new{ dimen = Geom:new{ w = inner, h = pages:getSize().h }, pages }
        end
        table.insert(content, ListView:new{
            padding = 0, items = items, width = inner, height = rows * row_h,
            page_update_cb = function(cur, total)
                if pages then pages:setText(cur .. " / " .. total) end
                UIManager:setDirty(self, function() return "ui", self.popup and self.popup.dimen end)
            end,
        })
        if pager then table.insert(content, pager) end
    end
    self.popup, self[1] = Sheet.frame(content, self)
    return unpack(res)
end, TAG)
