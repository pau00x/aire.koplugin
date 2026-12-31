--[[
    aire.koplugin/dev/pc/readme_shots.lua
    Screenshots for the README, with public-domain books. Run from PC
    with "scripts/pc.py readme" (dev/pc/autorun.lua) on a disposable copy
    of the library in English: no need to restore anything.
      dofile(...)(aire, config, dir, out, on_done)
        dir      folder with the .epub files
        out      screenshots folder
        on_done  on_done(error | nil)

    Current book = #1 of a series with more books (prefers Anne of Green
    Gables, then Sherlock Holmes), its series siblings unread (so
    "Next" is #2); of the rest, 2 reading, ~40 % finished
    (one every 17 days), one on hold, and the rest new. Stats are a
    real database with those readings: all screenshots match up.
--]]

return function(aire, config, dir, out, on_done)
    local Blitbuffer = require("ffi/blitbuffer")
    local BIM = require("bookinfomanager")
    local BookList = require("ui/widget/booklist")
    local DocSettings = require("docsettings")
    local ReadCollection = require("readcollection")
    local ReadHistory = require("readhistory")
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")

    local books = {}
    if lfs.attributes(dir, "mode") == "directory" then
        for name in lfs.dir(dir) do
            if name:lower():match("%.epub$") then table.insert(books, dir .. "/" .. name) end
        end
    end
    table.sort(books)
    if #books == 0 then return on_done("No hay libros .epub en " .. dir) end

    require("device"):getPowerDevice().getCapacity = function() return 80 end
    G_reader_settings:saveSetting("home_dir", dir)
    config.demo, config.demo_stats, config.demo_widgets = false, false, false
    config.home_widgets = nil -- those of a fresh install

    -- Readings for each book in the Stats database: every day
    -- of the last three weeks and almost every day before
    local function writeStats(plan_by_file, info)
        math.randomseed(7)
        local conn = require("lua-ljsqlite3/init").open(
            require("datastorage"):getSettingsDir() .. "/statistics.sqlite3")
        conn:exec("BEGIN; DELETE FROM page_stat_data; DELETE FROM book;")
        local add_book = conn:prepare([[INSERT INTO book (id, title, authors, notes, last_open, highlights, pages,
            series, language, md5, total_read_time, total_read_pages) VALUES (?, ?, ?, 0, ?, 0, ?, ?, 'en', ?, ?, ?)]])
        local add_page = conn:prepare("INSERT OR IGNORE INTO page_stat_data VALUES (?, ?, ?, ?, ?)")
        local id = 0
        for _i, f in ipairs(books) do
            local st = plan_by_file[f]
            if st then
                id = id + 1
                local days, weight = {}, 0
                for d = st.last + st.span - 1, st.last, -1 do
                    if d < 23 or d == st.last or math.random() < 0.85 then
                        local w = 0.3 + math.random() * 1.4
                        table.insert(days, { ago = d, w = w })
                        weight = weight + w
                    end
                end
                local total, page, read, done = math.floor(st.pages * st.pct + 0.5), 1, 0, 0
                for i, day in ipairs(days) do
                    done = done + day.w
                    local upto = i == #days and total or math.floor(total * done / weight)
                    -- Today, right now; other days, in one to three sessions
                    local t = os.date("*t", os.time() - day.ago * 86400)
                    local hours = ({ { 21 }, { 8, 22 }, { 14, 20 }, { 8, 15, 21 } })[math.random(4)]
                    if day.ago == 0 then hours = { 0 } end
                    local first, count = page, upto - page + 1
                    for k, hour in ipairs(hours) do
                        local stop = first - 1 + math.floor(count * k / #hours)
                        t.hour, t.min = hour, math.random(0, 25) + 10 * (id % 3)
                        local start = day.ago == 0 and os.time() - (count + 1) * 75 or os.time(t)
                        while page <= stop do
                            local secs = math.random(45, 100)
                            add_page:reset():bind(id, page, start, secs, st.pages):step()
                            start, read, page = start + secs, read + secs, page + 1
                        end
                    end
                end
                local b = info[f]
                add_book:reset():bind(id, b.title, b.author, st.time, st.pages,
                    b.series and (b.series .. " #" .. (b.idx or 1)) or "N/A", st.md5, read, total):step()
            end
        end
        conn:exec("COMMIT;")
        conn:close()
    end

    -- Statuses, history, and collections, using data read by CoverBrowser
    local current, current_series
    local function plan()
        local info = {}
        for _i, f in ipairs(books) do
            local okb, bi = pcall(BIM.getBookInfo, BIM, f, false)
            bi = okb and bi or {}
            info[f] = {
                title = bi.title or (f:match("([^/]+)$") or f),
                author = type(bi.authors) == "string" and (bi.authors:match("^([^\n]+)") or bi.authors) or "",
                series = type(bi.series) == "string" and bi.series ~= "" and bi.series or nil,
                idx = tonumber(bi.series_index),
            }
        end
        local series_count = {}
        for _i, f in ipairs(books) do
            local sr = info[f].series
            if sr then series_count[sr] = (series_count[sr] or 0) + 1 end
        end
        -- Candidates: #1 (or lowest number) of each series with 2+ books
        local best = {}
        for _i, f in ipairs(books) do
            local sr = info[f].series
            if sr and series_count[sr] >= 2 then
                if not best[sr] or (info[f].idx or 99) < (info[best[sr]].idx or 99) then best[sr] = f end
            end
        end
        for _i, want in ipairs({ "anne of green gables", "sherlock holmes" }) do
            for sr, f in pairs(best) do
                if not current and sr:lower() == want then current, current_series = f, sr end
            end
        end
        if not current then
            current_series, current = next(best)
        end
        current = current or books[1]
        local others = {}
        for _i, f in ipairs(books) do
            if f ~= current and not (current_series and info[f].series == current_series) then
                table.insert(others, f)
            end
        end
        local now = os.time()
        local n_done = math.max(2, math.floor(#others * 0.4))
        -- last = how many days ago it was last read; span = days it took
        local p = {}
        p[current] = { status = "reading", pct = 0.54, last = 0, span = 9 }
        for i, f in ipairs(others) do
            if i == 1 then
                p[f] = { status = "reading", pct = 0.31, last = 3, span = 11 }
            elseif i == 2 then
                p[f] = { status = "reading", pct = 0.78, last = 14, span = 12 }
            elseif i <= 2 + n_done then
                p[f] = { status = "complete", pct = 1, rating = (i % 2 == 0) and 5 or 4,
                    last = 26 + (i - 3) * 17, span = 17 }
            elseif i == 3 + n_done then
                p[f] = { status = "abandoned", pct = 0.12, last = 60, span = 3 }
            end
        end
        local hist_items = {}
        for idx, f in ipairs(books) do
            local st = p[f]
            if st then
                st.pages = 260 + (idx * 37) % 240
                st.time = now - st.last * 86400
                st.md5 = require("util").partialMD5(f)
                local ds = DocSettings:open(f)
                ds:saveSetting("doc_pages", st.pages)
                ds:saveSetting("percent_finished", st.pct)
                ds:saveSetting("partial_md5_checksum", st.md5)
                ds:saveSetting("summary", { status = st.status, rating = st.rating,
                    modified = os.date("%Y-%m-%d", st.time) })
                ds:flush()
                BookList.resetBookInfoCache(f)
                table.insert(hist_items, { f = f, t = st.time })
            end
        end
        writeStats(p, info)
        G_reader_settings:saveSetting("lastfile", current)
        ReadHistory.hist = {}
        for _i, h in ipairs(hist_items) do pcall(ReadHistory.addItem, ReadHistory, h.f, h.t, true) end
        -- Collections: Favorites (one book per author, up to 4), Gothic, and Adventure
        local coll, coll_settings = {}, {}
        local function addColl(name, files, order)
            if #files == 0 then return end
            coll[name] = {}
            for i, f in ipairs(files) do coll[name][f] = { file = f, order = i } end
            coll_settings[name] = { order = order }
        end
        local fav, seen_author, gothic, adv = {}, {}, {}, {}
        for _i, f in ipairs(books) do
            local a = info[f].author
            if #fav < 4 and a ~= "" and not seen_author[a] and f ~= current then
                seen_author[a] = true
                table.insert(fav, f)
            end
            local t = info[f].title:lower()
            if t:find("dracula") or t:find("frankenstein") or t:find("wuthering") then table.insert(gothic, f) end
            if t:find("treasure") or t:find("baskerville") or t:find("time machine") or t:find("moby") then table.insert(adv, f) end
        end
        addColl(ReadCollection.default_collection_name or "favorites", fav, 1)
        addColl("Gothic", gothic, 2)
        addColl("Adventure", adv, 3)
        ReadCollection.coll, ReadCollection.coll_settings = coll, coll_settings
        ReadCollection:write()
        if aire.closeGridViews then pcall(aire.closeGridViews, aire) end
        aire._gv = nil
    end

    local function shot(name)
        UIManager:forceRePaint()
        -- Grayscale, like the Kindle screen
        local bb = Blitbuffer.new(Screen.bb:getWidth(), Screen.bb:getHeight(), Blitbuffer.TYPE_BB8)
        bb:blitFrom(Screen.bb)
        bb:writePNG(out .. "/" .. name .. ".png")
        bb:free()
    end
    local function closeTop()
        local st = UIManager._window_stack
        local top = st[#st] and st[#st].widget
        if top and top ~= aire.ui then UIManager:close(top) end
    end
    local function reader() return require("apps/reader/readerui").instance end
    -- Day page: the cell with the most books in the Books view
    local function openDay()
        aire.ui.statistics:onShowCalendarView()
        local st, best = UIManager._window_stack, nil
        for _i, week in ipairs(st[#st].widget.weeks) do
            for _j, day in ipairs(week.calday_widgets) do
                if day.callback and (not best or #day.read_books >= #best.read_books) then best = day end
            end
        end
        best.callback()
    end
    local steps = {
        { run = function()
            for _i, f in ipairs(books) do BIM:extractBookInfo(f, { max_cover_w = 600, max_cover_h = 900 }) end
        end },
        -- Once book metadata is ready: statuses, history, and collections
        { run = function() plan() end, wait = 1 },
        { run = function() aire:invalidateWidgetData(); aire:showHome() end, wait = 2 },
        { run = function() shot("home") end },
        { run = function() aire:showGridView("library") end, wait = 2 },
        { run = function() shot("library") end },
        { run = function() aire:openGridGroup("Sherlock Holmes") end, wait = 2 },
        { run = function() shot("series") end },
        { run = function() aire:showGridView("collections") end, wait = 2 },
        { run = function() shot("collections") end },
        { run = function() aire:showGridView("history") end, wait = 2 },
        { run = function() shot("history") end },
        { run = function() aire:showStatsView() end, wait = 2 },
        { run = function() shot("stats") end },
        { run = function() aire:showCalendarView() end, wait = 2 },
        { run = function() shot("calendar") end },
        { run = function() if aire.closeStatsView then pcall(aire.closeStatsView, aire) end aire:showRecapView("month") end, wait = 2 },
        { run = function() shot("recap") end },
        { run = function() if aire.closeStatsView then pcall(aire.closeStatsView, aire) end aire:showGridView("library") end, wait = 1 },
        { run = function()
            local bi = aire.ui and aire.ui.bookinfo
            if bi and bi.show then bi:show(current) end
        end, wait = 2 },
        { run = function() shot("book-info"); closeTop() end, wait = 1 },
        { run = function()
            local show = require("apps/filemanager/filemanager").aire_showBookSheetFor
            if show then
                show{ owner = aire, ui = aire.ui, file = current,
                      item = { path = current, is_file = true, text = current:match("([^/]+)$") }, on_status = function() end }
            end
        end, wait = 2 },
        { run = function() shot("book-sheet"); closeTop() end, wait = 1 },
        { run = function() aire:showHome() end, wait = 1 },
        { run = function()
            local menu = aire.ui and aire.ui.menu
            if menu and menu.onShowMenu then menu:onShowMenu(1) end
        end, wait = 2 },
        { run = function() shot("menu"); closeTop() end, wait = 1 },
        { run = function() aire:showWidgetPicker("2:2") end, wait = 1 },
        { run = function() shot("widget-picker"); closeTop() end, wait = 1 },
        { run = openDay, wait = 1 },
        { run = function() shot("day"); closeTop(); closeTop() end, wait = 1 },
        { run = function() require("apps/reader/readerui"):showReader(current) end, wait = 4 },
        { run = function() reader():handleEvent(require("ui/event"):new("GotoPage", 51)) end, wait = 1 },
        { run = function()
            reader().config:onShowConfigMenu()
            reader().config.config_dialog:onShowConfigPanel(4)
        end, wait = 1 },
        { run = function() shot("reader-menu"); UIManager:close(reader().config.config_dialog) end, wait = 1 },
        { run = function() reader().toc:onShowToc() end, wait = 1 },
        { run = function() shot("contents"); closeTop() end, wait = 1 },
        { run = function() reader().thumbnail:onShowPageBrowser() end, wait = 5 },
        { run = function() shot("page-browser"); closeTop() end, wait = 1 },
    }
    local i = 0
    local function nextStep()
        i = i + 1
        local step = steps[i]
        if not step then return on_done() end
        local ok, err = xpcall(step.run, debug.traceback)
        if not ok then return on_done(string.format("Paso %d: %s", i, err)) end
        UIManager:scheduleIn(step.wait or 0.5, nextStep)
    end
    nextStep()
end
