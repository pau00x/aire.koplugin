--[[--
    Shared UI helpers and color palette for aire.koplugin.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")

local Screen = Device.screen

local M = {}

M.BLACK       = Blitbuffer.COLOR_BLACK
M.WHITE       = Blitbuffer.COLOR_WHITE
M.GRAY_DARK   = Blitbuffer.COLOR_DARK_GRAY
M.GRAY_TEXT   = Blitbuffer.COLOR_DARK_GRAY
M.GRAY        = Blitbuffer.COLOR_GRAY
M.GRAY_LIGHT  = Blitbuffer.COLOR_LIGHT_GRAY
M.GRAY_CARD   = Blitbuffer.COLOR_GRAY_E
M.GRAY_BORDER = Blitbuffer.COLOR_GRAY_B
M.GRAY_LINE   = Blitbuffer.COLOR_GRAY_D

function M.S(n)
    return Screen:scaleBySize(n)
end

function M.face(bold, size)
    return Font:getFace(bold and "tfont" or "cfont", size)
end

local function emptyGeom()
    return Geom:new{ x = 0, y = 0, w = 0, h = 0 }
end

--- Wrap a widget so it responds to tap (and optionally hold).
-- @param widget Widget to wrap
-- @param on_tap Callback on tap
-- @param on_hold Optional callback on hold
-- @param expand Extra touch padding in px: number or { h = ..., v = ... }
function M.tappable(widget, on_tap, on_hold, expand)
    local ic = InputContainer:new{ widget }
    local eh, ev = 0, 0
    if type(expand) == "number" then
        eh, ev = expand, expand
    elseif type(expand) == "table" then
        eh, ev = expand.h or 0, expand.v or 0
    end
    local range = function()
        local d = ic.dimen
        if not d then return emptyGeom() end
        if eh == 0 and ev == 0 then return d end
        return Geom:new{ x = d.x - eh, y = d.y - ev, w = d.w + 2 * eh, h = d.h + 2 * ev }
    end
    ic.ges_events = {
        AireTap = { GestureRange:new{ ges = "tap", range = range } },
    }
    ic.onAireTap = function()
        if on_tap then on_tap() end
        return true
    end
    if on_hold then
        ic.ges_events.AireHold = { GestureRange:new{ ges = "hold", range = range } }
        ic.onAireHold = function()
            on_hold()
            return true
        end
    end
    return ic
end

--- Multi-line text: at most opts.lines, with … if it does not fit.
-- opts: face, color, bgcolor, bold, lines
function M.textBox(text, w, opts)
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local function build(height)
        return TextBoxWidget:new{ text = tostring(text or ""), face = opts.face, bold = opts.bold,
            fgcolor = opts.color or M.BLACK, bgcolor = opts.bgcolor, width = w,
            height = height, height_overflow_show_ellipsis = height and true or nil }
    end
    local tb = build()
    local max_h = opts.lines and opts.lines * tb:getLineHeight()
    if max_h and tb:getSize().h > max_h then
        tb:free()
        tb = build(max_h)
    end
    return tb
end

--- HTML synopsis -> plain text without tags, entities, or odd spaces.
-- paragraphs: keeps paragraphs; otherwise all on one line.
function M.plainHtml(text, paragraphs)
    text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
        :gsub("<[Bb][Rr]%s*/?>", paragraphs and "\n" or " ")
        :gsub("</[PpDd][^>]*>", paragraphs and "\n\n" or " ")
        :gsub("<[^>]+>", paragraphs and "" or " ")
        :gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&#39;", "'")
        :gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&mdash;", "—"):gsub("&ndash;", "–"):gsub("&hellip;", "…")
        :gsub("\194\160", " "):gsub("\226\128\139", "")
    if paragraphs then
        text = text:gsub("\t", " "):gsub(" +\n", "\n"):gsub("\n +", "\n"):gsub(" +", " "):gsub("\n\n\n+", "\n\n")
    else
        text = text:gsub("%s+", " ")
    end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- "Title · author" of the open book (subtitle of TOC, Bookmarks,
-- Search results…); "" if no data.
function M.bookSubtitle(ui)
    local props = ui and ui.doc_props
    local t = props and (props.display_title or props.title) or ""
    local a = props and props.authors or ""
    if t ~= "" and a ~= "" then return t .. " · " .. a end
    return t ~= "" and t or a
end

--- Weekday initial (os.date wday: 1 = Sunday) in KOReader's
-- language. In Spanish, by convention: L M X J V S D ("miércoles" = X).
local DAY_ES = { "D", "L", "M", "X", "J", "V", "S" }
local DT, U8
--- Row of width w and height h with one widget on each side, vertically centered.
function M.sides(w, h, left, right)
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local OverlapGroup = require("ui/widget/overlapgroup")
    local RightContainer = require("ui/widget/container/rightcontainer")
    return OverlapGroup:new{
        dimen = Geom:new{ w = w, h = h },
        LeftContainer:new{ dimen = Geom:new{ w = w, h = h }, left },
        RightContainer:new{ dimen = Geom:new{ w = w, h = h }, right },
    }
end

--- Time formatted across Aire: "1 h 06 min", "46 min"; with
-- precise = true, also seconds under one hour ("1 min 05 s").
function M.duration(secs, precise)
    secs = math.floor(tonumber(secs) or 0)
    local h, m, s = math.floor(secs / 3600), math.floor((secs % 3600) / 60), secs % 60
    local text
    if h > 0 then text = ("%d h %02d min"):format(h, m)
    elseif precise and m > 0 and s > 0 then text = ("%d min %02d s"):format(m, s)
    elseif precise and m == 0 then text = ("%d s"):format(s)
    else text = ("%d min"):format(m) end
    -- (in Arabic, Hebrew, or Persian, unmarked it would read "h 06 min 1")
    local BD = require("ui/bidi")
    return BD.rtlUIText() and BD.ltr(text) or text
end

--- Aire custom text only in languages that translate it; in others, KOReader's.
-- (in right-to-left UI, untranslated strings arrive with direction marks)
function M.orKOReader(own, english)
    local _ = require("gettext")
    if own == english or own == _.wrapUntranslated(english) then return _(english) end
    return own
end

--- First letter capitalized ("idle" -> "Idle"), including accented letters.
function M.capitalize(text)
    if type(text) ~= "string" then return text end
    local first, rest = text:match("^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
    if not first then return text end
    local ok, utf8proc = pcall(require, "ffi/utf8proc")
    if ok and utf8proc and utf8proc.uppercase_dumb then
        local ok_u, up = pcall(utf8proc.uppercase_dumb, first)
        if ok_u and type(up) == "string" then return up .. rest end
    end
    return first:upper() .. rest
end

--- Replaces "01:06:26" times in a KOReader string with Aire's format.
function M.prettyDurations(text)
    return (tostring(text or ""):gsub("(%d+):(%d%d):(%d%d)", function(h, m, s)
        return M.duration(tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s), true)
    end))
end

-- Languages that use a comma for decimals
local COMMA = {}
for lang in ("be bg ca cs da de el eo es et eu fi fr gl hr hu id it lt lv nb nl pl pt ro ru sk sl sr sv tr uk vi"):gmatch("%a+") do
    COMMA[lang] = true
end

--- Decimal number formatted for the locale: "33.3 kB" -> "33,3 kB".
-- Only if text is a number (with its unit after): not dates or versions.
function M.decimal(text)
    if type(text) ~= "string" then return text end
    local lang = tostring(require("gettext").current_lang or ""):match("^%a+")
    if not COMMA[lang] then return text end
    return (text:gsub("^(%s*%-?%d+)%.(%d+[^%d%.]*)$", "%1,%2"))
end

--- "62%" -> "62 %"
function M.prettyPercent(text)
    return (tostring(text or ""):gsub("(%d)%%", "%1 %%"))
end

-- Battery stats rows: their times are "hours:minutes"
local HOUR_ROWS

--- KOReader key / value row in Aire's format: key without indent or
-- colon, and value with Aire's times, dates, decimals, and "%".
function M.prettyPair(key, value)
    local _ = require("gettext")
    local function clean(k) return (k:gsub("^%s+", ""):gsub("%s*:%s*$", "")) end
    if not HOUR_ROWS then
        HOUR_ROWS = {}
        for _i, k in ipairs({ "Total time:", "Estimated remaining time:", "Estimated charging time:", "Estimated time for charging:" }) do
            HOUR_ROWS[clean(_(k))] = true
        end
    end
    if type(key) == "string" then key = clean(key) end
    if type(value) ~= "string" then return key, value end
    -- With days ("1d06:12"): all in hours, like other Aire times
    local day = _.pgettext("Time", "d"):gsub("%p", "%%%0")
    value = value:gsub("^(%d+)" .. day .. "(%d%d):(%d%d)", function(d, h, m)
        return ("%d:%s"):format(d * 24 + h, m)
    end)
    if value:match("^%d+:%d%d:%d%d") then
        value = M.prettyDurations(value)
    elseif #value < 40 and value:match("%d%d%d%d") then
        value = M.prettyDate(value)
    end
    local h, m = value:match("^(%d+):(%d%d)$")
    if h and HOUR_ROWS[key] then value = M.duration(h * 3600 + m * 60) end
    if value == "N/A" or value == _("N/A") then value = "—" end
    return key, M.prettyPercent(M.decimal(value))
end

--- Short date across Aire: "4 Dec 2026" (KOReader's months, lowercase
-- in languages that write them that way).
local LOWER_MONTHS = { es = true, ca = true, gl = true, eu = true, fr = true, it = true, pt = true }
local SHORT_MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function M.shortDate(ts, no_year)
    local d = os.date("*t", ts)
    local en = SHORT_MONTHS[d.month]
    local month = require("datetime").shortMonthTranslation[en] or en
    local lang = G_reader_settings and G_reader_settings:readSetting("language") or ""
    if LOWER_MONTHS[lang:match("^%a%a") or ""] then month = month:lower() end
    if no_year then return ("%d %s"):format(d.day, month) end
    return ("%d %s %d"):format(d.day, month, d.year)
end

--- KOReader's "Thu. 31 Dec 2026 5:46" (secondsToDate) -> "31 Dec 2026 · 5:46";
-- "(9 days ago) Mon. 21 Dec 2026" -> "21 Dec 2026 (9 days ago)"
function M.prettyDate(text)
    if type(text) ~= "string" then return text end
    local y = tonumber(text:match("%d%d%d%d"))
    if not y then return text end
    local datetime = require("datetime")
    -- (only KOReader dates, which include the weekday: a title like
    -- "Journal 3 Mar 2026" stays as is)
    -- (in Arabic, names carry direction marks)
    local function bare(s) return (s:gsub("\226\129[\166-\169]", "")) end
    local plain = bare(text)
    -- First matching weekday, then strip it: in Galician, "Mar" is both Tuesday and March
    local wd_s, wd_e
    for _en, name in pairs(datetime.shortDayOfWeekTranslation) do
        local from, to = (" " .. plain .. " "):find("[%s\194\171(]" .. bare(name):gsub("%p", "%%%0") .. "[%s%p]")
        if from and (not wd_s or from < wd_s) then wd_s, wd_e = from, to end
    end
    if not wd_s then return text end
    plain = plain:sub(1, wd_s - 1) .. " " .. plain:sub(wd_e)
    -- Longest matching month name: in Chinese, 十一月 contains 一月
    local month, s, e
    for i, en in ipairs(SHORT_MONTHS) do
        local from, to = plain:find(bare(datetime.shortMonthTranslation[en] or en), 1, true)
        if from and (not s or to - from > e - s) then month, s, e = i, from, to end
    end
    if not month then return text end
    -- Day is the number left after removing notes, month, year, and time (each language orders them differently)
    local rest = (plain:sub(1, s - 1) .. " " .. plain:sub(e + 1)):gsub("%b()", " "):gsub("%d%d%d%d", " ", 1):gsub("%d%d?:%d%d.*$", "")
    local day = tonumber(rest:match("%f[%w](%d%d?)%f[%D]"))
    if not day then return text end
    local out = M.shortDate(os.time{ year = y, month = month, day = day, hour = 12 })
    local hour, note = plain:match("%d%d?:%d%d.*$"), plain:match("^%((.-)%)")
    return out .. (hour and " · " .. hour or "") .. (note and " (" .. note .. ")" or "")
end

-- First letter capitalized, including non-ASCII (Russian, Greek…)
local function firstLetter(text)
    local first = tostring(text):match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
    if U8 == nil then
        local ok_u, mod = pcall(require, "ffi/utf8proc")
        U8 = (ok_u and mod and mod.uppercase_dumb) and mod or false
    end
    if U8 then
        local ok, up = pcall(U8.uppercase_dumb, first)
        if ok and type(up) == "string" then return up end
    end
    return first:upper()
end

local function uiLanguage()
    return G_reader_settings and G_reader_settings:readSetting("language") or ""
end

--- Single letter for a weekday (1 = Sunday) for charts and calendars
function M.dayLetter(wday)
    local lang = uiLanguage()
    if lang:match("^es") then return DAY_ES[wday] or "?" end
    if not DT then DT = require("datetime") end
    local short = DT.weekDays and DT.weekDays[wday]
    local tr = tostring(short and DT.shortDayOfWeekTranslation and DT.shortDayOfWeekTranslation[short] or short or "?")
    -- Where all days start the same, use the distinguishing part
    if lang:match("^zh") then return tr:match("[\194-\244][\128-\191]*$") or tr end -- 周一 -> 一
    if lang:match("^vi") then return tr end                                          -- T2
    if lang:match("^ca") then return M.capitalize((tr:gsub("%p", ""))) end           -- dl. -> Dl
    if lang:match("^he") then tr = tr:match("%s(.+)$") or tr end                     -- "day b" -> b
    return firstLetter(tr)
end

--- Single letter for a month (1-12, with its name) for charts; number where months are numbered
function M.monthLetter(month, name)
    if not name or name == "" or name:find("%d") or uiLanguage():match("^zh") then return tostring(month) end
    return firstLetter(name)
end

--===========================================================================
-- Robustness: shared pieces to hook KOReader without breaking it
--===========================================================================
local logger = require("logger")

--- Safe getUpValue: userpatch.getUpValue crashes if not given a function
-- (happened with vocabulary on 17 Nov 2026: KOReader failed to start).
-- Returns the same as userpatch.getUpValue: value AND index (the
-- index is needed for setUpValue; losing it broke the top menu).
function M.getUpValue(fn, name)
    if type(fn) ~= "function" then return nil end
    local ok, v, idx = pcall(require("userpatch").getUpValue, fn, name)
    if ok then return v, idx end
end

-- (pack/unpack with exact count of values: a nil in the middle does not truncate)
local function pack(...) return { n = select("#", ...), ... } end

--- Wraps cls[method] with fn(orig, self, ...). If Aire's part fails:
--   · before calling orig -> run original (as if Aire were not there)
--   · after -> return what original returned
-- and log a WARN with the name. Original is never run twice, and if
-- KOReader's original fails, its error propagates normally.
-- Returns original (or nil if nothing to wrap).
local function callable(f)
    if type(f) == "function" then return true end
    local mt = type(f) == "table" and getmetatable(f)
    return mt and type(mt.__call) == "function" or false
end

function M.safeWrap(cls, method, fn, tag)
    local orig = type(cls) == "table" and cls[method]
    -- (function or callable table: onShowVocabBuilder can be a table)
    if not callable(orig) then return nil end
    local label = (tag or "Aire") .. ": " .. tostring(method)
    cls[method] = function(self, ...)
        local called, res, orig_err = false, nil, nil
        local function guarded(...)
            called = true
            local r = pack(pcall(orig, ...))
            if not r[1] then
                orig_err = r[2]
                error(r[2], 0)
            end
            res = r
            return unpack(r, 2, r.n)
        end
        local out = pack(pcall(fn, guarded, self, ...))
        if out[1] then return unpack(out, 2, out.n) end
        -- Error is KOReader's (not Aire's): let it proceed as without Aire
        if orig_err ~= nil then error(orig_err, 0) end
        logger.warn(label, out[2])
        if called then return unpack(res, 2, res.n) end
        return orig(self, ...)
    end
    return orig
end

--- Runs fn(...) with cls.new replaced by hook(base_new, cls, o) and restores
-- it no matter what (rawget/rawset: does not leave an own field on the
-- class if "new" was inherited). Returns what fn returns; errors from fn
-- propagate after restoring.
function M.withTemporaryNew(cls, hook, fn, ...)
    local own = rawget(cls, "new")
    local base = cls.new
    rawset(cls, "new", function(c, o) return hook(base, c, o) end)
    local out = pack(pcall(fn, ...))
    rawset(cls, "new", own)
    if not out[1] then error(out[2], 0) end
    return unpack(out, 2, out.n)
end

return M
