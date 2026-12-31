--[[
    aire.koplugin/styles/ui/menulists.lua
    Listas de KOReader sin estilo propio en Aire (catálogos OPDS, nube, Calibre,
    marcadores de todos los libros, diccionarios, elegir carpeta, ajustes
    avanzados, resultados de buscar en el menú…): las mismas tarjetas que las
    demás listas (ui/list.lua), a pantalla completa y con "‹" para subir un
    nivel. Las que Aire viste aparte (Índice, Marcadores, Búsqueda, Colecciones,
    Atajos) se marcan con _aire_own_rows.
    Lo carga styles/ui/init.lua en su orden (recibe la tabla de styles/ui/base.lua).
--]]

local B = ...
local getUpValue = B.getUpValue
local Device = require("device")
local Menu = require("ui/widget/menu")
local logger = require("logger")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = Device.screen
local AireScreen = package.loaded.aire_screen
local safeWrap = package.loaded.aire_ui.safeWrap
local S = package.loaded.aire_ui.S
local TAG = "Aire/Lists"

if Menu._aire_lists_styled then return end
Menu._aire_lists_styled = true

local MenuItem = getUpValue(Menu.updateItems, "MenuItem")

-- Filas de Menu (las de portadas de CoverBrowser las viste covers.lua)
local function isPlainRow(child)
    return type(child) == "table" and child.entry and child._underline_container
        and child.do_cover_image == nil and child.do_filename_only == nil
end

local function styleRow(menu, child, item_w, item_h, pad_h)
    local Lst = package.loaded.aire_list
    local entry = child.entry
    local in_files = menu.genItemTableFromPath ~= nil
    local text = Menu.getMenuText(entry):gsub("\n", " ")
    -- Visor de comprimidos: carpetas sin la barra final y en negrita, como en el explorador
    local is_dir = not in_files and not entry.is_file and type(entry.path) == "string" and text:match("^(.+)/$")
    if is_dir then text = is_dir end
    if child.bidi_wrap_func then text = child.bidi_wrap_func(text) end
    if child.post_text and child.post_text ~= "" then text = text .. "  " .. child.post_text end
    -- Carpetas y lo que KOReader pone en negrita, en negrita
    local bold = child.bold == true or is_dir ~= nil and is_dir ~= false
    if in_files then bold = not (entry.is_file or entry.file) end
    local indent = math.min(S(48), entry.indent or 0)
    local value = child.mandatory_func and child.mandatory_func() or child.mandatory
    -- "Autor • Título" y "(3)" de KOReader: con el separador de Aire y sin paréntesis
    if not in_files then
        text = text:gsub(" • ", " · ")
        if type(value) == "string" then value = value:gsub("%((%d+)%)$", "%1") end
    end
    local card_w, card_h, gap = Lst.geometry(item_w, item_h, pad_h, { indent = indent })
    local card = Lst.card({
        title = text, bold = bold, dim = child.dim,
        -- (con filas de alto variable o altas, el texto ocupa las líneas que quepan)
        title_lines = (menu.items_max_lines or not menu.single_line) and "fill" or 1,
        left = entry._aire_icon and { icon = entry._aire_icon } or nil,
        right = value and tostring(value) ~= "" and { text = tostring(value) } or nil,
        state = menu.item_table.current == child.idx and "current" or nil,
        h = card_h,
    }, card_w)
    Lst.place(child, card, item_w, pad_h, { gap = gap, item_h = item_h, indent = indent })
    if menu.name ~= "filemanager" then child.onTapSelect = Lst.onTapFlash end
end

local function styleRows(menu)
    if menu._aire_own_rows or not menu.item_group or #menu.item_group == 0 then return end
    local any = false
    for _i, child in ipairs(menu.item_group) do
        if isPlainRow(child) and not child._aire_card then any = true end
    end
    if not any then return end
    package.loaded.aire_list.eachItem(menu, function(child, item_w, item_h, pad_h)
        if isPlainRow(child) and not child._aire_card then styleRow(menu, child, item_w, item_h, pad_h) end
    end, S(48))
