--[[
    aire.koplugin/styles/reader/dictionary.lua
    Ventana del diccionario y de Wikipedia (DictQuickLookup) como hoja. Se carga
    una vez desde main.lua, después de styles/ui/floating.lua (que la coloca abajo).

      - El alto se ajusta a la definición; como máximo, el de KOReader.
      - Sin los botones ◁◁ ▷▷: con varios resultados se cambia deslizando el dedo
        (KOReader ya lo hacía) y los puntos de Aire, junto a la palabra, dicen en
        cuál se está. En los aparatos sin pantalla táctil los botones se quedan.
      - "(consulta: …)" solo si la palabra encontrada no es la buscada.
    La ventana grande (ajuste de KOReader o artículo entero) no se toca.
--]]

local Device = require("device")
local DictQuickLookup = require("ui/widget/dictquicklookup")
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local AireUI = package.loaded.aire_ui
local AireScreen = package.loaded.aire_screen
local safeWrap = AireUI.safeWrap
local TAG = "Aire/Dictionary"

if DictQuickLookup._aire_compact_class then return end
DictQuickLookup._aire_compact_class = true

local ROW_MAX = 3 -- botones por fila al juntar las que se quedan con hueco

local function sameWord(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local Utf8Proc = require("ffi/utf8proc")
    local ok, la, lb = pcall(function() return Utf8Proc.lowercase(a), Utf8Proc.lowercase(b) end)
    if not ok then la, lb = a, b end
    return la == lb
end

safeWrap(DictQuickLookup, "addQueryWordToResult", function(orig, self, ...)
    if self._aire_compact and sameWord(self.word, self.lookupword) then return end
    return orig(self, ...)
end, TAG)

-- Quitar ◁◁ ▷▷ y juntar el botón que queda solo con la fila siguiente
safeWrap(DictQuickLookup, "buildButtonLayout", function(orig, self, ...)
    local rows = orig(self, ...)
    if not self._aire_compact or not Device:isTouchDevice() or type(rows) ~= "table" then return rows end
    local function visible(row) -- "Cerrar" se quita después (styles/ui/sheet_buttons.lua)
        local n = 0
        for _i, b in ipairs(row) do if b.id ~= "close" then n = n + 1 end end
        return n
    end
    local out, pending = {}, nil
    for _i, row in ipairs(rows) do
        local new, removed = {}, false
        for _j, b in ipairs(row) do
            if b.id == "prev_dict" or b.id == "next_dict" then
                removed = true
            else
                table.insert(new, b)
            end
        end
        if removed then for _j, b in ipairs(new) do b.width = nil end end
        if pending and visible(pending) + visible(new) <= ROW_MAX then
            for j, b in ipairs(pending) do table.insert(new, j, b) end
            for _j, b in ipairs(new) do b.width = nil end
        elseif pending then
            table.insert(out, pending)
        end
        pending = nil
        if removed and visible(new) == 1 then
            pending = new
        elseif #new > 0 then
            table.insert(out, new)
        end
    end
    if pending then table.insert(out, pending) end
    return out
end, TAG)

-- Alto que necesita la definición ya montada (nil: no se sabe o no cabe entera)
local function neededHeight(self)
    if self.is_html then
        local box = self.shw_widget and self.shw_widget.htmlbox_widget
        local h = box and box.getSinglePageHeight and box:getSinglePageHeight()
        return h and h > 0 and h + Size.padding.small or nil
    end
    if self.images and #self.images > 0 then return nil end
    local box = self.stw_widget and self.stw_widget.text_widget
    local lines = box and box.vertical_string_list and #box.vertical_string_list
    if not lines or lines < 1 or not self.definition_line_height then return nil end
    return lines * self.definition_line_height
end

safeWrap(DictQuickLookup, "_instantiateScrollWidget", function(orig, self, ...)
    if not self._aire_compact then return orig(self, ...) end
    self._aire_max_def_h = self._aire_max_def_h or self.definition_height
    self.definition_height = self._aire_max_def_h
    orig(self, ...)
    local ok, h = pcall(neededHeight, self)
    if not ok or not h then return end
    -- El HTML puede partirse en dos páginas justo con su alto medido (márgenes):
    -- línea a línea hasta que quepa en una
    while h < self._aire_max_def_h do
        if self.text_widget.free then self.text_widget:free() end
        self.definition_height = h
        orig(self, ...)
        local box = self.is_html and self.shw_widget and self.shw_widget.htmlbox_widget
        if not box or (box.page_count or 1) <= 1 then return end
        h = h + self.definition_line_height
    end
    if self.definition_height < self._aire_max_def_h then
        if self.text_widget.free then self.text_widget:free() end
        self.definition_height = self._aire_max_def_h
        orig(self, ...)
    end
end, TAG)

-- Al pasar a otro resultado: volver a medir y ajustar la ventana
safeWrap(DictQuickLookup, "update", function(orig, self, ...)
    -- (antes de orig: al pasar de texto a HTML, KOReader ya cambia la definición)
    local old_h = self._aire_compact and self.definition_widget and self.definition_widget:getSize().h
    orig(self, ...)
    if not old_h or not self.dict_frame then return end
    if self.text_widget and self.text_widget.free then self.text_widget:free() end
    self:_instantiateScrollWidget()
    self.definition_widget[1] = self.text_widget
    local new_h = self.definition_widget:getSize().h
    local vg = self.dict_frame[1]
    for _i, w in ipairs(vg) do
        if w[1] == self.definition_widget and w.dimen then w.dimen.h = new_h end
    end
    vg:resetLayout()
    self.height = self.height + new_h - old_h
    if new_h == old_h then return end
    local old = self.dict_frame.dimen and self.dict_frame.dimen:copy()
    -- Los dos guardan su tamaño al pintarse: sin esto no se recolocaba abajo y
    -- tocar fuera para cerrar miraba el marco anterior
    self.movable.dimen = nil
    if old then
        self.dict_frame.dimen.h = old.h + new_h - old_h
        self.dict_frame.dimen.y = old.y + old_h - new_h
    end
    UIManager:setDirty("all", function()
        local now = self.dict_frame.dimen
        return "ui", old and now and old:combine(now) or now
    end)
end, TAG)

-- KOReader solo mira la definición; con dos líneas quedaba muy poco sitio
safeWrap(DictQuickLookup, "onSwipe", function(orig, self, arg, ges)
    if self._aire_compact and self.results and #self.results > 1
            and self.dict_frame and self.dict_frame.dimen and ges.pos:intersectWith(self.dict_frame.dimen) then
        local direction = require("ui/bidi").flipDirectionIfMirroredUILayout(ges.direction)
        if direction == "west" then
            self:onChangeToNextDict()
            return true
        elseif direction == "east" then
            self:onChangeToPrevDict()
            return true
        end
    end
    return orig(self, arg, ges)
end, TAG)

-- "1 / 3" -> puntos (y nada con un solo resultado)
local function headerDots(self)
    local nb = self.displaynb_text
    if not nb or not self.dict_frame or not self.dict_frame[1] then return end
    for _i, block in ipairs(self.dict_frame[1]) do
        local group = type(block) == "table" and block[1]
        if type(group) == "table" and group[1] == self.lookup_word_text then
            for i = #group, 2, -1 do
                local frame = group[i]
                if type(frame) == "table" and frame[1] == nb then
                    local free_w = frame:getSize().w - frame.padding_right
                    if #self.results > 1 then
                        frame[1] = AireScreen.Pager:new{
                            height = group.dimen.h,
                            get_state = function() return self.dict_index, #self.results end,
                        }
                        free_w = free_w - (frame:getSize().w - frame.padding_right)
                    else
                        table.remove(group, i)
                    end
                    local word = self.lookup_word_text
                    word:setMaxWidth(word.max_width + free_w)
                    return
                end
            end
        end
    end
end

safeWrap(DictQuickLookup, "init", function(orig, self, ...)
    local large = self.is_wiki_fullpage or G_reader_settings:isTrue("dict_largewindow")
        or (DictQuickLookup.temp_large_window_request and DictQuickLookup.temp_large_window_request.is_large_window)
        or (self.results and self.results[1] and self.results[1].is_wiki_fullpage)
    self._aire_compact = not large or nil
    local res = { orig(self, ...) }
    if self._aire_compact then
        local ok, err = pcall(headerDots, self)
        if not ok then logger.warn("Aire/Dictionary: puntos:", err) end
    end
    return unpack(res)
end, TAG)

logger.dbg("Aire/Dictionary: aplicado desde el plugin")
