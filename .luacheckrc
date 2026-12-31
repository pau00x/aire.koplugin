-- Same rules as KOReader's own .luacheckrc, plus the names this project uses
unused_args = false
std = "luajit"
-- ignore implicit self
self = false

globals = {
    "G_reader_settings",
    "G_defaults",
    "table.pack",
    "table.unpack",
}

exclude_files = {
    "koreader/",
}

ignore = {
    "211/_.*",  -- unused variables named _something on purpose
    "432/self", -- methods defined inside a wrapped method have their own self
    "631",      -- line is too long
}
