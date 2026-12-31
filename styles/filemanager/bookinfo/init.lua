--[[
    aire.koplugin/styles/filemanager/bookinfo/init.lua
    Se carga una vez desde main.lua.

    "Información del libro" y demás pantallas de datos (KeyValuePage).

    A) Jerarquía visual en todas las KeyValuePage (Información del libro,
       Estadísticas, Estado del sistema…): nombres de campo en texto normal y
       gris oscuro, valores en negro, líneas separadoras finas en gris.

    B) Información del libro reorganizada:
         ┌───────┐ Título del libro
         │portada│ Autor
         │       │ Serie #2.5
         │       │ Español
         └───────┘ Palabras clave
         Sinopsis en gris, 3 líneas…            (toca: texto completo)
         LECTURA  Leyendo · 42 % · pág. 215 de 512
                  Última lectura: hace 2 días
                  Subrayados: 12 subrayados · 3 notas
                  Tiempo de lectura: 3 h 25 min   (plugin Estadísticas)
                  Páginas · Página actual · Reseña (si la hay)
         ARCHIVO  Nombre · Formato · Tamaño "1,2 MB" · Fecha "15 nov 2026" ·
                  Carpeta · Cuaderno
       - Cabecera: tocar la portada la abre y tocar la sinopsis la muestra entera;
         mantener pulsado título, autor, serie, idioma, palabras clave, sinopsis
         o portada permite editarlos, como en las filas originales.
       - Serie e índice en una sola fila (mantener pulsado: editar cualquiera).
       - Se ocultan las filas sin dato ("N/D"), la reseña vacía y la valoración.

    Piezas, en este orden:
      rows     A), para todas las KeyValuePage
      data     datos y filas de Información del libro
      header   su cabecera con portada

    La paginación por puntos de estas pantallas está en styles/ui/pagination.lua.
    Este archivo se carga antes que styles/ui/init.lua (ver main.lua), así que lee
    KeyValueItem de la función original de KeyValuePage, sin envolver.
--]]

local KeyValuePage = require("ui/widget/keyvaluepage")
if KeyValuePage._clean_hierarchy_patched then return end
KeyValuePage._clean_hierarchy_patched = true

local DIR = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$") or ""
for _i, name in ipairs({ "rows", "data", "header" }) do
    dofile(DIR .. "/" .. name .. ".lua")
end
