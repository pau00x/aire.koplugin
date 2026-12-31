--[[
    aire.koplugin/styles/filemanager/collections.lua
    KOReader collections list (FileManagerCollection:onShowCollList),
    opened via "Collections…" in a book sheet (pick which collections
    it belongs to) and from KOReader's menu. Loaded once from main.lua.

      - Each collection in a rounded card, like Table of contents or Bookmarks.
      - When picking: Aire round checkbox on the right; checked ones in gray.
        At the top, three bars (a ✓ in KOReader) open the usual menu
        (new collection, select all / none, apply selection).
      - Regular list: book count (and KOReader marks) in gray on the right.
      - Tapping a collection turns the card gray briefly (KOReader
        inverted the whole rectangle to black, with square corners).
--]]

local FileManagerCollection = require("apps/filemanager/filemanagercollection")
local Menu = require("ui/widget/menu")
local logger = require("logger")
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/Collections"
local AireUI = package.loaded.aire_ui
local S = AireUI.S

if FileManagerCollection._aire_coll_styled then return end
FileManagerCollection._aire_coll_styled = true

local ITEMS_PER_PAGE = 8


local function styleCollItem(item, item_w, item_h, pad_h, selected)
    local entry = item.entry
    if not entry or item._aire_coll_done then return end
    item._aire_coll_done = true
    -- Shared card (ui/list.lua): bold name (opens a list) and, on
    -- the right, the checkbox when picking or the count; selected ones in gray
    local Lst = package.loaded.aire_list
    local card_w, card_h, gap_b = Lst.geometry(item_w, item_h, pad_h)
    local is_sel = selected ~= nil and selected[entry.name] ~= nil
    local right
    if selected then
        right = { check = is_sel }
    elseif entry.mandatory ~= nil and tostring(entry.mandatory) ~= "" then
        right = { text = tostring(entry.mandatory) }
    end
    local card = Lst.card({
        title = entry.text or "", bold = true,
        right = right,
        state = is_sel and "selected" or nil,
        h = card_h,
    }, card_w)
    Lst.place(item, card, item_w, pad_h, { gap = gap_b, item_h = item_h })
    item.onTapSelect = Lst.onTapFlash
end

safeWrap(FileManagerCollection, "onShowCollList", function(orig_show, self, ...)
    -- Three bars instead of ✓ (changed when creating the list: Aire's title
    -- bar is already built when KOReader shows it)
    local own_new = rawget(Menu, "new")
    local base_new = Menu.new
    rawset(Menu, "new", function(cls, o)
        if type(o) == "table" and o.title_bar_left_icon == "check" then
            o.title_bar_left_icon = "appbar.menu"
        end
        return base_new(cls, o)
    end)
    local ok_s, res = pcall(orig_show, self, ...)
    rawset(Menu, "new", own_new)
    if not ok_s then error(res, 0) end

    local menu = self.coll_list
    if not menu or menu._aire_coll_hooked then return res end
    menu._aire_coll_hooked = true
    menu._aire_own_rows = true -- (styles/ui/menulists.lua)
    local manager = self
    local ok, err = pcall(function()
        menu.items_per_page = ITEMS_PER_PAGE
        menu.items_max_lines = nil
        if menu._recalculateDimen then menu:_recalculateDimen(false) end
        safeWrap(menu, "updateItems", function(orig_update, self, select_number, ...)
            orig_update(self, select_number, ...)
            if not self.item_group then return end
            -- Rows with shared margin (ui/list.lua)
            package.loaded.aire_list.eachItem(self, function(child, avail_w, ih, pad_h)
                styleCollItem(child, avail_w, ih, pad_h, manager.selected_collections)
            end, S(56))
        end, TAG)
        menu:updateItems(1)
    end)
    if not ok then logger.warn("Aire/Collections:", err) end
    return res
end, TAG)

logger.dbg("Aire/Collections: aplicado desde el plugin")
