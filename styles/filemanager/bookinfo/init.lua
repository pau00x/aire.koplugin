--[[
    aire.koplugin/styles/filemanager/bookinfo/init.lua
    Loaded once from main.lua.

    "Book information" and other data screens (KeyValuePage).

    A) Visual hierarchy across all KeyValuePage (Book information,
       Stats, System status…): field names in regular dark gray
       text, values in black, thin gray separator lines.

    B) Reorganized Book information:
         ┌───────┐ Book title
         │cover  │ Author
         │       │ Series #2.5
         │       │ English
         └───────┘ Keywords
         Synopsis in gray, 3 lines…             (tap: full text)
         READING  Reading · 42 % · p. 215 of 512
                  Last read: 2 days ago
                  Highlights: 12 highlights · 3 notes
                  Reading time: 3 h 25 min        (Stats plugin)
                  Pages · Current page · Review (if any)
         FILE     Name · Format · Size "1.2 MB" · Date "15 Nov 2026" ·
                  Folder · Notebook
       - Header: tapping the cover opens it and tapping the synopsis shows it in full;
         holding title, author, series, language, keywords, synopsis,
         or cover lets you edit them, as in the original rows.
       - Series and index in a single row (hold: edit either).
       - Empty rows ("N/A"), empty review, and rating are hidden.

    Pieces, in this order:
      rows     A), for all KeyValuePage
      data     Book information data and rows
      header   its header with cover

    Dot pagination for these screens is in styles/ui/pagination.lua.
    This file loads before styles/ui/init.lua (see main.lua), so it reads
    KeyValueItem from KeyValuePage's original function, unwrapped.
--]]

local KeyValuePage = require("ui/widget/keyvaluepage")
if KeyValuePage._clean_hierarchy_patched then return end
KeyValuePage._clean_hierarchy_patched = true

local DIR = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$") or ""
for _i, name in ipairs({ "rows", "data", "header" }) do
    dofile(DIR .. "/" .. name .. ".lua")
end
