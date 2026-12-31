--[[
    aire.koplugin/views/grid/actions.lua
    Filtro y orden, y lo que sale al mantener pulsado un libro, una serie o una
    colección (crear, renombrar, ordenar y eliminar colecciones).
    Lo carga views/grid/init.lua (G: lo que comparten los tres archivos).
    OJO: no usar "_" como variable de bucle (tapa a gettext).
--]]

return function(Aire, ctx, G)
    local BookList = require("ui/widget/booklist")
    local UIManager = require("ui/uimanager")
    local logger = require("logger")
    local _ = require("gettext")

    local config, saveConfig = ctx.config, ctx.saveConfig
    local P = G.P
    local LISTS, state = G.LISTS, G.state

    function Aire:setGridOption(key, id)
        if config[key] == id then return end
        config[key] = id
        saveConfig()
        state(self, self.view).page = 1
        self:refreshGridView()
    end

    function Aire:showGridFilterSortMenu(filters, sorts)
        -- Hoja común para elegir (ui/sheet.lua): la opción actual, rellena
        local groups = {}
        local function addGroup(heading, spec)
            local current = config[spec.key] or spec.default
            local items = {}
            for _i, item in ipairs(spec.list) do
                local id, key = item.id, spec.key
                table.insert(items, { text = item.label, short = item.short, active = (item.id == current),
                    callback = function() self:setGridOption(key, id) end })
            end
            -- Tres columnas (cuatro opciones: 2 + 2)
            table.insert(groups, { heading = heading, items = items,
                columns = #items == 4 and 2 or 3 })
        end
        if filters then addGroup(_("FILTER"), filters) end
        if sorts then
            addGroup(_("SORT BY"), sorts)
            local rev_key = sorts.key .. "_rev"
            local rev = config[rev_key] == true
            local extras = {
                { text = _("Reverse sorting"), active = rev,
                  callback = function() self:setGridOption(rev_key, not rev) end },
            }
            local mixed_key = sorts.mixed_key
            if mixed_key then
                local mixed = config[mixed_key] ~= false
                table.insert(extras, { text = _("Mix series"), active = mixed,
                    callback = function() self:setGridOption(mixed_key, not mixed) end })
            end
            table.insert(groups, { items = extras })
        end
        package.loaded.aire_sheet.showChoices{
            title = (filters and sorts) and _("Filter and sort") or (filters and _("Filter") or _("Sort by")),
            groups = groups,
        }
    end

    function Aire:onGridBookHold(book)
        local fm = self.ui
        local kind = self.view
        local L = state(self, kind)
        local path = book.path
        local reload = function()
            BookList.resetBookInfoCache(path)
            self:reloadGridView(kind)
        end
        local show = require("apps/filemanager/filemanager").aire_showBookSheetFor
        if show then
            local fc = fm.file_chooser
            local item = { path = path, is_file = true, text = path:match("([^/]+)$") }
            local ok, err = pcall(show, {
                owner = self,
                ui = fm,
                file = path,
                item = item,
                on_status = reload,
                on_refresh = reload,
                remove_btn = P[kind].remove and P[kind].remove(self, L, book) or nil,
                more = function()
                    if fc and fc._aire_orig_showFileDialog then
                        fc._aire_orig_showFileDialog(fc, item)
                    elseif fm.bookinfo then
                        fm.bookinfo:show(path)
                    end
                end,
            })
            if ok then return end
            logger.warn("Aire/Grid: error en la ficha del libro:", err)
        end
        if fm.bookinfo then fm.bookinfo:show(path) end
    end

    -------------------------------------------------------------------------
    -- Gestión de colecciones (crear, renombrar, eliminar, ordenar)
    -- Usa ReadCollection y el diálogo de nombre de KOReader; guarda con write().
    -------------------------------------------------------------------------
    local function RC() return require("readcollection") end

    local function editName(self, callback, old_name)
        local fmc = self.ui.collections
        if fmc and fmc.editCollectionName then
            fmc:editCollectionName(callback, old_name)
        end
    end

    function Aire:newCollection()
        editName(self, function(name)
            RC():addCollection(name)
            RC():write({ [name] = true })
            self:reloadGridView("collections")
        end)
    end

    function Aire:renameCollection(key)
        editName(self, function(name)
            RC():renameCollection(key, name)
            RC():write({ [name] = true })
            local L = state(self, "collections")
            if L.open == key then L.open = name end
            self:reloadGridView("collections")
        end, key)
    end

    function Aire:removeCollection(key, title)
        UIManager:show(require("ui/widget/confirmbox"):new{
            text = _("Delete the collection?") .. "\n\n" .. (title or key)
                .. "\n\n" .. _("Books are not deleted, only the collection."),
            ok_text = _("Delete"),
            ok_callback = function()
                RC():removeCollection(key)
                RC():write()
                local L = state(self, "collections")
                if L.open == key then L.open = nil end
                self:reloadGridView("collections")
            end,
        })
    end

    function Aire:sortCollections()
        local items = {}
        for _i, g in ipairs(state(self, "collections").groups or {}) do
            if not g.fake and not g.auto then table.insert(items, { text = g.title, name = g.key }) end
        end
        local sort_widget
        sort_widget = require("ui/widget/sortwidget"):new{
            title = _("Sort collections"),
            item_table = items,
            callback = function()
                RC():updateCollectionListOrder(sort_widget.item_table)
                RC():write({ [1] = true })
                config.coll_list_sort = "manual" -- para ver el orden que acabas de poner
                saveConfig()
                self:reloadGridView("collections")
            end,
        }
        UIManager:show(sort_widget)
    end

    -- Mantener una colección: la misma ficha que una serie (continuar, abrir,
    -- marcar todo) y debajo la gestión de colecciones
    function Aire:showCollectionOptions(group)
        if group.fake then return end
        local is_default = group.key == RC().default_collection_name -- Favoritos: no se renombra ni borra
        if group.auto then
            local auto_label = _("Automatic: books by this author")
            if type(group.key) == "string" then
                if group.key:sub(1, #LISTS.AUTO.GENRE) == LISTS.AUTO.GENRE then
                    auto_label = _("Automatic: books in this genre")
                elseif group.key:sub(1, #LISTS.AUTO.LANG) == LISTS.AUTO.LANG then
                    auto_label = _("Automatic: books in this language")
                end
            end
            return self:showGroupStatusSheet(group, {
                { { text = auto_label, enabled = false } },
                {
                    { text = _("New collection…"), callback = function() self:newCollection() end },
                    { text = _("Sort collections…"), callback = function() self:sortCollections() end },
                },
            })
        end
        self:showGroupStatusSheet(group, {
            {
                { text = _("Rename…"), enabled = not is_default,
                  callback = function() self:renameCollection(group.key) end },
                { text = _("Delete…"), enabled = not is_default,
                  callback = function() self:removeCollection(group.key, group.title) end },
            },
            {
                { text = _("New collection…"), callback = function() self:newCollection() end },
                { text = _("Sort collections…"), callback = function() self:sortCollections() end },
            },
        })
    end

    -- Mantener pulsada una serie o colección: ficha de grupo (booksheet.lua)
    function Aire:onGridGroupHold(group)
        if self.view == "collections" then return self:showCollectionOptions(group) end
        return self:showGroupStatusSheet(group)
    end

    function Aire:showGroupStatusSheet(group, extra_rows)
        if #group.books == 0 and not extra_rows then return end
        local fm = self.ui
        local kind = self.view
        local show = require("apps/filemanager/filemanager").aire_showSeriesSheet
        if not show then return end
        local items = {}
        for _i, b in ipairs(group.books) do
            table.insert(items, { path = b.path, text = b.title, _series_index = b.series_index })
        end
        local is_coll = kind == "collections"
        local ok, err = pcall(show, fm, { text = group.title, series_items = items }, {
            owner = self,
            open = function() self:openGridGroup(group.key) end,
            refresh = function()
                for _i, b in ipairs(group.books) do BookList.resetBookInfoCache(b.path) end
                self:reloadGridView(kind)
            end,
            open_text = is_coll and _("Open collection") or _("Open series"),
            all_done_text = is_coll and _("Mark entire collection as finished") or nil,
            all_reading_text = is_coll and _("Mark entire collection as reading") or nil,
            confirm_text = is_coll and _("Mark all books in collection \"%1\" as reading?") or nil,
            extra_rows = extra_rows,
        })
        if not ok then logger.warn("Aire/Grid: error en la ficha del grupo:", err) end
    end
end
