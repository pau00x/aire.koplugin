--[[
    aire.koplugin/styles/filemanager/bookinfo/rows.lua
    Rows of all KeyValuePage: name in gray, value in black, thin lines.
    Loaded by styles/filemanager/bookinfo/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- shared side margin (ui/screen.lua)
local AireUI = package.loaded.aire_ui
local P = package.loaded.aire_pages
local safeWrap = AireUI.safeWrap
local TAG = "Aire/BookInfo"

--===========================================================================
-- A) VISUAL HIERARCHY IN ALL KEYVALUEPAGE
--===========================================================================
local KeyValueItem
if type(KeyValuePage._populateItems) == "function" then
    KeyValueItem = package.loaded.aire_ui.getUpValue(KeyValuePage._populateItems, "KeyValueItem")
end

do
    local function isBlank(v) return v == nil or v == "" or v == " " end

    if KeyValueItem and not KeyValueItem._clean_hierarchy_patched then
        KeyValueItem._clean_hierarchy_patched = true
        -- Rows without value: with an action they are "opens another page" (Stats →
        -- Time range…); without an action, section headers (Gestures overview…)
        -- Font for key / value list rows (ui/screen.lua, LIST)
        local LIST = package.loaded.aire_screen.LIST
        safeWrap(KeyValueItem, "init", function(orig, self)
            local blank = isBlank(self.value)
            local is_header = blank and not self.callback
            local is_nav = blank and self.callback ~= nil
            local explicit_bold = rawget(self, "key_bold")
            if not blank and explicit_bold == nil then
                self.key_bold = false
            end
            -- Key and value at LIST.VALUE (KOReader went up to 22 depending on height)
            self.font_size = LIST.VALUE
            self.value_font_name = "cfont"
            if self.key_bold ~= false then self.key_font_name = "tfont" end
            -- At METRICS.SIDE from edges (the page already adds Size.padding.large)
            -- and value always on the right
            self.frame_padding = math.max(0, Screen:scaleBySize(SIDE) - Size.padding.large)
            if rawget(self, "value_align") == nil then self.value_align = "right" end
            -- Without the indents or colons KOReader uses to mimic a table,
            -- and times, dates, and numbers as in the rest of Aire
            local key, value = self.key, self.value
            self.key, self.value = package.loaded.aire_ui.prettyPair(key, value)
            orig(self)
            self.key, self.value = key, value
            -- Estructura: FrameContainer > HorizontalGroup > LeftContainer > TextWidget
            local hg = self[1] and self[1][1]
            local left_c = hg and hg[1]
            local key_w = left_c and left_c[1]
            if type(key_w) ~= "table" or getmetatable(key_w) ~= TextWidget then return end
            if is_header then
                -- Header: small uppercase in gray (like READING / FILE)
                key_w.face = Font:getFace("cfont", LIST.META)
                key_w.bold = true
                key_w.fgcolor = Blitbuffer.COLOR_DARK_GRAY
                key_w.text = P.upper(key_w.text)
                key_w:free() -- re-measure with the new font
            elseif is_nav then
                -- Opens another page: title in black and › on the right
                local d = Geom:new{ w = self.width - 2 * self.frame_padding, h = hg.dimen.h }
                if d and d.w and d.h then
                    local chevron = TextWidget:new{ text = "›", face = Font:getFace("cfont", LIST.TITLE),
                        fgcolor = Blitbuffer.COLOR_DARK_GRAY }
                    -- (opens another page: bold, as in other lists)
                    key_w.fgcolor = Blitbuffer.COLOR_BLACK
                    key_w.bold = true
                    key_w:free()
                    key_w:setMaxWidth(math.max(10, d.w - chevron:getWidth() - Size.padding.default))
                    self[1][1] = package.loaded.aire_ui.sides(d.w, d.h, key_w, chevron)
                end
            elseif explicit_bold ~= true then
                -- Data: label in dark gray; value stays in black
                key_w.fgcolor = Blitbuffer.COLOR_DARK_GRAY
            end
        end, TAG)
    else
        logger.warn("Aire/BookInfo: no se encontró KeyValueItem, solo se aplican las líneas finas")
    end

    -- Default rows per page: as many as fit with the common height (LIST.ROW_H);
    -- if the user picked another number in KOReader, use theirs
    KeyValuePage.getDefaultItemsPerPage = function()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        if sw > sh then sw, sh = sh, sw end
        local row_h = Screen:scaleBySize(package.loaded.aire_screen.LIST.ROW_H)
        return math.floor(sw / row_h) - 3, math.floor(sh / row_h) - 3
    end

    safeWrap(KeyValuePage, "_populateItems", function(orig_KeyValuePage_populateItems, self, ...)
        -- A section title does not stay alone at the bottom of a page: an empty
        -- row is placed before it and it moves to the next (only while painting)
        local kv, per = self.kv_pairs, self.items_per_page or 0
        local padded, source = {}, {}
        if per > 2 and not self.single_page then
            local function isHeader(entry)
                return type(entry) == "table" and isBlank(entry[2]) and not entry.callback and not isBlank(entry[1])
            end
            for i, entry in ipairs(kv) do
                -- Consecutive titles (Storage information and the drive) stay together
                local run = 0
                if isHeader(entry) and not isHeader(kv[i - 1]) then
                    while isHeader(kv[i + run]) do run = run + 1 end
                end
                local free = per - #padded % per
                if run > 0 and kv[i + run] and free < per and free <= run then
                    for _k = 1, free do table.insert(padded, { "", "" }) end
                end
                table.insert(padded, entry)
                source[#padded] = i
            end
        end
        local moved = #padded > #kv
        if moved then
            self.kv_pairs = padded
            self.pages = math.ceil(#padded / per)
        end
        -- (sheets and narrow windows split the value like KOReader)
        local ok, err = pcall(orig_KeyValuePage_populateItems, self, ...)
        self.kv_pairs = kv
        if not ok then error(err, 0) end
        if moved then
            for _i, w in ipairs(self.main_content or {}) do
                if type(w) == "table" and w.kv_pairs_idx then w.kv_pairs_idx = source[w.kv_pairs_idx] or w.kv_pairs_idx end
            end
        end
        if self.main_content then
            for _, w in ipairs(self.main_content) do
                if type(w) == "table" and getmetatable(w) == LineWidget and w.dimen then
                    w.dimen.h = Size.line.thin
                    w.dimen.w = Screen:getWidth() - 2 * Screen:scaleBySize(SIDE) -- (centrada)
                    w.background = Blitbuffer.COLOR_LIGHT_GRAY
                end
            end
        end
    end, TAG)
end
