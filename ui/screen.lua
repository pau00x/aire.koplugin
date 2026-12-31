--[[
    aire.koplugin/ui/screen.lua
    Estructura común de las pantallas completas de Aire (vistas propias,
    ui/pages.lua y pantallas de KOReader restiladas):

      METRICS    márgenes y espacios base (en píxeles sin escalar; S() al usarlos)
      SHEET      medidas de las hojas inferiores y submenús (sheetWidth, sheetInnerWidth)
      LIST       medidas de las listas de contenido en tarjetas (ui/list.lua)
      Pager      paginación por puntos (● activo alargado), por grupos si hay muchas
      statusBar  barra de estado (hora, indicadores, energía); los datos los
                 da views/topbar.lua con setStatusSource
      header     fila del título: "‹ Título" (subpágina) o "Título" (sección),
                 con icono de menú opcional a la derecha
      subtitle   fila del subtítulo (texto gris, alto mínimo común)

    Se carga una vez desde main.lua en package.loaded.aire_screen, antes de
    ui/pages.lua y de styles/.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen
local AireUI = package.loaded.aire_ui

local M = {}

-- stylua: ignore start
M.METRICS = {
    SIDE               = 16, -- margen lateral de todo el contenido
    TOP_PAD            = 10, -- encima de la barra de estado
    TOP_GAP_BELOW      = 12, -- debajo de la cabecera (modo Explorador)
    HEADER_GAP         = 12, -- entre la barra de estado y el título
    DOCK_GAP_ABOVE     = 6,  -- entre el contenido (o los puntos) y el dock
    DOCK_MARGIN_BOTTOM = 12, -- debajo del dock
    DOTS_H             = 26, -- alto de la fila de puntos de página
    DOTS_GAP           = 6,  -- entre el contenido y los puntos de página
    DOTS_BOTTOM        = 6,  -- debajo de los puntos: hasta el dock (es DOCK_GAP_ABOVE)
                             -- o, sin dock, hasta el borde inferior
    TITLE_PAD_V        = 3,  -- encima y debajo de la fila del título
    ICON               = 24, -- iconos de la cabecera (‹, menú)
    SUB_GAP            = 2,  -- entre el título y el subtítulo
    SUB_MIN_H          = 28, -- alto mínimo de la fila del subtítulo
    CONTENT_GAP        = 12, -- entre la cabecera (o el subtítulo) y el contenido
}

-- Hojas inferiores y submenús (styles/ui/sheet_*.lua, hojas propias de Aire,
-- menú superior y del lector): única fuente de sus medidas
M.SHEET = {
    MARGIN          = 6,  -- hueco con los bordes de la pantalla
    RADIUS          = 14, -- esquinas de la hoja
    PAD             = 14, -- relleno interior
    BTN_H           = 44, -- alto de los botones
    BTN_RADIUS      = 10, -- esquinas de los botones
    BTN_GAP         = 8,  -- hueco entre botones
    BTN_FONT        = 16, -- letra de los botones (si no piden otra)
    MENU_SIDE_INSET = 14, -- margen lateral del menú superior (= PAD)
    -- Contenido (ui/sheet.lua: title, section, row, buttons, choices)
    ROW_H           = 44, -- alto de las filas (= BTN_H: misma zona táctil)
    TITLE_FONT      = 15, -- título de la hoja (negrita)
    SUB_FONT        = 13, -- subtítulo de la hoja (gris; como el de las pantallas completas)
    SUB_GAP         = 2,  -- entre el título y el subtítulo (y entre líneas del subtítulo)
    ROW_FONT        = 15, -- texto de las filas
    BODY_FONT       = 15, -- texto del contenido (avisos, sinopsis, diccionario, lo que se escribe)
    LABEL_FONT      = 11, -- etiqueta de sección (negrita, mayúsculas, gris)
    ICON            = 22, -- icono, casilla o círculo de una fila
    TITLE_GAP       = 12, -- debajo del título
    LABEL_GAP       = 8,  -- debajo de una etiqueta de sección
    GROUP_GAP       = 12, -- entre grupos (y a cada lado de un separador)
}

-- Listas de contenido en tarjetas (ui/list.lua)
M.LIST = {
    CARD_RADIUS = 10,  -- esquinas de las tarjetas
    CARD_GAP    = 8,   -- hueco entre tarjetas
    CARD_MIN_W  = 120, -- ancho mínimo de una tarjeta
    CARD_PAD    = 12,  -- relleno interior de la tarjeta
    TITLE       = 15,  -- título (negrita si abre otra lista o es el actual)
    SUB         = 13,  -- subtítulo (gris)
    VALUE       = 13,  -- valor a la derecha (página, recuento…)
    META        = 11,  -- etiqueta de arriba (negrita, mayúsculas, gris)
    META_GAP    = 4,   -- entre la etiqueta y el texto
    ICON        = 22,  -- icono o casilla a la izquierda / derecha
    ICON_GAP    = 10,  -- entre el icono y el texto
    ROW_H       = 40,  -- alto de las filas clave / valor (ui/list.lua: row)
    MENU_ROW_H  = 52,  -- alto cómodo de una fila con tarjeta (44 + CARD_GAP)
}

local PAGER = {
    MAX_DOTS      = 9,  -- con más páginas, por grupos (ver Pager:_marks)
    DOT_SIZE      = 7,  -- diámetro de los puntos / alto de la raya
    ACTIVE_PILL_W = 28, -- largo de la raya de la página actual
    DOT_GAP       = 9,  -- separación entre puntos
}
-- stylua: ignore end
M.PAGER = PAGER

--===========================================================================
-- Pager: página actual en raya negra; las demás, puntos con borde fino.
--   get_state = function() -> cur, total   (o los campos page / pages)
--   height    alto de la fila (por defecto METRICS.DOTS_H)
--   width     opcional: ancho fijo; los puntos se centran dentro
--   max_dots  opcional: cuántas páginas caben sin agrupar
-- Con más páginas (elegido por el usuario: nunca números) se ve solo el grupo
-- de la página actual, y una raya hueca en cada lado donde hay más páginas.
--===========================================================================
local Pager = WidgetContainer:extend{
    get_state = nil,
    page = 1,
    pages = 1,
    height = nil,
    width = nil,
    max_dots = nil,
}
M.Pager = Pager

function Pager:init()
    self.height = self.height or Screen:scaleBySize(M.METRICS.DOTS_H)
    self.max_dots = self.max_dots or PAGER.MAX_DOTS
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width or 0, h = self.height }
end

function Pager:_state()
    local cur, total = self.page, self.pages
    if self.get_state then cur, total = self.get_state() end
    total = tonumber(total) or 1
    cur = math.max(1, math.min(total, tonumber(cur) or 1))
    return cur, total
end

-- Piezas de izquierda a derecha: "page" (la actual), "dot" y "more" (raya hueca)
function Pager:_marks(cur, total)
    local first, last = 1, total
    if total > self.max_dots then
        local edge = math.max(2, self.max_dots - 1)   -- primer y último grupo
        local middle = math.max(1, self.max_dots - 3) -- los demás llevan dos rayas huecas
        if cur <= edge then
            last = edge
        elseif cur > total - edge then
            first = total - edge + 1
        else
            first = edge + 1 + math.floor((cur - edge - 1) / middle) * middle
            last = math.min(total - 1, first + middle - 1)
        end
    end
    local marks = {}
    if first > 1 then table.insert(marks, "more") end
    for i = first, last do table.insert(marks, i == cur and "page" or "dot") end
    if last < total then table.insert(marks, "more") end
    return marks
end

local function markWidth(mark)
    local d = Screen:scaleBySize(PAGER.DOT_SIZE)
    return mark == "dot" and d or math.max(d, Screen:scaleBySize(PAGER.ACTIVE_PILL_W))
end

-- Ancho de lo que se dibuja
function Pager:_contentWidth(cur, total)
    if total <= 1 then return 0 end
    local w = 0
    for i, mark in ipairs(self:_marks(cur, total)) do
        w = w + markWidth(mark) + (i > 1 and Screen:scaleBySize(PAGER.DOT_GAP) or 0)
    end
    return w
end

function Pager:getSize()
    local cur, total = self:_state()
    self.dimen.w = self.width or self:_contentWidth(cur, total)
    self.dimen.h = self.height
    return self.dimen
end

function Pager:paintTo(bb, x, y)
    local cur, total = self:_state()
    local content_w = self:_contentWidth(cur, total)
    self.dimen.x, self.dimen.y = x, y
    self.dimen.w = self.width or content_w
    self.dimen.h = self.height
    if total <= 1 then return end
    local h = self.height
    local x0 = x + math.floor((self.dimen.w - content_w) / 2)

    local d = Screen:scaleBySize(PAGER.DOT_SIZE)
    local r = math.floor(d / 2)
    local t = Size.border.thin
    local px = x0
    local iy = y + math.floor(h / 2) - r
    for _i, mark in ipairs(self:_marks(cur, total)) do
        local w = markWidth(mark)
        bb:paintRoundedRect(px, iy, w, d, Blitbuffer.COLOR_BLACK, r)
        if mark ~= "page" then
            bb:paintRoundedRect(px + t, iy + t, w - 2 * t, d - 2 * t, Blitbuffer.COLOR_WHITE, math.max(0, r - t))
        end
        px = px + w + Screen:scaleBySize(PAGER.DOT_GAP)
    end
end

-- Ancho exterior de cualquier hoja (pantalla menos MARGIN a cada lado) y
-- ancho útil dentro de ella (sin relleno ni borde)
function M.sheetWidth()
    return Screen:getWidth() - 2 * Screen:scaleBySize(M.SHEET.MARGIN)
end
function M.sheetInnerWidth()
    return M.sheetWidth() - 2 * Screen:scaleBySize(M.SHEET.PAD) - 2 * Size.border.thin
end

-- Hueco bajo las hojas: su margen. En el lector también pisan la barra de
-- estado de abajo (elegido así), así que no se deja su alto
function M.sheetBottom()
    return Screen:scaleBySize(M.SHEET.MARGIN)
end

-- Pie con los puntos: con dock, los puntos tal cual (el hueco hasta el dock
-- ya va en dockReserve); sin dock, con el mismo hueco hasta el borde inferior
function M.pagerFooter(pager, has_dock)
    if has_dock then return pager end
    return VerticalGroup:new{
        align = "center",
        pager,
        VerticalSpan:new{ width = AireUI.S(M.METRICS.DOTS_BOTTOM) },
    }
end

--===========================================================================
-- Barra de estado: hora a la izquierda; indicadores (iconos propios) y botón
-- de energía (con punto de actualización opcional) a la derecha. Tocar la
-- zona de la izquierda o deslizar hacia abajo abre el menú superior.
--   setStatusSource{ clock = fn, data = fn, power = fn, menu = fn }
--   statusBar(w, { hide_clock = bool }) -> widget, parts
--     parts.clock / parts.status / parts.group (widgets vivos)
--     parts.update()  vuelve a leer la hora, los indicadores y el aviso
--===========================================================================
local status_src = {}
function M.setStatusSource(src) status_src = src or {} end

local function emptyGeom() return Geom:new{ x = 0, y = 0, w = 0, h = 0 } end
local function call(fn) if fn then return fn() end end

-- Píldora horizontal de batería dibujada en Blitbuffer: contorno fino redondeado
-- (acorde al resto de iconos de Aire), porcentaje centrado dentro, relleno
-- proporcional invertido (estilo iOS) y rayo a la derecha al cargar.
local BatteryGlyph = WidgetContainer:extend{
    level = 0,
    charging = false,
    height = nil,
}

function BatteryGlyph:init()
    local S, face = AireUI.S, AireUI.face
    local bh = self.height or S(14)
    local thin = math.max(1, Size.border.thin)
    self._body_h = bh
    self._body_w = math.max(S(24), math.floor(bh * 1.85 + 0.5))
    self._nub_gap = thin
    self._nub_w = math.max(1, math.floor(S(1.2) + 0.5))
    self._nub_h = math.max(3, math.floor(bh * 0.4 + 0.5))
    local pct = math.max(0, math.min(100, math.floor((tonumber(self.level) or 0) + 0.5)))
    self._pct = pct
    local unit = math.max(1, S(1))
    local font_pt = math.max(10, math.floor((bh / unit) * 0.90 + 0.5))
    if pct >= 100 then font_pt = math.max(9, font_pt - 2) end
    self._label = TextWidget:new{
        text = tostring(pct),
        face = face(false, font_pt),
        fgcolor = Blitbuffer.COLOR_BLACK,
        padding = 0,
    }
    local total_w = self._body_w + self._nub_gap + self._nub_w
    if self.charging then
        local bolt_h = math.max(S(8), math.floor(bh * 0.8 + 0.5))
        local bolt_w = math.max(S(6), math.floor(bolt_h * 0.75 + 0.5))
        self._bolt_gap = math.max(1, S(2))
        self._bolt = IconWidget:new{ icon = "aire.status.bolt", width = bolt_w, height = bolt_h, alpha = true }
        total_w = total_w + self._bolt_gap + bolt_w
    end
    self.dimen = Geom:new{ x = 0, y = 0, w = total_w, h = bh }
end

function BatteryGlyph:getSize()
    return self.dimen
end

function BatteryGlyph:paintTo(bb, x, y)
    local S = AireUI.S
    self.dimen.x, self.dimen.y = x, y
    local bw, bh = self._body_w, self._body_h
    local r = math.max(2, math.floor(bh * 0.25 + 0.5))
    -- Mismo grosor fino que las tarjetas, el botón de energía y los iconos de Aire
    local t = math.max(1, Size.border.thin)
    local pad = t + math.max(2, math.floor(S(1.2) + 0.5))
    local max_fw = math.max(0, bw - 2 * pad)
    local fh = math.max(2, bh - 2 * pad)
    local inner_r = math.max(1, math.min(math.floor(fh / 2), r - pad + 1))

    -- Cuerpo fino redondeado + interior blanco + relleno proporcional en gris claro
    bb:paintRoundedRect(x, y, bw, bh, Blitbuffer.COLOR_BLACK, r)
    bb:paintRoundedRect(x + t, y + t, bw - 2 * t, bh - 2 * t, Blitbuffer.COLOR_WHITE, math.max(0, r - t))
    if self._pct > 0 and max_fw > 0 then
        local fw = math.max(math.min(max_fw, inner_r * 2 + 1), math.floor(max_fw * self._pct / 100 + 0.5))
        bb:paintRoundedRect(x + pad, y + pad, fw, fh, Blitbuffer.COLOR_GRAY_B, math.min(inner_r, math.floor(fw / 2)))
    end
    -- Número siempre en negro puro, centrado ópticamente por altura de cifras
    if self._label then
        local ls = self._label:getSize()
        local bl = self._label.getBaseline and self._label:getBaseline()
        local ty = bl and (y + math.floor(bh / 2 - bl * 0.665 + 0.5)) or (y + math.floor((bh - ls.h) / 2))
        self._label:paintTo(bb, x + math.floor((bw - ls.w) / 2), ty)
    end
    -- Borne derecho
    local ny = y + math.floor((bh - self._nub_h) / 2)
    bb:paintRoundedRect(x + bw + self._nub_gap, ny, self._nub_w, self._nub_h,
        Blitbuffer.COLOR_BLACK, math.max(1, math.floor(self._nub_w / 2)))
    -- Rayo junto al borne mientras carga (sin tapar el número)
    if self._bolt then
        local bs = self._bolt:getSize()
        local bx = x + bw + self._nub_gap + self._nub_w + (self._bolt_gap or 0)
        self._bolt:paintTo(bb, bx, y + math.floor((bh - bs.h) / 2))
    end
end

function BatteryGlyph:free()
    if self._label then
        self._label:free()
        self._label = nil
    end
    if self._bolt then
        self._bolt:free()
        self._bolt = nil
    end
end
M.BatteryGlyph = BatteryGlyph

-- Intensidad de señal Wi-Fi (0..100) sin bloquear ni lanzar escaneos:
-- /proc/net/wireless → Kindle LIPC → wpa_supplicant / respaldo 100.
local function wifiSignalQuality()
    local NetworkMgr = require("ui/network/manager")
    if not NetworkMgr:isConnected() then return 0 end
    local f = io.open("/proc/net/wireless", "r")
    if f then
        local content = f:read("*a")
        f:close()
        if content then
            for line in content:gmatch("[^\n]+") do
                local link, level = line:match("^%s*[%w%-]+:%s+%x+%s+(%-?%d+)%.?%s+(%-?%d+)%.?")
                if link and level then
                    local lvl = tonumber(level)
                    local lnk = tonumber(link)
                    if lvl and lvl < 0 then
                        return math.max(1, math.min(100, math.floor((lvl + 90) * 2 + 0.5)))
                    elseif lnk and lnk > 0 then
                        return math.max(1, math.min(100, math.floor(lnk * 100 / 70 + 0.5)))
                    end
                end
            end
        end
    end
    local ok_l, lipc = pcall(require, "liblipclua")
    if ok_l and lipc then
        local ok_h, h = pcall(lipc.init, "com.github.koreader.aire")
        if ok_h and h then
            local ok_s, s = pcall(h.get_string_property, h, "com.lab126.wifid", "signalStrength")
            pcall(h.close, h)
            if ok_s and type(s) == "string" then
                local cur, tot = s:match("(%d+)%s*/%s*(%d+)")
                cur, tot = tonumber(cur), tonumber(tot)
                if cur and tot and tot > 0 then
                    return math.max(0, math.min(100, math.floor(cur * 100 / tot + 0.5)))
                end
            end
        end
    end
    if NetworkMgr.getCurrentNetwork then
        local ok_n, nw = pcall(NetworkMgr.getCurrentNetwork, NetworkMgr)
        if ok_n and type(nw) == "table" and tonumber(nw.signal_quality) then
            return math.max(0, math.min(100, tonumber(nw.signal_quality)))
        end
    end
    return 100
end

function M.wifiStatusIcon()
    local q = wifiSignalQuality()
    if q <= 0 then
        return "aire.status.wifi.0"
    elseif q <= 35 then
        return "aire.status.wifi.33"
    elseif q <= 70 then
        return "aire.status.wifi.66"
    end
    return "aire.status.wifi.100"
end

-- Envoltorio del botón de energía que pinta un punto negro discreto (con halo
-- blanco) en la esquina superior derecha cuando hay actualización disponible.
local PowerBadge = WidgetContainer:extend{
    show_dot = false,
}

function PowerBadge:getSize()
    return self[1] and self[1]:getSize() or emptyGeom()
end

function PowerBadge:paintTo(bb, x, y)
    local child = self[1]
    if not child then return end
    child:paintTo(bb, x, y)
    local sz = child:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = sz.w, h = sz.h }
    if self.show_dot then
        local S = AireUI.S
        local d = math.max(6, S(7))
        local halo = math.max(2, S(2))
        local od = d + 2 * halo
        local cx = x + sz.w - math.floor(d / 2) + S(1)
        local cy = y + math.floor(d / 2) - S(1)
        bb:paintRoundedRect(cx - math.floor(od / 2), cy - math.floor(od / 2), od, od,
            Blitbuffer.COLOR_WHITE, math.floor(od / 2))
        bb:paintRoundedRect(cx - math.floor(d / 2), cy - math.floor(d / 2), d, d,
            Blitbuffer.COLOR_BLACK, math.floor(d / 2))
    end
