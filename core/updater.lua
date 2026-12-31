--[[
    aire.koplugin/core/updater.lua
    Aire updates from GitHub releases (no UI: the sheets
    and menu are in views/update_sheet.lua).

      fetchLatest(include_beta)   -> info | nil, err     (without the GitHub API)
      isNewer(a, b)               -> true if version a is greater than b
      download(info, on_progress) -> zip path | nil, err
      install(zip_path, info)     -> true | nil, err

    Installation: unzips to <plugins>/aire.koplugin.new, verifies
    (_meta.lua and main.lua, and expected version), moves current folder to
    aire.koplugin.old and the new one to aire.koplugin. If anything fails, the installed
    copy stays intact. .old is deleted on the next startup that reaches
    the file browser cleanly (cleanup, from views/update_sheet.lua). KOReader only loads *.koplugin folders, so .new and
    .old are never loaded. Aire settings live in settings.reader.lua and
    thumbnails in cache/: nothing lives inside the plugin folder.
--]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local M = {}

M.REPO = "pau00x/aire.koplugin"
M.RELEASES_URL = "https://github.com/" .. M.REPO .. "/releases"
local TAG = "Aire/Update:"

-- Plugin folder (this file's folder, without /core)
local PLUGIN_DIR = (debug.getinfo(1, "S").source or ""):match("^@(.*)/core/[^/]*$") or "plugins/aire.koplugin"
M.PLUGIN_DIR = PLUGIN_DIR

-- Version from _meta.lua read as text (dofile would reload translations)
local function readVersion(dir)
    local fh = io.open(dir .. "/_meta.lua", "r")
    if not fh then return nil end
    local meta = fh:read("*a") or ""
    fh:close()
    return meta:match('version%s*=%s*"([^"]+)"')
end

function M.installedVersion()
    return readVersion(PLUGIN_DIR) or "0"
end

-- Is this the dev build? (includes dev/ folder; regular build does not)
function M.hasDevFolder()
    return lfs.attributes(PLUGIN_DIR .. "/dev", "mode") == "directory"
end

-- Each release ships two packages of the same plugin: regular and dev
-- (with dev/). The second intentionally does not start with "aire-": already
-- published versions install the first "aire-*.zip" they find.
local ASSET_NORMAL = "^aire%-.+%.zip$"
local ASSET_DEV = "^aire_dev%-.+%.zip$"

-- Package matching the installed variant. If looking for dev
-- and the release does not include it, fall back to regular.
function M.pickAsset(assets, want_dev)
    local normal, dev
    for _i, a in ipairs(type(assets) == "table" and assets or {}) do
        if type(a) == "table" and type(a.name) == "string" then
            if not normal and a.name:match(ASSET_NORMAL) then normal = a end
            if not dev and a.name:match(ASSET_DEV) then dev = a end
        end
    end
    if want_dev and dev then return dev, true end
    return normal, false
end

---------------------------------------------------------------------------
-- Versions: "v0.2.0", "0.2.0", "0.2.0-beta.1" (anything after "-" is lower)
---------------------------------------------------------------------------
local function parseVersion(v)
    v = tostring(v or ""):gsub("^[vV]", "")
    local main, pre = v:match("^([%d%.]+)%-?(.*)$")
    local nums = {}
    for n in (main or ""):gmatch("%d+") do table.insert(nums, tonumber(n)) end
    return nums, pre or ""
end

local function comparePre(pa, pb)
    local sa, sb = {}, {}
    for p in pa:gmatch("[^%.]+") do table.insert(sa, p) end
    for p in pb:gmatch("[^%.]+") do table.insert(sb, p) end
    for i = 1, math.max(#sa, #sb) do
        local x, y = sa[i], sb[i]
        if x == nil then return false end
        if y == nil then return true end
        if x ~= y then
            local nx, ny = x:match("^%d+$") and tonumber(x), y:match("^%d+$") and tonumber(y)
            if nx and ny then return nx > ny end
            if nx then return false end
            if ny then return true end
            return x > y
        end
    end
    return false
end

function M.isNewer(a, b)
    local na, pa = parseVersion(a)
    local nb, pb = parseVersion(b)
    for i = 1, math.max(#na, #nb) do
        local x, y = na[i] or 0, nb[i] or 0
        if x ~= y then return x > y end
    end
    -- Same numbers: final release is greater than its beta
    if pa == "" and pb ~= "" then return true end
    if pa ~= "" and pb == "" then return false end
    return comparePre(pa, pb)
end

-- Also offer prereleases? Whatever the user chose; if unset,
-- only to users who already have one installed (alpha or beta).
function M.wantsPrerelease(setting, version)
    if setting ~= nil then return setting == true end
    local _nums, pre = parseVersion(version)
    return pre ~= ""
end

---------------------------------------------------------------------------
-- Red
---------------------------------------------------------------------------
local function request(url, sink, timeout, maxtime, accept)
    local http = require("socket.http")
    local socket = require("socket")
    local socketutil = require("socketutil")
    maxtime = maxtime or 60
    socketutil:set_timeout(timeout or 15, maxtime)
    -- set_timeout only limits wait between chunks: total time is checked here
    local start_ts = os.time()
    local function timed_sink(chunk, err)
        if chunk and os.time() - start_ts > maxtime then return nil, socketutil.SINK_TIMEOUT_CODE end
        return sink(chunk, err)
    end
    local ok, code, headers, status = pcall(function()
        return socket.skip(1, http.request{
            url = url,
            sink = timed_sink,
            headers = { ["Accept"] = accept or "application/vnd.github+json" },
        })
    end)
    socketutil:reset_timeout()
    if not ok then return nil, tostring(code) end
    if code ~= 200 then return nil, tostring(status or code or "network unreachable") end
    return true, headers
end

-- Versions in GitHub's public feed (releases.atom), in the order they come. The
-- GitHub API would give everything at once, but it only allows 60 anonymous
-- requests per hour from each connection.
function M.parseFeed(xml)
    local versions = {}
    for tag in tostring(xml or ""):gmatch('href="[^"]*/releases/tag/([^"/]+)"') do
        if tag:match("^v?%d+%.%d+") then table.insert(versions, (tag:gsub("^v", ""))) end
    end
    return versions
end

-- version.txt, published with each release (scripts/kindle_copy.py --zip):
--   version 1.0.0
--   date 2027-01-15
--   file aire-1.0.0.zip <bytes> <sha256>
--   file aire_dev-1.0.0.zip <bytes> <sha256>
--   (blank line)
--   the changes, in Markdown
function M.parseManifest(text)
    text = tostring(text or ""):gsub("\r", "")
    local head, notes = text:match("^(.-)\n\n(.*)$")
    head = head or text
    local m = { notes = notes or "", files = {} }
    for line in head:gmatch("[^\n]+") do
        local key, value = line:match("^(%l+) (.+)$")
        if key == "version" then
            m.version = value
        elseif key == "date" then
            m.date = value:match("^%d%d%d%d%-%d%d%-%d%d$")
        elseif key == "file" then
            local name, size, sha256 = value:match("^([%w%._%-]+) (%d+) (%x+)$")
            if name and #sha256 == 64 then
                table.insert(m.files, { name = name, size = tonumber(size), sha256 = sha256 })
            end
        end
    end
    if not m.version or #m.files == 0 then return nil end
    return m
end

local function getText(url, max_size)
    local chunks, size = {}, 0
    local ok, err = request(url, function(chunk, serr)
        if chunk then
            size = size + #chunk
            if size > max_size then return nil, "too large" end
            table.insert(chunks, chunk)
        end
        return 1, serr
    end, 15, 30, "*/*")
    if not ok then return nil, err end
    return table.concat(chunks)
end

-- Latest published version. include_beta: also alphas and betas.
-- info = { version, date, prerelease, notes, url, size, asset, sha256, dev };
-- only version and prerelease if it is not newer than the installed one.
function M.fetchLatest(include_beta)
    local feed, err = getText(M.RELEASES_URL .. ".atom", 2 * 1024 * 1024)
    if not feed then return nil, err end
    local version
    for _i, v in ipairs(M.parseFeed(feed)) do
        if (include_beta or not v:find("-", 1, true)) and (not version or M.isNewer(v, version)) then
            version = v
        end
    end
    -- Nothing for this channel (only pre-releases so far): up to date
    version = version or M.installedVersion()
    local info = { version = version, prerelease = version:find("-", 1, true) ~= nil }
    if not M.isNewer(version, M.installedVersion()) then return info end

    local base = M.RELEASES_URL .. "/download/v" .. version .. "/"
    local text, terr = getText(base .. "version.txt", 256 * 1024)
    if not text then return nil, terr end
    local manifest = M.parseManifest(text)
    if not manifest or manifest.version ~= version then return nil, "bad version.txt" end
    local file, is_dev = M.pickAsset(manifest.files, M.hasDevFolder())
    if not file then return nil, "no package" end
    info.date, info.notes = manifest.date, manifest.notes
    info.asset, info.size, info.sha256 = file.name, file.size, file.sha256
    info.url = base .. file.name
    info.dev = is_dev or nil
    return info
end

---------------------------------------------------------------------------
-- Release notes: release text is in Markdown (GitHub)
---------------------------------------------------------------------------
-- Strips markup from a line: [text](url) -> text, **x**, __x__, `x`
local function mdInline(s)
    s = s:gsub("!%[([^%]]*)%]%b()", "%1"):gsub("%[([^%]]+)%]%b()", "%1")
    s = s:gsub("%*%*(.-)%*%*", "%1"):gsub("__(.-)__", "%1"):gsub("`([^`]*)`", "%1")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Blocks for displaying them: { kind = "heading" | "item" | "text", text, lead, sub }
--   "### Added"                  -> heading "Added"
--   "- **Home**: top bar…"       -> item, lead = "Home", text = "top bar…"
--   "  - detail"                 -> item with sub = true
--   other lines                  -> text (consecutive lines join into a paragraph)
function M.parseNotes(notes)
    local blocks, para = {}, nil
    local function flush()
        if para then table.insert(blocks, { kind = "text", text = mdInline(table.concat(para, " ")) }) end
        para = nil
    end
    for line in (tostring(notes or "") .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r", "")
        local heading = line:match("^%s*#+%s+(.+)$")
        local indent, item = line:match("^(%s*)[%-%*%+]%s+(.+)$")
        if heading then
            flush()
            table.insert(blocks, { kind = "heading", text = mdInline(heading) })
        elseif item and not line:match("^%s*[-*_][-*_][-*_]+%s*$") then
            flush()
            local lead, rest = item:match("^%*%*(.-)%*%*%s*[:.]?%s*(.*)$")
            table.insert(blocks, {
                kind = "item",
                lead = lead and mdInline(lead) or nil,
                text = mdInline(lead and rest or item),
                sub = #indent >= 2 or nil,
            })
        elseif line:match("^%s*$") or line:match("^%s*[-*_][-*_][-*_]+%s*$") then
            flush()
        else
            para = para or {}
            table.insert(para, line)
        end
    end
    flush()
    return blocks
end

-- First n items ("- …" lines), already stripped of markup
function M.notesSummary(notes, n)
    local out = {}
    for _i, b in ipairs(M.parseNotes(notes)) do
        if b.kind == "item" and not b.sub then
            local line = b.text
            if b.lead then line = b.text ~= "" and (b.lead .. ": " .. b.text) or b.lead end
            table.insert(out, line)
            if #out >= n then break end
        end
    end
    return out
end

-- Downloads the zip into cache/. on_progress(bytes, total) on each chunk.
function M.download(info, on_progress)
    local dir = DataStorage:getDataDir() .. "/cache"
    if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    local path = dir .. "/aire-update.zip"
    os.remove(path)
    local fh = io.open(path, "wb")
    if not fh then return nil, "cannot write " .. path end
    local hasher
    if type(info.sha256) == "string" and #info.sha256 == 64 then
        local ok_sha, sha2 = pcall(require, "ffi/sha2")
        if ok_sha and sha2 and sha2.sha256 then hasher = sha2.sha256() end
    end
    local got = 0
    local sink = function(chunk, err)
        if chunk then
            local ok_w, werr = fh:write(chunk)
            if not ok_w then return nil, werr or "write error" end
            if hasher then hasher(chunk) end
            got = got + #chunk
            if on_progress then pcall(on_progress, got, info.size) end
        else
            fh:close()
        end
        return 1, err
    end
    local ok, err = request(info.url, sink, 20, 300, "application/octet-stream")
    pcall(fh.close, fh)
    if not ok then
        os.remove(path)
        return nil, err
    end
    if info.size and info.size > 0 and lfs.attributes(path, "size") ~= info.size then
        os.remove(path)
        return nil, "size mismatch"
    end
    if hasher and info.sha256 then
        local digest = hasher()
        if type(digest) ~= "string" or digest:lower() ~= info.sha256:lower() then
            os.remove(path)
            return nil, "sha256 mismatch"
        end
    end
    return path
end

---------------------------------------------------------------------------
-- Installation
---------------------------------------------------------------------------
local function purge(dir)
    if lfs.attributes(dir, "mode") == "directory" then
        require("ffi/util").purgeDir(dir)
    end
end

local function extract(zip_path, dest)
    local Archiver = require("ffi/archiver")
    local reader = Archiver.Reader:new()
    if not reader:open(zip_path) then return nil, "cannot open zip" end
    lfs.mkdir(dest)
    local n = 0
    local err
    for entry in reader:iterate() do
        -- Only what is inside aire.koplugin/ and no weird paths
        local rel = entry.path:match("^aire%.koplugin/(.+)$")
        if rel and not rel:find("%.%.") and not rel:find("^/") then
            rel = rel:gsub("/$", "")
            if entry.mode == "directory" then
                lfs.mkdir(dest .. "/" .. rel)
            elseif entry.mode == "file" then
                if not reader:extractToPath(entry.path, dest .. "/" .. rel) then
                    err = "extract failed: " .. rel .. " " .. tostring(reader.err)
                    break
                end
                n = n + 1
            end
        end
    end
    reader:close()
    if err then return nil, err end
    if n == 0 then return nil, "empty zip" end
    return n
end

function M.install(zip_path, info)
    local parent = PLUGIN_DIR:match("^(.*)/[^/]+$") or "plugins"
    local new_dir = parent .. "/aire.koplugin.new"
    local old_dir = parent .. "/aire.koplugin.old"
    purge(new_dir)
    local n, err = extract(zip_path, new_dir)
    if not n then
        purge(new_dir)
        return nil, err
    end
    -- Verify it is complete and matches the expected version
    for _i, f in ipairs({ "_meta.lua", "main.lua" }) do
        if lfs.attributes(new_dir .. "/" .. f, "mode") ~= "file" then
            purge(new_dir)
            return nil, "missing " .. f
        end
    end
    local new_version = readVersion(new_dir)
    if info and info.version and new_version ~= info.version then
        purge(new_dir)
        return nil, "unexpected version " .. tostring(new_version)
    end
    -- Swap folders (if the second step fails, undo the first)
    purge(old_dir)
    local ok1, e1 = os.rename(PLUGIN_DIR, old_dir)
    if not ok1 then
        purge(new_dir)
        return nil, "rename current: " .. tostring(e1)
    end
    local ok2, e2 = os.rename(new_dir, PLUGIN_DIR)
    if not ok2 then
        os.rename(old_dir, PLUGIN_DIR)
        purge(new_dir)
        return nil, "rename new: " .. tostring(e2)
    end
    os.remove(zip_path)
    logger.dbg(TAG, "installed", new_version, "(" .. n .. " files)")
    return true
end

-- Leftovers from an update: previous version (.old, backup copy) and
-- a half-done install (.new). Deleted once the new version starts cleanly.
function M.cleanup()
    local parent = PLUGIN_DIR:match("^(.*)/[^/]+$") or "plugins"
    for _i, dir in ipairs({ parent .. "/aire.koplugin.old", parent .. "/aire.koplugin.new" }) do
        if lfs.attributes(dir, "mode") == "directory" then
            local ok, err = require("ffi/util").purgeDir(dir)
            if not ok then logger.warn(TAG, "no se pudo borrar", dir, err) end
        end
    end
end

function M.warn(...)
    logger.warn(TAG, ...)
end

return M
