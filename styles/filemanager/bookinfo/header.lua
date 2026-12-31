--[[
    aire.koplugin/styles/filemanager/bookinfo/header.lua
    Book information: header with cover, cards, and synopsis.
    Loaded by styles/filemanager/bookinfo/init.lua.
--]]

-- stylua: ignore start
local DESCRIPTION_LINES   = 3      -- synopsis lines in the header
local COVER_MAX_HEIGHT    = 160    -- max cover height (scaled)
-- stylua: ignore end

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- shared side margin (ui/screen.lua)
local AireUI = package.loaded.aire_ui
local P = package.loaded.aire_pages
local safeWrap = AireUI.safeWrap
local TAG = "Aire/BookInfo"

--===========================================================================
-- HEADER WITH COVER (inside KeyValuePage)
-- Not to break pagination, the header takes the place of k empty rows
-- prepended to the list; on page 1 they are replaced by it.
--===========================================================================
-- The cover is read once from CoverBrowser's cache and kept until
-- the page closes (false = already looked up and none).
local function getCoverBB(kvp, file)
    if kvp._bi_cover_bb ~= nil then return kvp._bi_cover_bb or nil end
    kvp._bi_cover_bb = false
    if not file then return nil end
    local ok, BookInfoManager = pcall(require, "bookinfomanager")
    if not ok or type(BookInfoManager) ~= "table" then return nil end
    local ok2, bi = pcall(BookInfoManager.getBookInfo, BookInfoManager, file, true)
    if ok2 and bi and bi.has_cover and bi.cover_bb then
        kvp._bi_cover_bb = bi.cover_bb
    end
    return kvp._bi_cover_bb or nil
end