end

-- Grupo de indicadores de estado (iconos vectoriales + texto limpio sin puntos).
-- Solo reconstruye los hijos cuando cambia la firma de los datos.
local StatusCluster = WidgetContainer:extend{}

local function statusSignature(items)
    if type(items) ~= "table" or #items == 0 then return "" end
    local parts = {}
    for _i, it in ipairs(items) do
        if it.kind == "battery" then
            table.insert(parts, "b:" .. tostring(it.level) .. ":" .. (it.charging and "1" or "0") .. ":" .. tostring(it.text or ""))
        else
            table.insert(parts, tostring(it.kind) .. ":" .. tostring(it.icon or "") .. ":" .. tostring(it.text or ""))
        end
    end
    return table.concat(parts, "|")
end

function StatusCluster:init()
    self._sig = nil
    self:setData(self.initial_data)
    self.initial_data = nil
end

function StatusCluster:setData(data)
    local items = type(data) == "table" and data.items or nil
    local sig = statusSignature(items)
    if sig == self._sig then return false end
    self._sig = sig
    if self[1] then self[1]:free() end
    local S, face = AireUI.S, AireUI.face
    local row = HorizontalGroup:new{ align = "center" }
    local icon_sz = S(16)
    local item_gap = S(11)
    if type(items) == "table" then
        for i, it in ipairs(items) do
            if i > 1 then
                table.insert(row, HorizontalSpan:new{ width = item_gap })
            end
            if it.kind == "icon" then
                table.insert(row, IconWidget:new{ icon = it.icon, width = icon_sz, height = icon_sz, alpha = true })
            elseif it.kind == "icon_text" then
                table.insert(row, HorizontalGroup:new{
                    align = "center",
                    IconWidget:new{ icon = it.icon, width = icon_sz, height = icon_sz, alpha = true },
                    HorizontalSpan:new{ width = S(4) },
                    TextWidget:new{ text = it.text or "", face = face(false, 13), fgcolor = Blitbuffer.COLOR_BLACK, padding = 0 },
                })
            elseif it.kind == "battery" then
                table.insert(row, BatteryGlyph:new{ level = it.level, charging = it.charging })
            end
        end
    end
    self[1] = row
    return true
