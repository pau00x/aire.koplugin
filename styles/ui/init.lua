--[[
    aire.koplugin/styles/ui/init.lua
    Estilo general de Aire en todo KOReader. Se carga una vez desde main.lua y
    carga las piezas de styles/ui/ en orden:

      base         funciones y medidas compartidas (va la primera: captura
                   TouchMenuItem antes de que nadie envuelva TouchMenu)
      dialogs      diálogos y avisos, "Abriendo «Título»…", avisos rápidos
      pagination   paginación por puntos y aviso en listas vacías
      touchmenu    menú superior: submenús con chevron, pestañas y pie
      checkmarks   casillas y botones de opción con iconos SVG
      titlebar     barras de título, barra de estado, dock y pantallas completas
      menulists    listas de KOReader sin estilo propio, en tarjetas
      progress     barras de progreso en forma de cápsula
      sheet_buttons  hojas inferiores: medidas y estilo de los botones
      sheet_dialogs  ButtonDialog y otras ventanas de KOReader como hoja
      sheet_widgets  componentes de las hojas (barras, escalones, botón redondo)
      sheet_confirm  elegir letra y confirmaciones, rehechas como hoja
      arrows       flechas de los botones (◁ ▷ △ ▽ ⇱ ⇲) con iconos
      pickers      números, fecha, listas y títulos dentro de las hojas
      lightsheet   hoja propia de Iluminación (escalones de brillo y calidez)
      readermenu   menú inferior del lector (ConfigDialog) como hoja
      floating     ventanas que siguen flotando (tocar fuera, borde, ancho)
      network      lista de redes wifi como hoja

    El ORDEN IMPORTA: varias piezas envuelven los mismos métodos de KOReader
    (p. ej. ButtonDialog.init). Cada pieza recibe la tabla B (base.lua más lo que
    exportan las sheet_*). Si una falla, deja un aviso en el log y las demás siguen.
--]]

local logger = require("logger")

local UI_DIR = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$") or ""
local B

local function loadPart(name)
    local fn, err = loadfile(UI_DIR .. "/" .. name .. ".lua")
    if not fn then
        logger.warn("Aire/UI: no se pudo cargar", name, err)
        return nil
    end
    local ok, res = pcall(fn, B)
    if not ok then
        logger.warn("Aire/UI: error en", name, res)
        return nil
    end
    return res
end

B = loadPart("base") or {}
loadPart("dialogs")
loadPart("pagination")
loadPart("touchmenu")
loadPart("checkmarks")
loadPart("titlebar")
loadPart("menulists")
loadPart("progress")
for _i, name in ipairs({ "sheet_buttons", "sheet_dialogs", "sheet_widgets", "sheet_confirm" }) do
    local exported = loadPart(name) -- (lo que exportan también va en B)
    if type(exported) == "table" then
        for k, v in pairs(exported) do B[k] = v end
    end
end
loadPart("arrows")
loadPart("keyboard")
loadPart("pickers")
loadPart("lightsheet")
loadPart("readermenu")
loadPart("floating")
loadPart("network")

logger.dbg("Aire/UI: interfaz general aplicada desde el plugin")