local function buildHeaderWidget(kvp, h)
    local dock_w = Screen:getWidth() - 2 * Screen:scaleBySize(SIDE)
    local width = math.min(kvp.item_width, dock_w)
    local gap = Size.padding.large
    local small_gap = Size.span.vertical_default
    local TextWidget = require("ui/widget/textwidget")

    -- Right column: title, author, series, language, genres, and
    -- DESCRIPTION_LINES lines of synopsis. The cover scales to its height.
    local function buildCol(text_w)
        local col = VerticalGroup:new{ align = "left" }
        table.insert(col, P.tappable(TextBoxWidget:new{
            text = h.title,
            face = Font:getFace("cfont", 19),
            bold = true,
            width = text_w,
        }, nil, h.title_hold))
        if h.authors then
            table.insert(col, VerticalSpan:new{ width = small_gap })
            table.insert(col, P.tappable(TextBoxWidget:new{
                text = h.authors,
                face = Font:getFace("cfont", 15),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                width = text_w,
            }, nil, h.authors_hold))
        end
        -- Series and language: gray text (hold: edit, as before)
        for _i, it in ipairs({ { h.series, h.series_hold }, { h.language, h.language_hold } }) do
            if it[1] then
                table.insert(col, VerticalSpan:new{ width = small_gap })
                table.insert(col, P.tappable(TextBoxWidget:new{
                    text = tostring(it[1]),
                    face = Font:getFace("cfont", 14),
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                    width = text_w,
                }, nil, it[2]))
            end
        end
        local function clipped(text, face, lines, color, tap, hold, gap_before)
            table.insert(col, VerticalSpan:new{ width = gap_before })
            table.insert(col, P.tappable(AireUI.textBox(text, text_w, { face = face, color = color, lines = lines }), tap, hold))
        end
        if h.keywords then
            clipped(h.keywords, Font:getFace("cfont", 13), 2, Blitbuffer.COLOR_DARK_GRAY, nil, h.keywords_hold, small_gap)
        end
        if h.description then
            clipped(h.description, Font:getFace("cfont", 14), DESCRIPTION_LINES, Blitbuffer.COLOR_DARK_GRAY,
                h.desc_tap, h.desc_hold, Screen:scaleBySize(8))
        end
        return col
    end

    -- Cover: as tall as the column (with a minimum and at most 40 % of width)
    local cover, col
    local bb = getCoverBB(kvp, h.file)
    if bb then
        local bw, bh = bb:getWidth(), bb:getHeight()
        local min_h = Screen:scaleBySize(110)
        local max_w = width * 0.4
        local function coverWidthFor(target_h)
            local sc = math.min(math.max(target_h, min_h) / bh, max_w / bw)
            return math.floor(bw * sc), sc
        end
        -- 1st pass with usual height; 2nd with actual column height
        local cw = coverWidthFor(Screen:scaleBySize(COVER_MAX_HEIGHT))
        col = buildCol(width - cw - gap)
        local cw2 = coverWidthFor(col:getSize().h)
        if math.abs(cw2 - cw) > Screen:scaleBySize(4) then
            col:free()
            col = buildCol(width - cw2 - gap)
            cw = cw2
        end
        local _w, scale = coverWidthFor(col:getSize().h)
        -- (not exceeding the space left for the column)
        scale = math.min(scale, cw / bw)
        local rounded = require("apps/filemanager/filemanager")._aire_rounded_covers == true
        cover = FrameContainer:new{
            bordersize = Size.border.thin,
            radius = rounded and Screen:scaleBySize(8) or 0,
            _aire_clip_corners = rounded,
            padding = 0,
            margin = 0,
            ImageWidget:new{
                image = bb,
                image_disposable = false, -- original is freed when the page closes
                scale_factor = scale,
            },
        }
        cover = P.tappable(cover, h.cover_tap, h.cover_hold)
    else
        col = buildCol(width)
    end

    local top = HorizontalGroup:new{ align = "top" }
    if cover then
        table.insert(top, cover)
        table.insert(top, HorizontalSpan:new{ width = gap })
    end
    table.insert(top, col)

    local vg = VerticalGroup:new{
        align = "left",
        top,
    }

    -- 4 metric mini-cards (Progress, Time, Notes, Last)
    if h.m_prog_val then
        local LeftContainer = require("ui/widget/container/leftcontainer")
        local c_gap = Screen:scaleBySize(8)
        local c_pad = Screen:scaleBySize(8)
        local c_w = math.floor((width - 3 * c_gap) / 4)
        local in_c_w = math.max(10, c_w - 2 * (c_pad + Size.border.thin))
        local function makeInner(val_str, sub_str, with_bar_pct, tap_cb, extra_str)
            local inner = VerticalGroup:new{ align = "left" }
            table.insert(inner, TextWidget:new{
                text = val_str,
                face = Font:getFace("cfont", 15),
                bold = true,
                max_width = in_c_w,
            })
            if with_bar_pct ~= nil then
                table.insert(inner, VerticalSpan:new{ width = Screen:scaleBySize(4) })
                table.insert(inner, P.bar(in_c_w, with_bar_pct / 100))
                table.insert(inner, VerticalSpan:new{ width = Screen:scaleBySize(4) })
            else
                table.insert(inner, VerticalSpan:new{ width = Screen:scaleBySize(3) })
            end
            table.insert(inner, TextWidget:new{
                text = sub_str,
                face = Font:getFace("cfont", 11),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                max_width = in_c_w,
            })
            if extra_str then
                table.insert(inner, TextWidget:new{
                    text = extra_str,
                    face = Font:getFace("cfont", 11),
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                    max_width = in_c_w,
                })
            end
            return inner, tap_cb
        end
        local specs = {
            { makeInner(h.m_prog_val, h.m_prog_sub, h.m_pct or 0, h.prog_tap) },
            { makeInner(h.m_time_val or "—", _("Time read")) },
            { makeInner(h.m_notes_val or "0", h.m_notes_sub or _("Highlights"), nil, nil, h.m_notes_extra) },
            { makeInner(package.loaded.aire_ui.capitalize(h.m_last_val or "—"), _("Last")) },
        }
        local max_in_h = 0
        for _, sp in ipairs(specs) do
            max_in_h = math.max(max_in_h, sp[1]:getSize().h)
        end
        local row = HorizontalGroup:new{ align = "top" }
        for i, sp in ipairs(specs) do
            if i > 1 then table.insert(row, HorizontalSpan:new{ width = c_gap }) end
            local ih = sp[1]:getSize().h
            if ih < max_in_h then
                table.insert(sp[1], VerticalSpan:new{ width = max_in_h - ih })
                sp[1]:resetLayout()
            end
            local card = FrameContainer:new{
                bordersize = Size.border.thin,
                color = Blitbuffer.COLOR_GRAY,
                background = Blitbuffer.COLOR_GRAY_E,
                radius = Screen:scaleBySize(10),
                padding = c_pad,
                LeftContainer:new{
                    dimen = Geom:new{ w = in_c_w, h = max_in_h },
                    sp[1],
                },
            }
            table.insert(row, sp[2] and P.tappable(card, sp[2], nil) or card)
        end
        table.insert(vg, VerticalSpan:new{ width = gap })
        table.insert(vg, row)
    end

    -- Rating and review (same style as Book status): go below the synopsis
    local summary_group
    if h.show_summary then
        local IconWidget = require("ui/widget/iconwidget")
        local pad = Screen:scaleBySize(10)
        local in_w = math.max(10, width - 2 * (pad + Size.border.thin))
        local n = math.max(0, math.min(5, math.floor(h.rating or 0)))
        local rating_lbl
        if n <= 0 then rating_lbl = _("Not rated")
        elseif n == 1 then rating_lbl = _("1 of 5 stars")
        else rating_lbl = string.format(_("%d of 5 stars"), n) end
        local left = VerticalGroup:new{
            align = "left",
            TextWidget:new{ text = _("RATING"), face = Font:getFace("cfont", 11), bold = true,
                fgcolor = Blitbuffer.COLOR_DARK_GRAY },
            VerticalSpan:new{ width = Screen:scaleBySize(2) },
            TextWidget:new{ text = rating_lbl, face = Font:getFace("cfont", 12),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY },
        }
        local star_sz = Screen:scaleBySize(22)
        local stars = HorizontalGroup:new{ align = "center" }
        for i = 1, 5 do
            if i > 1 then table.insert(stars, HorizontalSpan:new{ width = Screen:scaleBySize(3) }) end
            table.insert(stars, IconWidget:new{ icon = i <= n and "star.full" or "star.empty",
                width = star_sz, height = star_sz, alpha = true })
        end
        local row_h = math.max(left:getSize().h, star_sz)
        local rating_card = FrameContainer:new{
            width = width,
            bordersize = Size.border.thin,
            color = Blitbuffer.COLOR_GRAY,
            background = Blitbuffer.COLOR_GRAY_E,
            radius = Screen:scaleBySize(10),
            padding = pad,
            package.loaded.aire_ui.sides(in_w, row_h, left, stars),
        }
        local rv_face = Font:getFace("cfont", 13)
        local probe = TextBoxWidget:new{ text = "M", face = rv_face, width = in_w }
        local rv_line = probe:getLineHeight()
        probe:free()
        local review_card = FrameContainer:new{
            width = width,
            bordersize = Size.border.thin,
            color = Blitbuffer.COLOR_GRAY,
            background = Blitbuffer.COLOR_WHITE,
            radius = Screen:scaleBySize(10),
            padding = pad,
            VerticalGroup:new{
                align = "left",
                TextWidget:new{ text = _("REVIEW / NOTES"), face = Font:getFace("cfont", 11), bold = true,
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY },
                VerticalSpan:new{ width = Screen:scaleBySize(4) },
                TextBoxWidget:new{
                    text = h.review or (h.summary_edit and _("Tap to add or edit your review of this book…") or "—"),
                    face = rv_face,
                    fgcolor = h.review and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_DARK_GRAY,
                    width = in_w,
                    height = rv_line * 2,
                    height_adjust = true,
                    height_overflow_show_ellipsis = true,
                },
            },
        }
        local edit = h.summary_edit
        summary_group = VerticalGroup:new{
            align = "left",
            VerticalSpan:new{ width = Screen:scaleBySize(8) },
            P.tappable(rating_card, edit, edit),
            VerticalSpan:new{ width = Screen:scaleBySize(8) },
            P.tappable(review_card, edit, edit),
        }
    end

    -- FILE card (Option A) — built first to subtract its height from fixed_h
    local file_card
    if h.file_line1 or h.file_line2 then
        local f_pad = Screen:scaleBySize(10)
        local in_fw = math.max(10, width - 2 * (f_pad + Size.border.thin))
        local f_vg = VerticalGroup:new{
            align = "left",
            TextWidget:new{
                text = _("FILE"),
                face = Font:getFace("cfont", 11),
                bold = true,
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            },
        }
        if h.file_line1 then
            table.insert(f_vg, VerticalSpan:new{ width = Screen:scaleBySize(4) })
            table.insert(f_vg, TextBoxWidget:new{
                text = h.file_line1,
                face = Font:getFace("cfont", 13),
                fgcolor = Blitbuffer.COLOR_BLACK,
                bgcolor = Blitbuffer.COLOR_GRAY_E,
                width = in_fw,
            })
        end
        if h.file_line2 then
            table.insert(f_vg, VerticalSpan:new{ width = Screen:scaleBySize(2) })
            table.insert(f_vg, TextBoxWidget:new{
                text = h.file_line2,
                face = Font:getFace("cfont", 12),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                bgcolor = Blitbuffer.COLOR_GRAY_E,
                width = in_fw,
            })
        end
        file_card = FrameContainer:new{
            width = width,
            bordersize = Size.border.thin,
            color = Blitbuffer.COLOR_GRAY,
            background = Blitbuffer.COLOR_GRAY_E,
            radius = Screen:scaleBySize(10),
            padding = f_pad,
            f_vg,
        }
        file_card = P.tappable(file_card, h.file_tap, h.file_hold)
    end
    local file_card_h = file_card and (gap + file_card:getSize().h) or 0

    -- Bottom space: a bit of breathing room and the gray line separating sections
    local bottom_h = Size.padding.large + Size.line.medium

    if summary_group then
        table.insert(vg, summary_group)
        vg:resetLayout()
    end

    local needed_h = vg:getSize().h + file_card_h + (h.has_extra_rows and bottom_h or 0)
    local k = kvp._bi_header_k or math.ceil(needed_h / kvp.item_height)
    if not h.has_extra_rows and kvp.items_per_page then
        k = kvp.items_per_page
    end
    local total_h = k * kvp.item_height
    if not h.has_extra_rows and kvp.dimen and kvp.title_bar then
        local avail_h = kvp.dimen.h - kvp.title_bar:getHeight() - Size.padding.large
        if avail_h > total_h then total_h = avail_h end
    end
    local side_off = math.max(0, math.floor((kvp.item_width - width) / 2))
    local function hAlign(w)
        if side_off <= 0 then return w end
        return HorizontalGroup:new{ align = "top", HorizontalSpan:new{ width = side_off }, w }
    end
    local inner_vg = VerticalGroup:new{
        align = "left",
        hAlign(vg),
    }
    if file_card then
        local bottom_pad = h.has_extra_rows and bottom_h or 0
        local spacer = math.max(gap, total_h - vg:getSize().h - file_card:getSize().h - bottom_pad)
        table.insert(inner_vg, VerticalSpan:new{ width = spacer })
        table.insert(inner_vg, hAlign(file_card))
    end
    if h.has_extra_rows then
        local used_h = inner_vg:getSize().h
        table.insert(inner_vg, VerticalSpan:new{ width = math.max(0, total_h - used_h - Size.line.thin) })
        table.insert(inner_vg, LineWidget:new{
            background = Blitbuffer.COLOR_LIGHT_GRAY,
            dimen = Geom:new{ w = kvp.item_width, h = Size.line.thin },
        })
        inner_vg:resetLayout()
    end
    local widget = WidgetContainer:new{
        dimen = Geom:new{ w = kvp.item_width, h = total_h },
        inner_vg,
    }
    return widget, k