end

function StatusCluster:getSize()
    return self[1] and self[1]:getSize() or emptyGeom()
end

function M.statusBar(w, opts)
    opts = opts or {}
    local S, face = AireUI.S, AireUI.face
    local clk = TextWidget:new{
        text = opts.hide_clock and "" or (call(status_src.clock) or ""),
        face = face(true, 16), fgcolor = Blitbuffer.COLOR_BLACK, padding = 0,
    }
    local clk_box = FrameContainer:new{
        bordersize = 0, padding = 0, padding_top = S(6), padding_bottom = S(6),
        background = Blitbuffer.COLOR_WHITE,
        clk,
    }
    local initial = call(status_src.data)
    local st = StatusCluster:new{ initial_data = initial }
    local power_size = S(38)
    local inner = power_size - 2 * Size.border.thin
    local power_btn = AireUI.tappable(FrameContainer:new{
        bordersize = Size.border.thin,
        color = Blitbuffer.COLOR_BLACK,
        radius = S(8),
        padding = 0,
        width = power_size,
        height = power_size,
        CenterContainer:new{
            dimen = Geom:new{ w = inner, h = inner },
            IconWidget:new{ icon = "aire.power", width = S(22), height = S(22), alpha = true },
        },
    }, function() call(status_src.power) end, nil, { h = S(8), v = S(4) })
    local power = PowerBadge:new{
        show_dot = type(initial) == "table" and initial.update_dot == true,
        power_btn,
    }
    local group = HorizontalGroup:new{ align = "center", st, HorizontalSpan:new{ width = S(12) }, power }
    local h = math.max(power_size, clk_box:getSize().h)
    local bar = InputContainer:new{
        AireUI.sides(w, h, clk_box, group),
    }
    bar.ges_events = {
        AireTopMenuTap = { GestureRange:new{
            ges = "tap",
            range = function()
                local d = bar.dimen
                if not d then return emptyGeom() end
                local pd = power.dimen
                local max_w = pd and math.max(0, pd.x - S(8) - d.x) or d.w
                return Geom:new{ x = 0, y = 0, w = d.x + max_w, h = d.y + d.h }
            end,
        } },
        AireSwipeMenu = { GestureRange:new{
            ges = "swipe",
            range = function()
                local d = bar.dimen
                if not d then return emptyGeom() end
                return Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = d.y + d.h }
            end,
        } },
    }
    bar.onAireTopMenuTap = function() call(status_src.menu) return true end
    bar.onAireSwipeMenu = function(_self, _args, ges)
        if ges and ges.direction == "south" then call(status_src.menu) return true end
        return false
    end
    local parts = { clock = clk, status = st, group = group, clock_hidden = opts.hide_clock }
    function parts.update()
        if not parts.clock_hidden then clk:setText(call(status_src.clock) or "") end
        local data = call(status_src.data)
        st:setData(data)
        power.show_dot = type(data) == "table" and data.update_dot == true
        group:resetLayout()
    end
    return bar, parts
