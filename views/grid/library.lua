--[[
    aire.koplugin/views/grid/library.lua
    Session cache for Library book list and metadata.

    Avoids repeating scanBooks (recursive) + loadMetadataUnder (SQLite) after
    every book or tab switch. Reading progress and status come
    separately from BookList.getBookInfo in makeBook(), so they are always
    up to date even when the list is cached.

    Automatically invalidated when:
      - root folder (home_dir) changes,
      - root folder mtime changes,
      - TTL expires (5 min, covers subfolder changes via SSH/Calibre),
      - Library.invalidate() is called (onResume, onNotCharging / USB,
        onBookMetadataChanged, delete / rename / paste in FileManager,
        reloadGridView("library"), CoverBrowser scan finish).

    Usage:
      local Library = dofile(GRID_DIR .. "/library.lua")({
          scanBooks = Books.scanBooks,
          loadMetadataUnder = Books.loadMetadataUnder,
      })
      local files, meta = Library.get(root, BIM)
      Library.invalidate()
--]]

local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

return function(deps)
    local scanBooks = deps.scanBooks
    local loadMetadataUnder = deps.loadMetadataUnder
    local now_fn = deps.now or os.time
    local mtime_fn = deps.mtime or function(p) return lfs.attributes(p, "modification") or 0 end

    local Library = {}
    Library.TTL = 5 * 60 -- segundos

    local cache = nil -- { root, mtime, loaded_at, files, meta }

    function Library.invalidate()
        cache = nil
    end

    function Library.get(root, BIM)
        local mtime = mtime_fn(root)
        local now = now_fn()
        if cache
            and cache.root == root
            and cache.mtime == mtime
            and (now - cache.loaded_at) < Library.TTL
        then
            return cache.files, cache.meta, true
        end
        local files = {}
        scanBooks(root, files, 1)
        local meta = loadMetadataUnder(BIM, root)
        cache = {
            root = root,
            mtime = mtime,
            loaded_at = now,
            files = files,
            meta = meta,
        }
        logger.dbg("Aire/Library: escaneado", root, #files, "libros")
        return files, meta, false
    end

    return Library
end
