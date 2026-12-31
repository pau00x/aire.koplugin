--[[
    aire.koplugin/styles/reader/highlight.lua
    Reader highlights (ReaderHighlight). Loaded once from main.lua.

      - Holding a word that is already highlighted opens the usual
        dictionary popup, but its "Highlight" button becomes
        "Delete highlight" and removes that highlight. (In KOReader that button only
        changes to "Unhighlight" to cancel the new selection; an existing
        highlight could not be removed from there.)
      - Same for "Add to vocabulary builder": if the word is already
        saved, the button shows "Remove from vocabulary
        builder" (the plugin only changed it after adding it).
--]]

local DictQuickLookup = require("ui/widget/dictquicklookup")
local ReaderHighlight = require("apps/reader/modules/readerhighlight")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local C_ = _.pgettext
local AireUI = package.loaded.aire_ui
local safeWrap = AireUI.safeWrap
local TAG = "Aire/Highlight"

if ReaderHighlight._aire_hold_existing then return end
ReaderHighlight._aire_hold_existing = true

local function insideBox(pos, box)
    return pos and box and box.x <= pos.x and box.y <= pos.y
        and box.x + box.w >= pos.x and box.y + box.h >= pos.y
end

-- On hold: remember if a saved highlight was held
safeWrap(ReaderHighlight, "onHold", function(orig_onHold, self, arg, ges, ...)
    self._aire_existing_idx = nil
    pcall(function()
        if self.select_mode or not ges or not ges.pos then return end
        local boxes = self.view and self.view.highlight and self.view.highlight.visible_boxes
        if not boxes or #boxes == 0 then return end
        local pos = self.view:screenToPageTransform(ges.pos)
        for _i, box in ipairs(boxes) do
            if insideBox(pos, box.rect) then
                self._aire_existing_idx = box.index
                self._aire_existing_time = os.time()
                return
            end
        end
    end)
    return orig_onHold(self, arg, ges, ...)
end, TAG)

-- Dictionary popup opened from there: "Delete highlight"
safeWrap(DictQuickLookup, "init", function(orig_dq_init, self, ...)
    local res = { orig_dq_init(self, ...) }
    pcall(function()
        local hl = self.highlight
        local idx = hl and hl._aire_existing_idx
        -- only right after holding (not when looking up a word manually)
        if idx and os.time() - (hl._aire_existing_time or 0) > 5 then idx = nil end
        if not idx or not self.button_table or not self.button_table.getButtonById then return end
        local btn = self.button_table:getButtonById("highlight")
        if not btn then return end
        btn:setText(_("Delete highlight"), btn.width)
        btn.callback = function()
            hl._aire_existing_idx = nil
            local annotations = hl.ui and hl.ui.annotation and hl.ui.annotation.annotations
            if annotations and annotations[idx] then
                hl:deleteHighlight(idx)
            end
            self.save_highlight = false
            self:onClose()
            UIManager:setDirty(hl.dialog, "ui")
        end
    end)
    -- Vocabulary: word is already saved -> "Remove…" from the start
    pcall(function()
        local bt = self.button_table
        local btn = bt and bt.button_by_id and bt.button_by_id["vocabulary"]
        if not btn or self._vocabbuilder_action_state ~= nil then return end
        local dict = self.ui and self.ui.dictionary
        local spec = dict and dict._dict_buttons and dict._dict_buttons["vocabulary"]
        local DB = spec and type(spec.callback) == "function" and package.loaded.aire_ui.getUpValue(spec.callback, "DB")
        local word = self.lookupword or self.word
        if DB and DB.hasWord and word and DB:hasWord(word) then
            self._vocabbuilder_action_state = false
            btn:setText(_("Remove from vocabulary builder"), btn.width)
        end
    end)
    return unpack(res)
end, TAG)

-- Buttons when tapping a highlight: Aire trash icon and, on the row that moves
-- start and end, words instead of KOReader's symbols
safeWrap(ReaderHighlight, "showHighlightDialog", function(orig, self, ...)
    local ButtonDialog = require("ui/widget/buttondialog")
    local own_new, orig_new = rawget(ButtonDialog, "new"), ButtonDialog.new
    ButtonDialog.new = function(cls, o)
        ButtonDialog.new = own_new
        local rows = type(o) == "table" and o.name == "edit_highlight_dialog" and o.buttons
        if rows and rows[1] and rows[1][1] and rows[2] and #rows[2] == 4 then
            rows[1][1].text = nil
            rows[1][1].icon = "aire.trash"
            rows[1][1].icon_width = AireUI.S(22)
            rows[1][1].icon_height = AireUI.S(33.5) -- (text height of the other buttons)
            local names = { C_("aire", "‹ Start"), C_("aire", "Start ›"), C_("aire", "‹ End"), C_("aire", "End ›") }
            for i, b in ipairs(rows[2]) do b.text = names[i] end
        end
        return orig_new(cls, o)
    end
    local res = { pcall(orig, self, ...) }
    ButtonDialog.new = own_new
    if not res[1] then error(res[2], 0) end
    return unpack(res, 2)
end, TAG)

logger.dbg("Aire/Highlight: aplicado desde el plugin")