end

--===========================================================================
-- Cabecera: fila del título, de ancho w (sin márgenes laterales). Dos
-- variantes:
--   subpágina  on_back: "‹ Título" (toda la fila vuelve atrás) y, si la
--              pantalla tiene acciones, menu_icon (≡) a la derecha
--   sección    sin on_back: "Título" y, si hay, menu_text a la derecha
--              (botón con texto y ▾, p. ej. el filtro y el orden actuales)
-- opts:
--   title, on_back
--   menu_icon | menu_text, con on_menu / on_menu_hold
--   tap_left     px que la zona de volver se extiende a la izquierda (margen)
--   tap_v        px que se extiende arriba y abajo (por defecto S(8))
--   -> widget, parts  (parts.title, parts.menu_icon, parts.setTitle(text),
--                      parts.setMenuIcon(icon))
--===========================================================================
-- Mapeo centralizado en core/icons.lua (M.OVERRIDES)
function M.menuIcon(icon)
    local Icons = package.loaded.aire_icons
    return (Icons and Icons.resolve(icon)) or icon
end

-- Zona pulsable con margen extra alrededor (iconos y botones de la derecha)
local function rightTappable(widget, on_tap, on_hold, eh_left, eh_right, ev_top, ev_bottom)
    local ic = InputContainer:new{ widget }
    local range = function()
        local d = ic.dimen
        if not d then return emptyGeom() end
        return Geom:new{
            x = d.x - eh_left, y = d.y - ev_top,
            w = d.w + eh_left + eh_right, h = d.h + ev_top + ev_bottom,
        }
    end
    ic.ges_events = { AireRightTap = { GestureRange:new{ ges = "tap", range = range } } }
    ic.onAireRightTap = function()
        if on_tap then on_tap() end
        return true
    end
    if on_hold then
        ic.ges_events.AireRightHold = { GestureRange:new{ ges = "hold", range = range } }
        ic.onAireRightHold = function()
            on_hold()
            return true
        end
    end
    return ic
