local _ = require("gettext")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$")
if plugin_dir then
    pcall(function() dofile(plugin_dir .. "/core/l10n.lua").load(plugin_dir) end)
end
-- (No "name": KOReader takes it from the folder name, aire.koplugin, and
-- warns in the log that setting it in _meta.lua is deprecated.)
return {
    fullname = _("Aire"),
    -- Aire version (single source: main.lua reads it from here and logs it)
    version = "1.0.0-alpha.3",
    description = _("Home screen with the current book, widgets, library, collections, history and stats, and a bottom navigation bar."),
}
