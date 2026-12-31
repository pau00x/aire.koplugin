--[[
    aire.koplugin/styles/filemanager/bookinfo/rows.lua
    Filas de todas las KeyValuePage: nombre en gris, valor en negro, líneas finas.
    Lo carga styles/filemanager/bookinfo/init.lua.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local KeyValuePage = require("ui/widget/keyvaluepage")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local SIDE = package.loaded.aire_screen.METRICS.SIDE -- margen lateral común (ui/screen.lua)
local AireUI = package.loaded.aire_ui
local P = package.loaded.aire_pages
local safeWrap = AireUI.safeWrap
local TAG = "Aire/BookInfo"

--===========================================================================
-- A) JERARQUÍA VISUAL EN TODAS LAS KEYVALUEPAGE
--===========================================================================
local KeyValueItem
if type(KeyValuePage._populateItems) == "function" then
    KeyValueItem = package.loaded.aire_ui.getUpValue(KeyValuePage._populateItems, "KeyValueItem")
end

do
    local function isBlank(v) return v == nil or v == "" or v == " " end

    if KeyValueItem and not KeyValueItem._clean_hierarchy_patched then
        KeyValueItem._clean_hierarchy_patched = true
        -- Filas sin valor: con acción son "abre otra página" (Estadísticas →
        -- Intervalo de tiempo…); sin acción, cabeceras de sección (Resumen de gestos…)
        -- Letra de las filas clave / valor de las listas (ui/screen.lua, LIST)
        local LIST = package.loaded.aire_screen.LIST
        safeWrap(KeyValueItem, "init", function(_orig, self)
            local blank = isBlank(self.value)
            local is_header = blank and not self.callback
            local is_nav = blank and self.callback ~= nil
            local explicit_bold = rawget(self, "key_bold")
            if not blank and explicit_bold == nil then
                self.key_bold = false
            end
            -- Clave y valor a LIST.VALUE (KOReader llegaba a 22 según el alto)
            self.font_size = LIST.VALUE
            self.value_font_name = "cfont"
            if self.key_bold ~= false then self.key_font_name = "tfont" end
            -- A METRICS.SIDE de los bordes (la página ya deja Size.padding.large)
            -- y el valor siempre a la derecha
            self.frame_padding = math.max(0, Screen:scaleBySize(SIDE) - Size.padding.large)
            if rawget(self, "value_align") == nil then self.value_align = "right" end
            -- Sin las sangrías ni los dos puntos con que KOReader imita una tabla,
            -- y los tiempos, fechas y números como en el resto de Aire
            local key, value = self.key, self.value
            self.key, self.value = package.loaded.aire_ui.prettyPair(key, value)
            _orig(self)
            self.key, self.value = key, value
            -- Estructura: FrameContainer > HorizontalGroup > LeftContainer > TextWidget
            local hg = self[1] and self[1][1]
            local left_c = hg and hg[1]
            local key_w = left_c and left_c[1]
            if type(key_w) ~= "table" or getmetatable(key_w) ~= TextWidget then return end
            if is_header then
                -- Cabecera: mayúsculas pequeñas en gris (como LECTURA / ARCHIVO)
                key_w.face = Font:getFace("cfont", LIST.META)
                key_w.bold = true
                key_w.fgcolor = Blitbuffer.COLOR_DARK_GRAY
                key_w.text = P.upper(key_w.text)
                key_w:free() -- vuelve a medir con la fuente nueva
            elseif is_nav then
                -- Abre otra página: título en negro y › a la derecha
                local d = Geom:new{ w = self.width - 2 * self.frame_padding, h = hg.dimen.h }
                if d and d.w and d.h then
                    local chevron = TextWidget:new{ text = "›", face = Font:getFace("cfont", LIST.TITLE),
                        fgcolor = Blitbuffer.COLOR_DARK_GRAY }
                    -- (abre otra página: en negrita, como en las demás listas)
                    key_w.fgcolor = Blitbuffer.COLOR_BLACK
                    key_w.bold = true
                    key_w:free()
                    key_w:setMaxWidth(math.max(10, d.w - chevron:getWidth() - Size.padding.default))
                    self[1][1] = package.loaded.aire_ui.sides(d.w, d.h, key_w, chevron)
                end
            elseif explicit_bold ~= true then
                -- Dato: etiqueta en gris oscuro; el valor se queda en negro
                key_w.fgcolor = Blitbuffer.COLOR_DARK_GRAY
            end
        end, TAG)
    else
        logger.warn("Aire/BookInfo: no se encontró KeyValueItem, solo se aplican las líneas finas")
    end

    -- Filas por página por defecto: las que caben con el alto común (LIST.ROW_H);
    -- si el usuario eligió otro número en KOReader, se usa el suyo
    KeyValuePage.getDefaultItemsPerPage = function()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        if sw > sh then sw, sh = sh, sw end
        local row_h = Screen:scaleBySize(package.loaded.aire_screen.LIST.ROW_H)
        return math.floor(sw / row_h) - 3, math.floor(sh / row_h) - 3
    end

    safeWrap(KeyValuePage, "_populateItems", function(orig_KeyValuePage_populateItems, self, ...)
        -- Un título de sección no se queda solo al final de la página: se pone
        -- una fila vacía delante y pasa a la siguiente (solo mientras se pinta)
        local kv, per = self.kv_pairs, self.items_per_page or 0
        local padded, source = {}, {}
        if per > 2 and not self.single_page then
            local function isHeader(entry)
                return type(entry) == "table" and isBlank(entry[2]) and not entry.callback and not isBlank(entry[1])
            end
            for i, entry in ipairs(kv) do
                -- Títulos seguidos (Información de almacenamiento y la unidad) van juntos
                local run = 0
                if isHeader(entry) and not isHeader(kv[i - 1]) then
                    while isHeader(kv[i + run]) do run = run + 1 end
                end
                local free = per - #padded % per
                if run > 0 and kv[i + run] and free < per and free <= run then
                    for _k = 1, free do table.insert(padded, { "", "" }) end
                end
                table.insert(padded, entry)
                source[#padded] = i
            end
        end
        local moved = #padded > #kv
        if moved then
            self.kv_pairs = padded
            self.pages = math.ceil(#padded / per)
        end
        -- (las hojas y ventanas estrechas reparten el valor como KOReader)
        local ok, err = pcall(orig_KeyValuePage_populateItems, self, ...)
        self.kv_pairs = kv
        if not ok then error(err, 0) end
        if moved then
            for _i, w in ipairs(self.main_content or {}) do
                if type(w) == "table" and w.kv_pairs_idx then w.kv_pairs_idx = source[w.kv_pairs_idx] or w.kv_pairs_idx end
            end
        end
        if self.main_content then
            for _, w in ipairs(self.main_content) do
                if type(w) == "table" and getmetatable(w) == LineWidget and w.dimen then
                    w.dimen.h = Size.line.thin
                    w.dimen.w = Screen:getWidth() - 2 * Screen:scaleBySize(SIDE) -- (centrada)
                    w.background = Blitbuffer.COLOR_LIGHT_GRAY
                end
            end
        end
    end, TAG)
end