end

function M.header(w, opts)
    opts = opts or {}
    local S, face = AireUI.S, AireUI.face
    local MT = M.METRICS
    local icon_sz = S(MT.ICON)
    local side_pad = S(MT.SIDE)
    local parts = {}

    -- Derecha: icono (subpágina) o botón con texto (sección); llega hasta el borde derecho
    local right, menu_reserve = nil, 0
    if opts.menu_icon then
        local icon_w = IconWidget:new{ icon = M.menuIcon(opts.menu_icon), width = icon_sz, height = icon_sz, alpha = true }
        parts.menu_icon = icon_w
        right = rightTappable(icon_w, opts.on_menu, opts.on_menu_hold, S(10), side_pad, S(6), S(10))
        menu_reserve = icon_sz + S(12)
    elseif opts.menu_text then
        local btn = FrameContainer:new{
            bordersize = 0, padding = 0, padding_left = S(8), padding_top = S(4), padding_bottom = S(4),
            HorizontalGroup:new{
                align = "center",
                TextWidget:new{ text = opts.menu_text, face = face(false, 13), fgcolor = Blitbuffer.COLOR_BLACK,
                    max_width = math.floor(w * 0.5), padding = 0 },
                HorizontalSpan:new{ width = S(2) },
                IconWidget:new{ icon = "aire.chevron.down", width = S(16), height = S(16), alpha = true },
            },
        }
        right = rightTappable(btn, opts.on_menu, opts.on_menu_hold, S(8), side_pad, S(6), S(10))
        menu_reserve = btn:getSize().w + S(10)
    end

    local lead = opts.on_back and (icon_sz + S(6)) or 0
    local title_w = TextWidget:new{
        text = opts.title or "",
        face = face(true, 17),
        fgcolor = Blitbuffer.COLOR_BLACK,
        max_width = math.max(S(80), w - lead - menu_reserve),
        padding = 0,
    }
    parts.title = title_w
    local row = HorizontalGroup:new{ align = "center" }
    if opts.on_back then
        table.insert(row, IconWidget:new{ icon = "chevron.left", width = icon_sz, height = icon_sz, alpha = true })
        table.insert(row, HorizontalSpan:new{ width = S(6) })
    end
    table.insert(row, title_w)
    local row_h = math.max(row:getSize().h, icon_sz)
    local og = OverlapGroup:new{
        dimen = Geom:new{ w = w, h = row_h },
        LeftContainer:new{ dimen = Geom:new{ w = w, h = row_h }, row },
    }
    if right then
        table.insert(og, RightContainer:new{ dimen = Geom:new{ w = w, h = row_h }, right })
    end

    local pad_v = S(MT.TITLE_PAD_V)
    local frame = FrameContainer:new{
        bordersize = 0, padding = 0, padding_top = pad_v, padding_bottom = pad_v,
        width = w, -- toda la fila responde, no solo el texto
        og,
    }
    local widget = frame
    if opts.on_back then
        local tap_left = opts.tap_left ~= nil and opts.tap_left or side_pad
        local tap_top = opts.tap_v ~= nil and opts.tap_v or S(8)
        local tap_bottom = opts.tap_v ~= nil and opts.tap_v or S(10)
        local ic = InputContainer:new{ frame }
        ic.ges_events = {
            AireBackTap = { GestureRange:new{
                ges = "tap",
                range = function()
                    local d = ic.dimen
                    if not d then return emptyGeom() end
                    return Geom:new{ x = math.max(0, d.x - tap_left), y = math.max(0, d.y - tap_top),
                        w = tap_left + w - menu_reserve, h = d.h + tap_top + tap_bottom }
                end,
            } },
        }
        ic.onAireBackTap = function()
            opts.on_back()
            return true
        end
        widget = ic
    end

    function parts.setTitle(text) title_w:setText(text or "") end
    function parts.setMenuIcon(icon)
        if not parts.menu_icon then return end
        parts.menu_icon:free()
        parts.menu_icon.icon = M.menuIcon(icon)
        parts.menu_icon.file = nil
        parts.menu_icon:init()
    end
    return widget, parts
