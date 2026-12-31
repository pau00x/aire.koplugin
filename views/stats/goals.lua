--[[
    aire.koplugin/views/stats/goals.lua
    Objetivos de lectura, diario y anual (hoja que se abre desde Estadísticas y Ajustes).
    Lo carga views/stats/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local FrameContainer = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local BLACK = Blitbuffer.COLOR_BLACK
local GRAY_TEXT = Blitbuffer.COLOR_DARK_GRAY

return function(Aire, ctx, Data, Charts, Parts)
    local S, face, tappable, config, saveConfig = ctx.S, ctx.face, ctx.tappable, ctx.config, ctx.saveConfig

    function Aire:editDailyGoal()
        local SpinWidget = require("ui/widget/spinwidget")
        local cur = tonumber(config.stats_goal_daily_min) or 0
        UIManager:show(SpinWidget:new{
            title_text = _("Daily reading goal"),
            info_text = _("Minutes of reading per day."),
            value = cur > 0 and cur or 30,
            value_min = 5,
            value_max = 240,
            value_step = 5,
            value_hold_step = 15,
            unit = _("min"),
            ok_text = _("Save"),
            ok_always_enabled = true,
            option_text = cur > 0 and _("Disable") or nil,
            option_callback = cur > 0 and function()
                config.stats_goal_daily_min = 0
                saveConfig()
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end or nil,
            callback = function(spin)
                config.stats_goal_daily_min = math.max(5, math.floor(spin.value or 30))
                saveConfig()
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end,
        })
    end

    function Aire:editYearlyGoal()
        local SpinWidget = require("ui/widget/spinwidget")
        local cur = tonumber(config.stats_goal_yearly_books) or 0
        UIManager:show(SpinWidget:new{
            title_text = _("Annual reading goal"),
            info_text = _("Finished books per year."),
            value = cur > 0 and cur or 12,
            value_min = 1,
            value_max = 200,
            value_step = 1,
            value_hold_step = 5,
            unit = _("books"),
            ok_text = _("Save"),
            ok_always_enabled = true,
            option_text = cur > 0 and _("Disable") or nil,
            option_callback = cur > 0 and function()
                config.stats_goal_yearly_books = 0
                saveConfig()
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end or nil,
            callback = function(spin)
                config.stats_goal_yearly_books = math.max(1, math.floor(spin.value or 12))
                saveConfig()
                self:apply()
                UIManager:setDirty(self.ui, "ui")
            end,
        })
    end

    function Aire:openGoalsMenu()
        local Sh = package.loaded.aire_sheet
        local SH = package.loaded.aire_screen.SHEET
        local LS = package.loaded.aire_screen.LIST
        local daily = tonumber(config.stats_goal_daily_min) or 0
        local yearly = tonumber(config.stats_goal_yearly_books) or 0
        local daily_val = daily > 0 and T(_("%1 min/day"), daily) or _("Disabled")
        local yearly_val = yearly > 0 and T(N_("%1 book/year", "%1 books/year", yearly), yearly) or _("Disabled")
        local sheet = Sh.Sheet:new{ full_refresh = false }
        local function goalCard(inner_w, label, val_txt, on_tap, on_hold)
            local pad_h = S(LS.CARD_PAD)
            local content_w = inner_w - 2 * (pad_h + Size.border.thin)
            local chev = IconWidget:new{ icon = "chevron.right", width = S(16), height = S(16), alpha = true }
            local val_w = TextWidget:new{ text = val_txt, face = face(false, LS.VALUE), fgcolor = GRAY_TEXT, padding = 0 }
            local right_grp = HorizontalGroup:new{
                align = "center",
                val_w,
                HorizontalSpan:new{ width = S(6) },
                chev,
            }
            local lbl_max = math.max(S(60), content_w - right_grp:getSize().w - S(10))
            local lbl_w = TextWidget:new{ text = label, face = face(false, SH.BTN_FONT), fgcolor = BLACK, max_width = lbl_max, padding = 0 }
            local inner_h = math.max(S(SH.BTN_H) - 2 * Size.border.thin, math.max(lbl_w:getSize().h, right_grp:getSize().h) + S(16))
            return tappable(FrameContainer:new{
                bordersize = Size.border.thin,
                color = BLACK,
                radius = S(SH.BTN_RADIUS),
                padding_left = pad_h,
                padding_right = pad_h,
                padding_top = 0,
                padding_bottom = 0,
                width = inner_w,
                package.loaded.aire_ui.sides(content_w, inner_h, lbl_w, right_grp),
            }, on_tap, on_hold)
        end
        sheet:setContent(function(inner_w)
            local vg = VerticalGroup:new{ align = "left" }
            table.insert(vg, Sh.title(_("Reading goals"), inner_w))
            table.insert(vg, goalCard(inner_w, _("Daily goal"), daily_val,
                function()
                    UIManager:close(sheet)
                    self:editDailyGoal()
                end,
                daily > 0 and function()
                    UIManager:close(sheet)
                    config.stats_goal_daily_min = 0
                    saveConfig()
                    self:apply()
                    UIManager:setDirty(self.ui, "ui")
                end or nil))
            table.insert(vg, VerticalSpan:new{ width = S(SH.BTN_GAP) })
            table.insert(vg, goalCard(inner_w, _("Annual goal"), yearly_val,
                function()
                    UIManager:close(sheet)
                    self:editYearlyGoal()
                end,
                yearly > 0 and function()
                    UIManager:close(sheet)
                    config.stats_goal_yearly_books = 0
                    saveConfig()
                    self:apply()
                    UIManager:setDirty(self.ui, "ui")
                end or nil))
            return vg
        end)
        UIManager:show(sheet)
    end
end
