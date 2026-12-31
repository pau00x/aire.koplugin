--[[
    aire.koplugin/styles/plugins/devicestats.lua
    Battery stats (batterystat.koplugin) and system stats
    (systemstat.koplugin) using shared data cards (ui/pages.lua:
    dataCard). Same data and actions as KOReader; loaded from main.lua.

      Battery: four cards, two per row, and "Tap to reset" below.
      System: one card per section, stacked vertically.

    KOReader builds its list as usual and, when creating the window (KeyValuePage),
    gets Aire's: its plugin stores and closes it the same way. If anything fails,
    KOReader's is shown.
--]]

local KeyValuePage = require("ui/widget/keyvaluepage")
local logger = require("logger")
local userpatch = require("userpatch")
local _ = require("gettext")
local C_ = _.pgettext
local AireUI = package.loaded.aire_ui
local TAG = "Aire/DeviceStats"

-- KOReader list -> sections: { title, rows = { { key, value } } }, and
-- separately rows that do something on tap
local function sections(kv_pairs)
    local out, actions = {}, {}
    -- In Spanish and Catalan KOReader translates "Up time" and "Time spent awake" identically
    local awake, own_awake = _("Time spent awake"), AireUI.orKOReader(C_("aire", "Time spent awake"), "Time spent awake")
    for _i, e in ipairs(kv_pairs or {}) do
        if type(e) == "table" and e[1] then
            if e.callback then
                table.insert(actions, e)
            elseif e[2] == "" or e[2] == nil then
                table.insert(out, { title = (AireUI.prettyPair(e[1], "")), rows = {} })
            else
                -- (the first system section has no title in KOReader; in
                -- languages without a translation, it stays untitled)
                if #out == 0 then
                    local title = C_("aire", "Time")
                    if title == "Time" and _("Counters") ~= "Counters" then title = nil end
                    table.insert(out, { title = title, rows = {} })
                end
                local key, value = AireUI.prettyPair(e[1], tostring(e[2]))
                if key == awake and #out[#out].rows > 1 then key = own_awake end
                table.insert(out[#out].rows, { key, value })
            end
        end
    end
    return out, actions
end

-- "Tiempo restante estimado" does not fit in half a screen with its value. In
-- languages without the short text, KOReader's is kept.
local function shortKeys()
    local function short(long, own, id)
        local key = _(long)
        if own ~= id or key == long then return (AireUI.prettyPair(key, "")), own end
    end
    local keys = {}
    local function add(key, own) if key then keys[key] = own end end
    add(short("Estimated remaining time:", C_("aire", "Remaining"), "Remaining"))
    add(short("Estimated time for charging:", C_("aire", "Charging"), "Charging"))
    return keys
end

local function buildPage(o, per_row)
    local P = package.loaded.aire_pages
    local groups, actions = sections(o.kv_pairs)
    if per_row > 1 then
        local keys = shortKeys()
        for _i, g in ipairs(groups) do
            for _j, r in ipairs(g.rows) do r[1] = keys[r[1]] or r[1] end
        end
    end
    return P.Page:new{
        title = AireUI.prettyPercent(o.title),
        build = function(_pg, w, h)
            local widgets = {}
            for i = 1, #groups, per_row do
                local row = {}
                for j = i, math.min(i + per_row - 1, #groups) do table.insert(row, groups[j]) end
                table.insert(widgets, P.dataCards(row, w, per_row))
            end
            for _i, e in ipairs(actions) do
                table.insert(widgets, P.tappable(package.loaded.aire_list.card({
                    title = e[1], bold = true, right = { chevron = true }, fit = true,
                }, w), e.callback))
            end
            return P.packPages(widgets, h)
        end,
    }
end

local function patch(plugin_name, singleton, per_row)
    userpatch.registerPatchPluginFunc(plugin_name, function(plugin)
        -- (on… methods do not work: KOReader wraps them when loading the plugin)
        local stat = AireUI.getUpValue(plugin.addToMainMenu, singleton)
        if type(stat) ~= "table" or not stat.showStatistics then
            logger.warn(TAG .. ": no se encuentra", singleton)
            return
        end
        if stat._aire_styled then return end
        stat._aire_styled = true
        AireUI.safeWrap(stat, "showStatistics", function(orig, self, ...)
            return AireUI.withTemporaryNew(KeyValuePage, function(base_new, cls, o)
                local ok, page = pcall(buildPage, o, per_row)
                if ok then return page end
                logger.warn(TAG .. ":", plugin_name, page)
                return base_new(cls, o)
            end, orig, self, ...)
        end, TAG)
    end)
end

patch("batterystat", "BatteryStat", 2)
patch("systemstat", "SystemStat", 1)