end

--===========================================================================
-- Subtítulo: texto gris de una línea en una fila de alto mínimo común.
--   subtitle(w, text, opts) -> widget, text_widget
--   opts.truncate_left  si no cabe, se corta por la izquierda (rutas)
--===========================================================================
function M.subtitle(w, text, opts)
    opts = opts or {}
    local S, face = AireUI.S, AireUI.face
    local sub_w = TextWidget:new{
        text = text or "",
        face = face(false, 13),
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        max_width = math.max(S(80), w),
        truncate_left = opts.truncate_left,
        padding = 0,
    }
    return LeftContainer:new{
        dimen = Geom:new{ w = w, h = math.max(sub_w:getSize().h, S(M.METRICS.SUB_MIN_H)) },
        sub_w,
    }, sub_w
end

--===========================================================================
-- Dock en las pantallas completas
--   setDockSource{ active = fn, build = fn(owner) }   (views/dock.lua)
--   dockAvailable(owner)  ¿lleva dock? Sí si se abre desde una página con
--                         dock; no si se abre desde un menú, en el lector, con
--                         la pantalla de inicio desactivada o con _aire_no_dock
--   openedFromMenu(owner) ¿viene de un menú? Se decide una vez y se queda
--                         apuntado en la ventana (_aire_from_menu)
--   fullscreenDock(owner) -> dock, reserve   (nil, 0 si no hay)
--   dockReserve(dock)     alto que el contenido deja libre abajo para el dock
--===========================================================================
-- Columnas de portadas que se ven con la opción del menú (3 o 4). En horizontal
-- son 5 o 6, que dan dos filas (con 3 o 4 solo cabía una).
local LANDSCAPE_COLS = { [3] = 5, [4] = 6 }
function M.gridColumns(option)
    local n = tonumber(option) == 3 and 3 or 4
    return Screen:getWidth() > Screen:getHeight() and LANDSCAPE_COLS[n] or n