end

-- Listas con sitio para el subtítulo y sin nada que poner: cuántos elementos
-- hay (en lugar de una línea vacía o de "Título (6)")
local function countSubtitle(menu)
    local tb = menu.title_bar
    if menu.genItemTableFromPath or not (tb and tb._aire_custom_bar and tb._aire_subtitle_w) then return end
    local n = menu.item_table and #menu.item_table or 0
    -- "Título (6)": el número pasa al subtítulo, delante de lo que ya hubiera
    local base, num = tostring(tb.title or ""):match("^(.-)%s*%((%d+)%)$")
    local counted = base and base ~= "" and tonumber(num) == n
    if counted then tb:setTitle(base, true) end
    if n == 0 or tb._aire_default_subtitle then return end
    if tb.subtitle and tb.subtitle ~= "" and not menu._aire_count_sub then
        -- (y las búsquedas: "11 elementos · Consulta: pantalla")
        local is_query = tb.subtitle:find(T(_("Query: %1"), ""), 1, true) == 1
        if counted or is_query then
            tb:setSubTitle(T(N_("%1 item", "%1 items", n), n) .. " · " .. tb.subtitle, true)
        end
        return
    end
    menu._aire_count_sub = true
    tb:setSubTitle(T(N_("%1 item", "%1 items", n), n), true)
end

-- (updatePageInfo se llama justo después de rellenar item_group)
safeWrap(Menu, "updatePageInfo", function(orig, self, ...)
    orig(self, ...)
    local ok, err = pcall(styleRows, self)
    if not ok then logger.warn("Aire/Lists: error en las filas:", err) end
    local ok_s, err_s = pcall(countSubtitle, self)
    if not ok_s then logger.warn("Aire/Lists: subtítulo:", err_s) end
    -- "‹" ya sube un nivel (styles/ui/titlebar.lua): sin la flecha de abajo
    if self.page_return_arrow and self.title_bar and self.title_bar._aire_custom_bar then
        self.page_return_arrow:hide()
    end
end, TAG)

-- Filas por página: las que quepan con el alto cómodo de las listas, si ni la
-- lista ni el usuario (Elementos por página) piden otra cosa
safeWrap(Menu, "_recalculateDimen", function(orig, self, ...)
    if self._aire_own_rows or self.items_per_page or self.name == "filemanager"
            or G_reader_settings:has("items_per_page") then
        return orig(self, ...)
    end
    local top = self.title_bar and not self.no_title and self.title_bar:getHeight() or 0
    local avail = self.inner_dimen.h - top - S(AireScreen.METRICS.DOTS_H)
    self.items_per_page = math.max(3, math.floor(avail / S(AireScreen.LIST.MENU_ROW_H)))
    local ok, err = pcall(orig, self, ...)
    self.items_per_page = nil
    if not ok then error(err, 0) end
end, TAG)

-- Listas flotantes casi del tamaño de la pantalla (Buscar en el menú, Ajustes
-- avanzados): a pantalla completa, como las demás
safeWrap(Menu, "init", function(orig, self, ...)
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    if self.is_popout and (self.width or sw) >= 0.85 * sw and (self.height or sh) >= 0.85 * sh then
        self.is_popout = false
        self.is_borderless = true
        self.covers_fullscreen = true
        self.width, self.height = nil, nil
    end
    return orig(self, ...)
end, TAG)

if MenuItem then
    -- El elemento con el foco solo se subraya en filas sin tarjeta
    safeWrap(MenuItem, "onFocus", function(orig, self, ...)
        if self._aire_card then return true end
        return orig(self, ...)
    end, TAG)
end