end

safeWrap(KeyValuePage, "init", function(orig_KVP_init, self, ...)
    orig_KVP_init(self, ...)
    local h = rawget(self, "_bi_header")
    if not h then return end
    local ok, err = pcall(function()
        -- Remove KeyValuePage's random span_height so spacing
        -- under the subtitle is exactly TitleBar's S(12) (like everywhere else)
        local vg_root = self[1] and self[1][1] and self[1][1][1]
        if vg_root and vg_root[2] and vg_root[2].width and not vg_root[2][1] then
            vg_root[2].width = 0
            if vg_root.resetLayout then vg_root:resetLayout() end
        end
        local widget, k = buildHeaderWidget(self, h)
        if k > self.items_per_page or (k == self.items_per_page and #self.kv_pairs > 0) then
            widget:free()
            error("cabecera demasiado alta: " .. k .. " filas")
        end
        -- Reused in _populateItems right below (previously it was discarded and
        -- rebuilt, scaling the cover twice on open)
        self._bi_header_widget = widget
        for i = 1, k do
            table.insert(self.kv_pairs, i, { "", "", _bi_placeholder = true })
        end
        self._bi_header_k = k
        self.pages = math.ceil(#self.kv_pairs / self.items_per_page)
        self:_populateItems()
    end)
    if not ok then
        -- No header: put title, author, etc. rows back on top
        logger.warn("Aire/BookInfo: cabecera con portada:", err)
        if self._bi_header_widget then
            self._bi_header_widget:free()
            self._bi_header_widget = nil
        end
        self._bi_header = nil
        self._bi_header_k = nil
        for i = #self.kv_pairs, 1, -1 do
            local e = self.kv_pairs[i]
            if type(e) == "table" and e._bi_placeholder then table.remove(self.kv_pairs, i) end
        end
        for i = #h.fallback, 1, -1 do
            local e = h.fallback[i]
            e._hidden = nil
            table.insert(self.kv_pairs, 1, e)
        end
        self.pages = math.ceil(#self.kv_pairs / self.items_per_page)
        local ok2, err2 = pcall(self._populateItems, self)
        if not ok2 then logger.warn("Aire/BookInfo: al restaurar las filas:", err2) end
    end
end, TAG)

safeWrap(KeyValuePage, "_populateItems", function(orig_KVP_populateItems_header, self, ...)
    orig_KVP_populateItems_header(self, ...)
    local k = self._bi_header_k
    if not k or self.show_page ~= 1 or not self.main_content then return end
    local ok, err = pcall(function()
        local first_pos
        local removed = {}
        for i = #self.main_content, 1, -1 do
            local w = self.main_content[i]
            if type(w) == "table" and w.kv_pairs_idx and w.kv_pairs_idx <= k then
                removed[w] = true
                if w.free then w:free() end
                table.remove(self.main_content, i)
                first_pos = i
            end
        end
        if not first_pos then return end
        -- First time, the header already measured in init; later (returning to
        -- page 1) a new one: KOReader frees what was on the page
        local widget = self._bi_header_widget
        self._bi_header_widget = nil
        if not widget then widget = buildHeaderWidget(self, self._bi_header) end
        table.insert(self.main_content, first_pos, widget)
        self.main_content:resetLayout()
        if self.layout then
            for i = #self.layout, 1, -1 do
                local row = self.layout[i]
                if row and removed[row[1]] then table.remove(self.layout, i) end
            end
        end
    end)
    if not ok then logger.warn("Aire/BookInfo: no se pudo pintar la cabecera:", err) end
end, TAG)

safeWrap(KeyValuePage, "onCloseWidget", function(orig_KVP_onCloseWidget, self, ...)
    if self._bi_header_widget then -- (measured but never used)
        self._bi_header_widget:free()
        self._bi_header_widget = nil
    end
    if self._bi_cover_bb then
        self._bi_cover_bb:free()
    end
    self._bi_cover_bb = nil
    if orig_KVP_onCloseWidget then return orig_KVP_onCloseWidget(self, ...) end
end, TAG)

logger.dbg("Aire/BookInfo: aplicado desde el plugin")
