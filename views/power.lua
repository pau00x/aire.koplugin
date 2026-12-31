--[[
    aire.koplugin/views/power.lua
    Power menu: bottom sheet with options supported by the device.
    Loaded from main.lua as a mixin (adds methods to Aire).
    NOTE: do not use "_" as a loop variable (shadows gettext).
--]]

return function(Aire, ctx)
    -- Shared modules and values declared inside here: so they do not count
    -- as upvalues of this function (LuaJIT allows 60).
    local Blitbuffer = require("ffi/blitbuffer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Device = require("device")
    local FileManager = require("apps/filemanager/filemanager")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local IconWidget = require("ui/widget/iconwidget")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local NetworkMgr = require("ui/network/manager")
    local OverlapGroup = require("ui/widget/overlapgroup")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local Size = require("ui/size")
    local TextWidget = require("ui/widget/textwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local Widget = require("ui/widget/widget")
    local logger = require("logger")
    local _ = require("gettext")
    local C_ = _.pgettext
    local T = require("ffi/util").template
    local S = ctx.S
    local face = ctx.face
    local tappable = ctx.tappable

    ---------------------------------------------------------------------------
    -- Power menu: bottom sheet (design C)
    --
    --   KOReader 2026.07.2                  Update       <- with KOReader and Aire, asks which
    --   Aire 0.1.0 (gray)
    --   [ Aire 0.2.0 available        (Update) ]         <- only if new version exists
    --   [   Sleep (black)    ]  [ Power off (border) ]   <- large
    --     (Reboot)         (KOReader)      (Exit)          <- small circles
    --
    -- Only options supported by the device appear. Tapping outside closes it.
    ---------------------------------------------------------------------------

    -- White icon (for black backgrounds): paint on white and invert
    local InvertedIcon = Widget:extend{ icon = nil, size = nil }
    function InvertedIcon:init()
        self.iw = IconWidget:new{ icon = self.icon, width = self.size, height = self.size, alpha = true }
    end
    function InvertedIcon:getSize() return Geom:new{ w = self.size, h = self.size } end
    function InvertedIcon:paintTo(bb, x, y)
        bb:paintRect(x, y, self.size, self.size, Blitbuffer.COLOR_WHITE)
        self.iw:paintTo(bb, x, y)
        bb:invertRect(x, y, self.size, self.size)
    end
    function InvertedIcon:free() if self.iw then self.iw:free() end end

    -- Shared sheet (ui/sheet.lua): frame, tap outside / Back, and refresh
    local PowerSheet = package.loaded.aire_sheet.Sheet:extend{
        entries = nil,   -- { sleep, poweroff, reboot, restart, exit, update, update_aire, start_aire_update, choose_update } -> function
        version = nil,
        aire_version = nil,   -- "Aire 0.1.0"
        aire_installed = nil, -- "0.1.0"
        aire_latest = nil,    -- already known new version (card), or nil
    }

    function PowerSheet:init()
        package.loaded.aire_sheet.Sheet.init(self)
        local st = package.loaded.aire_screen.SHEET -- sheet metrics (ui/screen.lua)
        local btn_gap = S(st.BTN_GAP)
        local border = Size.border.thin
        local inner_w = package.loaded.aire_screen.sheetInnerWidth()
        local E = self.entries
        local BLACK_C, WHITE_C = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

        local function run(fn)
            return function()
                UIManager:close(self)
                fn()
            end
        end

        local content = VerticalGroup:new{ align = "left" }

        -- Header: KOReader and Aire below in gray (versions) on the left;
        -- single "Update" on the right, asking which if both exist
        local on_update = E.update
        if E.update and E.update_aire and E.choose_update then
            on_update = function() E.choose_update(E.update) end
        elseif E.update_aire then
            on_update = E.update_aire
        end
        -- Shared sheet header (ui/sheet.lua): KOReader and Aire below;
        -- gap is added by the row ("Update" goes on the right)
        local names = package.loaded.aire_sheet.header(self.version or "KOReader",
            self.aire_version and { self.aire_version } or nil,
            inner_w - S(120), { no_gap = true })
        local head_h = math.max(S(30), names:getSize().h)
        local head = OverlapGroup:new{
            dimen = Geom:new{ w = inner_w, h = head_h },
            LeftContainer:new{ dimen = Geom:new{ w = inner_w, h = head_h }, names },
        }
        if on_update then
            table.insert(head, RightContainer:new{
                dimen = Geom:new{ w = inner_w, h = head_h },
                tappable(HorizontalGroup:new{
                    align = "center",
                    IconWidget:new{ icon = "aire.update", width = S(18), height = S(18), alpha = true },
                    HorizontalSpan:new{ width = S(6) },
                    TextWidget:new{ text = _("Update"), face = face(false, 13), fgcolor = BLACK_C, padding = 0 },
                }, run(on_update), nil, { h = S(10), v = S(10) }),
            })
        end
        table.insert(content, head)
        table.insert(content, VerticalSpan:new{ width = S(10) })

        -- Card only if a new Aire version is already known
        local latest = self.aire_latest
        if latest and E.start_aire_update then
            local P = package.loaded.aire_pages
            local card_in = P.cardInner(inner_w)
            local pill_w = S(110)
            local text_w = card_in - pill_w - S(8)
            local txt = VerticalGroup:new{
                align = "left",
                TextWidget:new{ text = T(_("Aire %1 available"), latest.version), face = face(true, 14),
                    fgcolor = BLACK_C, max_width = text_w, padding = 0 },
                VerticalSpan:new{ width = S(2) },
                TextWidget:new{ text = T(_("You have version %1"), self.aire_installed or "?"), face = face(false, 12),
                    fgcolor = P.GRAY_DARK, max_width = text_w, padding = 0 },
            }
            local row_h = math.max(txt:getSize().h, S(36))
            table.insert(content, P.card(package.loaded.aire_ui.sides(card_in, row_h, txt,
                P.pill(_("Update"), pill_w, run(function() E.start_aire_update(latest) end),
                    { primary = true, font = 13, height = S(36) })), inner_w))
            table.insert(content, VerticalSpan:new{ width = S(10) })
        end

        -- Large buttons: Sleep (black) and Power off (border)
        local big = {}
        if E.sleep then table.insert(big, { icon = "aire.moon", text = C_("aire", "Sleep"), fn = E.sleep, dark = true }) end
        if E.poweroff then table.insert(big, { icon = "aire.power", text = _("Power off"), fn = E.poweroff }) end
        if #big > 0 then
            local gap = btn_gap
            local bw = math.floor((inner_w - (#big - 1) * gap) / #big)
            local bh = S(84)
            local row = HorizontalGroup:new{ align = "center" }
            for k, b in ipairs(big) do
                if k > 1 then table.insert(row, HorizontalSpan:new{ width = gap }) end
                local filled = b.dark
                local fg = filled and WHITE_C or BLACK_C
                local icon = filled and InvertedIcon:new{ icon = b.icon, size = S(28) }
                    or IconWidget:new{ icon = b.icon, width = S(28), height = S(28), alpha = true }
                local box = FrameContainer:new{
                    bordersize = border,
                    color = BLACK_C,
                    background = filled and BLACK_C or WHITE_C,
                    radius = S(st.BTN_RADIUS), -- (ui/screen.lua, like other buttons)
                    padding = 0,
                    width = bw,
                    height = bh,
                    CenterContainer:new{
                        dimen = Geom:new{ w = bw - 2 * border, h = bh - 2 * border },
                        VerticalGroup:new{
                            align = "center",
                            icon,
                            VerticalSpan:new{ width = S(6) },
                            TextWidget:new{ text = b.text, face = face(true, 14), fgcolor = fg, padding = 0 },
                        },
                    },
                }
                table.insert(row, tappable(box, run(b.fn)))
            end
            table.insert(content, row)
            table.insert(content, VerticalSpan:new{ width = S(16) })
        end

        -- Small buttons: circle with icon and label below
        local small = {}
        if E.reboot then table.insert(small, { icon = "aire.reboot", text = _("Restart"), fn = E.reboot }) end
        if E.restart then table.insert(small, { icon = "aire.restart", text = _("KOReader"), fn = E.restart }) end
        if E.exit then table.insert(small, { icon = "aire.exit", text = _("Exit"), fn = E.exit }) end
        if #small > 0 then
            local cw = math.floor(inner_w / #small)
            local d = S(48)
            local row = HorizontalGroup:new{ align = "top" }
            for _i, b in ipairs(small) do
                local circle = FrameContainer:new{
                    bordersize = border,
                    color = BLACK_C,
                    radius = math.floor(d / 2),
                    padding = 0,
                    width = d,
                    height = d,
                    CenterContainer:new{
                        dimen = Geom:new{ w = d - 2 * border, h = d - 2 * border },
                        IconWidget:new{ icon = b.icon, width = S(22), height = S(22), alpha = true },
                    },
                }
                local item = VerticalGroup:new{
                    align = "center",
                    circle,
                    VerticalSpan:new{ width = S(5) },
                    TextWidget:new{ text = b.text, face = face(false, 12), fgcolor = BLACK_C, padding = 0 },
                }
                -- Whole column responds, not just the circle
                table.insert(row, tappable(CenterContainer:new{
                    dimen = Geom:new{ w = cw, h = item:getSize().h },
                    item,
                }, run(b.fn), nil, { h = 0, v = S(6) }))
            end
            table.insert(content, row)
        end

        self:setContent(content)
    end

    local function showPowerDialog()
        local ok, exit = pcall(dofile, "frontend/ui/elements/common_exit_menu_table.lua")
        if not ok or type(exit) ~= "table" then
            logger.warn("Aire: no se pudo leer common_exit_menu_table:", exit)
            return
        end
        local function cb(entry) return entry and entry.callback or nil end
        local entries = {
            sleep = cb(exit.sleep),
            poweroff = cb(exit.poweroff),
            reboot = cb(exit.reboot),
            restart = cb(exit.restart_koreader),
            exit = cb(exit.exit or exit.exit_menu),
        }
        if Device:hasOTAUpdates() then
            entries.update = function()
                NetworkMgr:runWhenOnline(function()
                    require("ui/otamanager"):fetchAndProcessUpdate()
                end)
            end
        end
        local ok_v, rev = pcall(function() return require("version"):getCurrentRevision() end)
        rev = ok_v and type(rev) == "string" and rev:gsub("^v", "") or nil
        -- Aire (views/update_sheet.lua): its line in header and, if a new
        -- version is already known, the card
        local upd = ctx.update
        local aire_version, aire_installed, aire_latest
        if upd then
            aire_installed = upd.installedVersion()
            aire_version = "Aire " .. aire_installed
            entries.update_aire = function() upd.check(true) end
            entries.start_aire_update = upd.start
            entries.choose_update = upd.showChooser
            aire_latest = upd.available()
        end
        local sheet = PowerSheet:new{
            entries = entries,
            version = rev and rev ~= "" and ("KOReader " .. rev) or "KOReader",
            aire_version = aire_version,
            aire_installed = aire_installed,
            aire_latest = aire_latest,
        }
        UIManager:show(sheet, "ui")
    end
    -- For top menu power button (styles/ui/init.lua): in the reader
    -- FileManager is closed and there is no Aire instance to query
    FileManager.aire_showPowerSheet = showPowerDialog

    -- For devtools.lua (sheet gallery)
    function Aire:showPowerSheet() showPowerDialog() end

    -- For other mixins
    ctx.showPowerDialog = showPowerDialog
end