--===========================================================================
-- Elegir carpeta o archivo (PathChooser): lista sencilla, sin portadas; tocar
-- "Usar esta carpeta" o un archivo ya lo elige (KOReader pide mantener pulsado)
--===========================================================================
local ok_pc, PathChooser = pcall(require, "ui/widget/pathchooser")
if ok_pc and type(PathChooser) == "table" then
    local plain_recalculate, plain_update = Menu._recalculateDimen, Menu.updateItems
    -- (como FileChooser:updateItems, que CoverBrowser cambia por la de portadas)
    local function updateItems(self, select_number, ...)
        plain_update(self, select_number, ...)
        self.path_items[self.path] = (self.page - 1) * self.perpage + (select_number or 1)
    end
    safeWrap(PathChooser, "init", function(orig, self, ...)
        if self.title == true then
            self.title = (self.select_directory and not self.select_file) and _("Choose a folder")
                or (self.select_file and not self.select_directory) and _("Choose a file")
                or _("Choose a file or folder")
        end
        self._recalculateDimen, self.updateItems = plain_recalculate, updateItems
        self.single_line = true
        return orig(self, ...)
    end, TAG)
    safeWrap(PathChooser, "genItemTable", function(orig, self, ...)
        local items = orig(self, ...)
        for _i, item in ipairs(items) do
            local path = item.path or ""
            item.text = type(item.text) == "string" and item.text:gsub("/$", "") or item.text
            -- (sin la estrella de "nuevo" ni los iconos de texto de KOReader)
            local mandatory = item.mandatory
            if type(mandatory) == "string" then
                item.mandatory = mandatory:gsub("[\226\238\239][\128-\191][\128-\191]", ""):gsub("^%s+", ""):gsub("%s+$", "")
            end
            if path:sub(-2) == "/." then
                item.text, item.bold, item._aire_icon = _("Use this folder"), true, "aire.check"
            elseif item.is_go_up then
                item.text, item._aire_icon = _("Up one folder"), "aire.chevron.up"
            elseif not (item.is_file or item.file) then
                item._aire_icon = "aire.folder"
                item.mandatory = nil
            end
        end
        return items
    end, TAG)
    safeWrap(PathChooser, "onMenuSelect", function(orig, self, item, ...)
        local path = item.path or ""
        if (path:sub(-2) == "/." and self.select_directory) or (item.is_file and self.select_file) then
            return self:onMenuHold(item)
        end
        return orig(self, item, ...)
    end, TAG)
    PathChooser.onCloseWidget = Menu.onCloseWidget
end

--===========================================================================
-- Marcadores de todos los libros (BookmarkBrowser): filas del alto cómodo si el
-- usuario no ha pedido otro número, y "Marcadores" como título (el recuento,
-- debajo, salvo que haya un filtro puesto)
--===========================================================================
local ok_bb, BookmarkBrowser = pcall(require, "ui/widget/bookmarkbrowser")
if ok_bb and type(BookmarkBrowser) == "table" and type(BookmarkBrowser.updateBookmarkList) == "function" then
    safeWrap(BookmarkBrowser, "updateBookmarkList", function(orig, self, ...)
        local list = self.bm_list
        if not list then return orig(self, ...) end
        local switch = list.switchItemTable
        rawset(list, "switchItemTable", function(menu, title, items, num, mark, subtitle, ...)
            if title and title ~= "" then
                title = title:gsub(":(%d)", ": %1"):gsub(" • ", " · ")
                if not subtitle or subtitle == "" then subtitle = title else subtitle = title .. " · " .. subtitle end
                title = _("Bookmarks")
            end
            return switch(menu, title, items, num, mark, subtitle, ...)
        end)
        local res = { pcall(orig, self, ...) }
        rawset(list, "switchItemTable", nil)
        if not res[1] then error(res[2], 0) end
        return unpack(res, 2)
    end, TAG)
    safeWrap(BookmarkBrowser, "show", function(orig, self, ...)
        if G_reader_settings:has("bookmarks_items_per_page") or G_reader_settings:has("items_per_page") then
            return orig(self, ...)
        end
        return package.loaded.aire_ui.withTemporaryNew(Menu, function(base_new, cls, o)
            o.items_per_page = nil
            return base_new(cls, o)
        end, orig, self, ...)
    end, TAG)
end
