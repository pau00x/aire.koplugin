--[[
    aire.koplugin/views/stats/parts.lua
    Piezas comunes de las pantallas de Estadísticas: tarjeta, rótulos y comparaciones.
    Lo carga views/stats/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local _ = require("gettext")
local T = require("ffi/util").template
local BLACK = Blitbuffer.COLOR_BLACK
local GRAY_TEXT = Blitbuffer.COLOR_DARK_GRAY

return function(ctx, Data)
    local face = ctx.face
    local fmtDelta = Data.fmtDelta

    -- Tarjeta de Estadísticas: la común (ui/pages.lua) con el borde negro
    local function card(content, w, opts)
        opts.color = BLACK
        return package.loaded.aire_pages.card(content, w, opts)
    end

    local function sectionLabel(text)
        return TextWidget:new{ text = text, face = face(true, 12), fgcolor = GRAY_TEXT, padding = 0 }
    end

    local function sectionRow(w, left_text, right_w)
        local lw = sectionLabel(left_text)
        if not right_w then return lw end
        local h = math.max(lw:getSize().h, right_w:getSize().h)
        return package.loaded.aire_ui.sides(w, h, lw, right_w)
    end

    -- "+39 % que el mes anterior"; nil si no hay con qué comparar
    local function deltaText(pct, period)
        if not pct then return nil end
        if pct == 0 then
            if period == "week" then return _("same as the previous 7 days")
            elseif period == "month" then return _("same as the previous month") end
            return _("same as the previous year")
        end
        local d = fmtDelta(pct)
        if period == "week" then return T(_("%1 vs. the previous 7 days"), d)
        elseif period == "month" then return T(_("%1 vs. the previous month"), d) end
        return T(_("%1 vs. the previous year"), d)
    end

    -- Subtítulo con la comparación detrás o, si no cabe, en una segunda línea
    local function subtitleWithDelta(w, text, delta)
        local subtitle = package.loaded.aire_screen.subtitle
        if not delta then return (subtitle(w, text)) end
        local one = text .. " · " .. delta
        local probe = TextWidget:new{ text = one, face = face(false, 13), padding = 0 }
        local fits = probe:getSize().w <= w
        probe:free()
        if fits then return (subtitle(w, one)) end
        return VerticalGroup:new{ align = "left", (subtitle(w, text)), (subtitle(w, delta)) }
    end

    local function freeStatsCovers(self)
        if self._stats_cover then
            pcall(self._stats_cover.free, self._stats_cover)
            self._stats_cover = nil
        end
        if self._stats_covers then
            for _i, bb in ipairs(self._stats_covers) do pcall(bb.free, bb) end
            self._stats_covers = nil
        end
    end

    return { card = card, sectionLabel = sectionLabel, sectionRow = sectionRow, deltaText = deltaText, subtitleWithDelta = subtitleWithDelta, freeStatsCovers = freeStatsCovers }
end