end

local dock_src = {}
local calendar_src = {} -- setCalendarSource, más abajo
function M.setDockSource(src) dock_src = src or {} end

-- Origen de cada ventana: con el menú superior abierto, viene del menú; si hay
-- otra ventana debajo, lo mismo que ella (una lista, su detalle, una hoja…). Si
-- la anterior se ha cerrado en la misma acción (sin otro toque en medio), lo que
-- valía para la cerrada.
local closed_from_menu

function M.openedFromMenu(owner)
    if owner and owner._aire_from_menu ~= nil then return owner._aire_from_menu end
    local FM = package.loaded["apps/filemanager/filemanager"]
    local fm = FM and FM.instance
    local res
    local menu = fm and fm.menu and fm.menu.menu_container
    local stack = require("ui/uimanager")._window_stack
    if menu then
        -- (abierto de verdad: puede quedar apuntado después de cerrarse)
        if owner == menu then res = true end
        for _i, win in ipairs(stack) do
            if win.widget == menu then res = true end
        end
    end
    if not res then
        for i = #stack, 1, -1 do
            local w = stack[i].widget
            if w == fm then break end
            if w ~= owner and not w.toast and w._aire_from_menu ~= nil then
                res = w._aire_from_menu
                break
            end
        end
        if res == nil then res = closed_from_menu end
        if res == nil and calendar_src.no_dock then res = calendar_src.no_dock() end
    end
    res = res and true or false
    if owner and owner ~= fm then owner._aire_from_menu = res end
    return res
end

-- Al cerrarse una ventana (los avisos llegan de styles/ui/titlebar.lua)
function M.noteClosed(widget)
    if widget and widget._aire_from_menu ~= nil and not widget.toast then
        closed_from_menu = widget._aire_from_menu
    end
end

-- Otro toque o tecla: empieza otra acción
function M.newAction() closed_from_menu = nil end

function M.dockAvailable(owner)
    if owner and owner._aire_no_dock then return false end
    local RUI = package.loaded["apps/reader/readerui"]
    if RUI and RUI.instance then return false end
    if not dock_src.build then return false end
    if dock_src.active and not dock_src.active() then return false end
    if owner and M.openedFromMenu(owner) then return false end
    return true
end

-- Casillas de los calendarios (Días y Libros), iguales en los dos: hueco, ancho
-- y alto. El alto es como mucho 0,82 del ancho, y menos si no cabe en max_h.
function M.calendarCells(w, rows, max_h)
    local gap = AireUI.S(5)
    local cell = math.floor((w - 6 * gap) / 7)
    local cell_h = math.floor(cell * 0.82)
    if max_h then
        local fit = math.floor((max_h - (rows - 1) * gap) / rows)
        cell_h = math.max(AireUI.S(28), math.min(cell_h, fit))
    end
    return gap, cell, cell_h
end

-- Letras de los días de la semana, encima de las casillas. first: 1 = domingo
function M.calendarLetters(w, first)
    local S = AireUI.S
    local gap, cell = M.calendarCells(w, 1)
    local row = HorizontalGroup:new{ align = "center" }
    for i = 0, 6 do
        if i > 0 then table.insert(row, HorizontalSpan:new{ width = gap }) end
        table.insert(row, CenterContainer:new{
            dimen = Geom:new{ w = cell, h = S(20) },
            TextWidget:new{ text = AireUI.dayLetter((first - 1 + i) % 7 + 1), face = AireUI.face(false, 12),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY, padding = 0 },
        })
    end
    return row
end

-- Alto libre para las casillas: top es lo que ya hay encima, y debajo quedan el
-- dock y el detalle del día (cabecera y 3 libros). En horizontal, la vista
-- Libros (detail = false) no reserva el detalle: sus barras no se leerían.
function M.calendarRoom(top, dock, detail)
    local S = AireUI.S
    local below = detail and (S(16) + S(20) + S(8) + 3 * S(M.LIST.ROW_H)) or 0
    return Screen:getHeight() - top - M.dockReserve(dock) - below
end

-- Vista Días del calendario (views/stats/calendar.lua), para la vista Libros
-- (styles/plugins/calendar.lua): open(month, no_dock), is_current(), back(),
-- no_dock() y choose(vista, callback), la hoja para cambiar de vista
function M.setCalendarSource(src) calendar_src = src or {} end
-- nil en el lector o con la pantalla de inicio desactivada: solo hay Libros
function M.calendarSource()
    return calendar_src.open and M.dockAvailable() and calendar_src or nil
end

