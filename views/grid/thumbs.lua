--[[
    aire.koplugin/views/grid/thumbs.lua
    On-disk cover thumbnails, already scaled to cell size for
    Library / Collections / History. First time works as usual
    (read cover from CoverBrowser, decompress, and scale) and saves
    here; subsequent loads just read a small file.

    Folder: <KOReader data>/cache/aire-thumbs/
    Name:   md5(path | file size | mtime | width×height) -> if book
             changes or cell resizes, it becomes a different thumbnail.
    Format: "AIRE1 w h type stride\n" + Blitbuffer data compressed with
             zstd (same as CoverBrowser uses for its covers).

    All protected: if anything fails, returns nil and cover is built
    as before.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local C = ffi.C

local ok_z, zstd = pcall(require, "ffi/zstd")
if not ok_z then zstd = nil end

local DIR = DataStorage:getDataDir() .. "/cache/aire-thumbs"
local MAX_FILES = 600 -- past this limit oldest ones are deleted
local TRIM_EVERY = 40 -- trim after N writes (avoids scanning cache on every prefetch)
-- Starts "full": first maybeTrim() each session trims. Otherwise, with
-- sessions under TRIM_EVERY writes the cache would grow unbounded.
local puts_since_trim = TRIM_EVERY

local M = {}

local dir_ready = false
local function ensureDir()
    if dir_ready then return true end
    local cache = DataStorage:getDataDir() .. "/cache"
    if lfs.attributes(cache, "mode") ~= "directory" then lfs.mkdir(cache) end
    if lfs.attributes(DIR, "mode") ~= "directory" then lfs.mkdir(DIR) end
    dir_ready = lfs.attributes(DIR, "mode") == "directory"
    return dir_ready
end

local function fileFor(path, w, h)
    local attr = lfs.attributes(path)
    if not attr then return nil end
    return DIR .. "/" .. md5(table.concat({ path, attr.size or 0, attr.modification or 0, w .. "x" .. h }, "|")) .. ".thumb"
end

--- Saved thumbnail of path for a w×h box, or nil.
-- Returned Blitbuffer belongs to caller (must be freed).
function M.get(path, w, h)
    if not zstd or not path then return nil end
    local ok, res = pcall(function()
        local f = fileFor(path, w, h)
        if not f then return nil end
        local fh = io.open(f, "rb")
        if not fh then return nil end
        local head = fh:read("*l")
        local data = fh:read("*a")
        fh:close()
        local bw, bh, btype, stride = (head or ""):match("^AIRE1 (%d+) (%d+) (%d+) (%d+)$")
        bw, bh, btype, stride = tonumber(bw), tonumber(bh), tonumber(btype), tonumber(stride)
        if not (bw and bh and btype and stride and data and #data > 0) then return nil end
        local buf, size = zstd.zstd_uncompress_ctx(ffi.cast("const void *", data), #data)
        if tonumber(size) ~= stride * bh then
            C.free(buf)
            return nil
        end
        local bb = Blitbuffer.new(bw, bh, btype, buf, stride)
        bb:setAllocated(1)
        return bb
    end)
    if ok then return res end
    logger.dbg("Aire/Thumbs: no se pudo leer", path, res)
    return nil
end

--- Saves bb (already scaled) as thumbnail of path for a w×h box.
function M.put(path, w, h, bb)
    if not zstd or not path or not bb or not ensureDir() then return end
    local wrote = false
    local ok, err = pcall(function()
        local f = fileFor(path, w, h)
        if not f then return end
        local size = bb.stride * bb.h
        local cbuf, clen = zstd.zstd_compress(bb.data, size)
        local fh = io.open(f .. ".tmp", "wb")
        if not fh then
            C.free(cbuf)
            return
        end
        fh:write(string.format("AIRE1 %d %d %d %d\n", bb:getWidth(), bb:getHeight(), bb:getType(), bb.stride))
        fh:write(ffi.string(cbuf, tonumber(clen)))
        fh:close()
        C.free(cbuf)
        os.rename(f .. ".tmp", f)
        wrote = true
    end)
    if ok and wrote then
        puts_since_trim = puts_since_trim + 1
    elseif not ok then
        logger.dbg("Aire/Thumbs: no se pudo guardar", path, err)
    end
end

--- If too many, delete the oldest ones (by access/change time).
function M.trim()
    if not ensureDir() then return end
    pcall(function()
        local list = {}
        for name in lfs.dir(DIR) do
            if name:match("%.thumb$") then
                local p = DIR .. "/" .. name
                local t = lfs.attributes(p, "access") or lfs.attributes(p, "modification")
                if t then table.insert(list, { p = p, t = t }) end
            elseif name:match("%.tmp$") then
                os.remove(DIR .. "/" .. name)
            end
        end
        if #list <= MAX_FILES then return end
        table.sort(list, function(a, b) return a.t < b.t end)
        for i = 1, #list - MAX_FILES do os.remove(list[i].p) end
    end)
end

--- Trims cache only when enough new writes have accumulated.
function M.maybeTrim()
    if puts_since_trim < TRIM_EVERY then return end
    puts_since_trim = 0
    M.trim()
end

--- Delete all (e.g. from tests menu).
function M.clear()
    puts_since_trim = 0
    if lfs.attributes(DIR, "mode") ~= "directory" then return end
    pcall(function()
        for name in lfs.dir(DIR) do
            if name ~= "." and name ~= ".." then os.remove(DIR .. "/" .. name) end
        end
    end)
end

M.DIR = DIR
return M
