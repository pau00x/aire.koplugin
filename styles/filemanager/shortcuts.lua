--[[
    aire.koplugin/styles/filemanager/shortcuts.lua
    Modern redesign of FileManagerShortcuts ("Folder shortcuts"):
      - Unified header with count subtitle ("N shortcuts") and + button on the right
      - Each shortcut in a rounded white card with folder icon, bold name,
        and path below in gray
--]]

local FileManagerShortcuts = require("apps/filemanager/filemanagershortcuts")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/Shortcuts"
local AireUI = package.loaded.aire_ui
local S = AireUI.S

if FileManagerShortcuts._aire_shortcuts_styled then return end
FileManagerShortcuts._aire_shortcuts_styled = true



local function styleShortcutItem(item, item_w, item_h, pad_h)
    local entry = item.entry
    if not entry or item._aire_sc_card_done then return end
    item._aire_sc_card_done = true
    -- Shared card (ui/list.lua): folder, bold name (opens a
    -- list), and path below
    local Lst = package.loaded.aire_list
    local card_w, card_h, gap_b = Lst.geometry(item_w, item_h, pad_h)
    local card = Lst.card({
        left = { icon = "aire.folder" },
        title = entry.name or entry.text or "", bold = true,
        sub = entry.folder,
        h = card_h,
    }, card_w)
    Lst.place(item, card, item_w, pad_h, { gap = gap_b, item_h = item_h })
end

local ITEMS_PER_PAGE = 8 -- (with more, cards do not fit and touch each other)

-- ≡ menu: KOReader's (list options) with "Add to folder shortcuts"
-- at the top, as a bottom sheet (KOReader anchored it to its button,
-- which is hidden with Aire's header)
local function showShortcutsMenu(fms)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    AireUI.withTemporaryNew(ButtonDialog, function(base_new, cls, o)
        if dialog or type(o) ~= "table" or type(o.buttons) ~= "table" then return base_new(cls, o) end
        table.insert(o.buttons, 1, { {
            text = _("Add to folder shortcuts"),
            align = "left",
            callback = function()
                UIManager:close(dialog)
                fms:addShortcut()
            end,
        } })
        table.insert(o.buttons, 2, {}) -- separador
        o.anchor = nil
        dialog = base_new(cls, o)
        return dialog
    end, fms.showMenu, fms)
end

safeWrap(FileManagerShortcuts, "onShowFolderShortcutsDialog", function(orig_show, self, select_callback)
    -- Aire's ≡ instead of + (changed when creating the list: Aire's title
    -- bar is already built when KOReader shows it). Tap: menu with
    -- "Add…" at the top; hold: add directly.
    local Menu = require("ui/widget/menu")
    local res = AireUI.withTemporaryNew(Menu, function(base_new, cls, o)
        if type(o) == "table" and o.title_bar_left_icon == "plus" then
            o.title_bar_left_icon = "aire.menu"
            o.onLeftButtonTap = function() showShortcutsMenu(self) end
            o.onLeftButtonHold = function() self:addShortcut() end
        end
        return base_new(cls, o)
    end, orig_show, self, select_callback)
    local sm = self.shortcuts_menu
    if sm and not sm._aire_sc_hooked then
        sm._aire_sc_hooked = true
        sm._aire_own_rows = true -- (styles/ui/menulists.lua)
        sm.with_dots = false
        sm.is_borderless = true
        sm.items_per_page = ITEMS_PER_PAGE
        sm.items_max_lines = nil
        if sm._recalculateDimen then sm:_recalculateDimen(false) end

        local orig_update = sm.updateItems
        -- (Aire's part, protected: if it fails, list stays as KOReader's)
        local function styleList(self)
            if self.title_bar and self.title_bar.setSubTitle then
                local n = self.item_table and #self.item_table or 0
                local sub = n == 0 and _("No saved shortcuts")
                    or T(N_("%1 saved shortcut", "%1 saved shortcuts", n), n)
                self.title_bar._aire_default_subtitle = sub
                self.title_bar:setSubTitle(sub, true)
            end
            if not self.item_group then return end
            -- Rows with shared margin (ui/list.lua)
            package.loaded.aire_list.eachItem(self, function(child, avail_w, ih, pad_h)
                styleShortcutItem(child, avail_w, ih, pad_h)
            end, S(64))
        end
        function sm:updateItems(select_number, ...)
            orig_update(self, select_number, ...)
            local ok, err = pcall(styleList, self)
            if not ok then logger.warn("Aire/Shortcuts:", err) end
        end
        sm:updateItems(1)
        UIManager:setDirty(sm, "ui")
    end
    return res
end, TAG)

logger.dbg("Aire/Shortcuts: aplicado desde el plugin")