-- Periodo con flechas a los lados: ‹ Diciembre 2026 ›, pegadas a los bordes
-- para que queden alineadas con el "‹" de la cabecera.
--   o.on_prev, o.on_next    al tocar cada flecha
--   o.no_prev, o.no_next    esa flecha en gris y sin acción
--   o.compact               más baja (páginas con mucho contenido)
-- El widget se puede cambiar después: setTitle(texto), setArrows(prev, next)
function M.periodNav(w, title, o)
    local S = AireUI.S
    local h, icon_sz = S(o.compact and 32 or 36), S(o.compact and 22 or 24)
    local dimen = Geom:new{ w = w, h = h }
    local function arrow(icon, cb)
        local iw = IconWidget:new{ icon = icon, width = icon_sz, height = icon_sz, alpha = true }
        return iw, AireUI.tappable(CenterContainer:new{ dimen = Geom:new{ w = S(24), h = h }, iw },
            function() if not iw.dim then cb() end end, nil, { h = S(14), v = S(6) })
    end
    local prev_icon, prev = arrow("chevron.left", o.on_prev)
    local next_icon, next_w = arrow("chevron.right", o.on_next)
    local label = TextWidget:new{ text = title or "", face = AireUI.face(true, o.compact and 16 or 17),
        fgcolor = AireUI.BLACK, padding = 0 }
    local nav = OverlapGroup:new{
        dimen = dimen,
        LeftContainer:new{ dimen = dimen:copy(), prev },
        CenterContainer:new{ dimen = dimen:copy(), label },
        RightContainer:new{ dimen = dimen:copy(), next_w },
    }
    function nav.setTitle(text) label:setText(text) end
    function nav.setArrows(has_prev, has_next)
        prev_icon.dim, next_icon.dim = not has_prev, not has_next
    end
    nav.setArrows(not o.no_prev, not o.no_next)
    return nav
end

function M.dockReserve(dock)
    local S = AireUI.S
    local MT = M.METRICS
    return (dock and dock:getSize().h or 0) + S(MT.DOCK_GAP_ABOVE) + S(MT.DOCK_MARGIN_BOTTOM)
end

function M.fullscreenDock(owner)
    if not M.dockAvailable(owner) then return nil, 0 end
    local ok, dock = pcall(dock_src.build, owner)
    if not ok then
        require("logger").warn("Aire/Screen: dock:", dock)
        return nil, 0
    end
    if not dock then return nil, 0 end
    return dock, M.dockReserve(dock)
end

--===========================================================================
-- withTitleBar(opts, fn, ...): ejecuta fn(...) ajustando las barras de título
-- (TitleBar) que KOReader cree dentro, y deja TitleBar.new como estaba pase lo
-- que pase. Es la forma de dar la cabecera de Aire a una pantalla de KOReader
-- sin tocar su código. opts:
--   once             solo la primera barra que se cree
--   only_fullscreen  solo las que ya vienen con fullscreen = true
--   fullscreen       la pone a pantalla completa
--   title            título (siempre) / default_title (solo si viene vacío)
--   subtitle         subtítulo de Aire (si la pantalla no trae uno propio)
--   back, back_hold  "‹" a la izquierda (sustituye a la X de cerrar)
--   menu_icon, on_menu, on_menu_hold   icono de menú a la derecha
--   close_fallback   cierre si la pantalla no trae ni cerrar ni icono izquierdo
--   set              campos que se ponen tal cual ({ subtitle = "" }…)
--   clear            lista de campos que se quitan ({ "info_text" }…)
--===========================================================================
function M.withTitleBar(opts, fn, ...)
    local TitleBar = require("ui/widget/titlebar")
    local used = false
    return AireUI.withTemporaryNew(TitleBar, function(base_new, cls, o)
        if type(o) ~= "table" or (opts.once and used) or (opts.only_fullscreen and not o.fullscreen) then
            return base_new(cls, o)
        end
        used = true
        if opts.fullscreen then o.fullscreen = true end
        if opts.title then o.title = opts.title end
        if opts.default_title and (not o.title or o.title == "") then o.title = opts.default_title end
        if opts.subtitle and opts.subtitle ~= "" and not o._aire_subtitle then o._aire_subtitle = opts.subtitle end
        if opts.back then
            o.left_icon = "chevron.left"
            o.left_icon_tap_callback = opts.back
            o.left_icon_hold_callback = opts.back_hold
            o.close_callback = nil
            o.close_hold_callback = nil
        end
        if opts.menu_icon then
            o.right_icon = opts.menu_icon
            o.right_icon_tap_callback = opts.on_menu
            o.right_icon_hold_callback = opts.on_menu_hold
        end
        if opts.close_fallback and not o.close_callback and not o.left_icon then
            o.close_callback = opts.close_fallback
        end
        for k, v in pairs(opts.set or {}) do o[k] = v end
        for _i, k in ipairs(opts.clear or {}) do o[k] = nil end
        return base_new(cls, o)
    end, fn, ...)
end

--===========================================================================
-- root(body, dock): raíz blanca a pantalla completa. body arriba a la
-- izquierda; el dock (si hay) centrado abajo, con su margen inferior.
--===========================================================================
function M.root(body, dock)
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local og = OverlapGroup:new{ dimen = Geom:new{ w = sw, h = sh }, body }
    if dock then
        table.insert(og, BottomContainer:new{
            dimen = Geom:new{ w = sw, h = sh - AireUI.S(M.METRICS.DOCK_MARGIN_BOTTOM) },
            dock,
        })
    end
    return FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = sw, height = sh,
        og,
    }
end

return M
