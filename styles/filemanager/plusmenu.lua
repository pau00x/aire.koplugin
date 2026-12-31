--[[
    aire.koplugin/styles/filemanager/plusmenu.lua
    Botón "+" del explorador: los botones de KOReader en dos columnas y por
    grupos (archivos · carpetas · lo demás), con nombres cortos. Lo que KOReader
    o un plugin añadan y no esté aquí se conserva, en el primer grupo.
    Con archivos seleccionados se deja como está.
--]]

local FileManager = require("apps/filemanager/filemanager")
local _ = require("gettext")
local C_ = _.pgettext
local safeWrap = package.loaded.aire_ui.safeWrap
local TAG = "Aire/PlusMenu"

-- Texto de KOReader -> grupo y nombre corto
local KNOWN = {
    [_("Select files")]                 = { 1 },
    [_("New folder")]                   = { 1, C_("aire", "Create folder") },
    [_("Paste")]                        = { 1 },
    [_("Open random document")]         = { 1, C_("aire", "Random book") },
    [_("Go to HOME folder")]            = { 2, C_("aire", "Go to home folder") },
    [_("Set as HOME folder")]           = { 2, C_("aire", "Use as home folder") },
    [_("Folder shortcuts")]             = { 2 },
    [_("Add to folder shortcuts")]      = { 2, C_("aire", "Add to shortcuts") },
    [_("Remove from folder shortcuts")] = { 2, C_("aire", "Remove from shortcuts") },
}
local ORDER = { _("Select files"), _("New folder"), _("Paste"), _("Open random document"),
    _("Go to HOME folder"), _("Set as HOME folder"), _("Folder shortcuts"),
    _("Add to folder shortcuts"), _("Remove from folder shortcuts") }

if type(FileManager.getPlusDialogButtons) == "function" then
    safeWrap(FileManager, "getPlusDialogButtons", function(orig, self, ...)
        local title, buttons = orig(self, ...)
        if self.selected_files or type(buttons) ~= "table" then return title, buttons end
        local found, groups, last, after_sep = {}, { {}, {} }, {}, false
        for _i, row in ipairs(buttons) do
            if #row == 0 then after_sep = true end
            for _j, b in ipairs(row) do
                local k = b.text and KNOWN[b.text]
                if k then
                    found[b.text] = b
                else
                    -- (tras el separador de KOReader: Analizar la información…)
                    table.insert(after_sep and last or groups[1], b)
                end
            end
        end
        local extra = groups[1]
        groups[1] = {}
        for _i, text in ipairs(ORDER) do
            local b = found[text]
            if b then
                b.text = KNOWN[text][2] or text
                table.insert(groups[KNOWN[text][1]], b)
            end
        end
        for _i, b in ipairs(extra) do table.insert(groups[1], b) end
        local res = {}
        for _i, g in ipairs(groups) do
            if #g > 0 and #res > 0 then table.insert(res, {}) end
            for i = 1, #g, 2 do table.insert(res, { g[i], g[i + 1] }) end
        end
        if #last > 0 then
            table.insert(res, {})
            for _i, b in ipairs(last) do table.insert(res, { b }) end
        end
        return title, res
    end, TAG)
end
