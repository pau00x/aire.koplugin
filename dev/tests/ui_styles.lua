--[[
    aire.koplugin/dev/tests/ui_styles.lua
    Tests for general styles (dialogs, sheets, pickers, light, classic file browser, ImageViewer).
--]]

local Device = require("device")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")

local function noop() end

local function checkModal(T, label, base_windows)
    T.checkModal(label, base_windows)
end

return {
    {
        name = "dialogs_sheets_and_pickers",
        desc = "Avisos, hojas y selectores caben en la pantalla",
        run = function(T)
            local aire = T.aire
            local base = T.windowCount()
            local now = os.date("*t")

            local cases = {
                {
                    name = "confirm_box",
                    open = function()
                        UIManager:show(require("ui/widget/confirmbox"):new{
                            text = "¿Confirmar acción de prueba?",
                            ok_callback = noop,
                            cancel_callback = noop,
                        })
                    end,
                },
                {
                    name = "multi_confirm_box",
                    open = function()
                        UIManager:show(require("ui/widget/multiconfirmbox"):new{
                            text = "¿Qué hacer con el libro?",
                            aire_bold_text = "Libro de prueba",
                            choice1_text = "Opción 1", choice1_callback = noop,
                            choice2_text = "Opción 2", choice2_callback = noop,
                            cancel_callback = noop,
                        })
                    end,
                },
                {
                    name = "input_dialog",
                    open = function()
                        UIManager:show(require("ui/widget/inputdialog"):new{
                            title = "Entrada de prueba",
                            input = "Texto",
                            buttons = { {
                                { text = "Cancelar", id = "close", callback = noop },
                                { text = "Aceptar", is_enter_default = true, callback = noop },
                            } },
                        })
                    end,
                },
                {
                    name = "button_dialog",
                    open = function()
                        UIManager:show(require("ui/widget/buttondialog"):new{
                            title = "Acciones",
                            buttons = {
                                { { text = "Acción A", callback = noop } },
                                { { text = "Acción B", callback = noop } },
                            },
                        })
                    end,
                },
                {
                    name = "spin_widget",
                    open = function()
                        UIManager:show(require("ui/widget/spinwidget"):new{
                            title_text = "Tamaño",
                            value = 20, value_min = 10, value_max = 40, default_value = 20,
                            ok_text = "Aplicar", callback = noop,
                        })
                    end,
                },
                {
                    name = "double_spin_widget",
                    open = function()
                        UIManager:show(require("ui/widget/doublespinwidget"):new{
                            title_text = "Márgenes",
                            left_text = "Izq", left_value = 15, left_min = 0, left_max = 60,
                            right_text = "Der", right_value = 15, right_min = 0, right_max = 60,
                            callback = noop,
                        })
                    end,
                },
                {
                    name = "date_widget",
                    open = function()
                        UIManager:show(require("ui/widget/datetimewidget"):new{
                            title_text = "Fecha",
                            year = now.year, month = now.month, day = now.day,
                            ok_text = "Guardar", callback = noop,
                        })
                    end,
                },
                {
                    name = "time_widget",
                    open = function()
                        UIManager:show(require("ui/widget/datetimewidget"):new{
                            title_text = "Hora",
                            hour = now.hour, min = now.min,
                            ok_text = "Guardar", callback = noop,
                        })
                    end,
                },
                {
                    name = "power_sheet",
                    open = function()
                        aire:showPowerSheet()
                    end,
                },
                {
                    name = "option_sheet",
                    open = function()
                        aire:showOptionSheet("Opciones de prueba", function()
                            return {
                                { text = "Casilla activa", checked = true, callback = noop },
                                { text = "Casilla inactiva", checked = false, callback = noop },
                                { text = "Radio seleccionado", radio = true, checked = true, callback = noop },
                                { text = "Opción deshabilitada", enabled = false, callback = noop },
                            }
                        end)
                    end,
                },
                {
                    name = "info_message",
                    open = function()
                        UIManager:show(require("ui/widget/infomessage"):new{
                            text = "Mensaje informativo de prueba para verificar estilos flotantes.",
                        })
                    end,
                },
                {
                    name = "radio_button_widget",
                    open = function()
                        UIManager:show(require("ui/widget/radiobuttonwidget"):new{
                            title_text = "Orientación",
                            radio_buttons = {
                                { { text = "Vertical", checked = true } },
                                { { text = "Horizontal" } },
                            },
                            callback = noop,
                        })
                    end,
                },
                {
                    name = "font_chooser",
                    open = function()
                        UIManager:show(require("ui/widget/fontchooser"):new{
                            title = "Fuente de barra de estado",
                            callback = noop,
                        })
                    end,
                },
                {
                    name = "multi_input_dialog",
                    open = function()
                        UIManager:show(require("ui/widget/multiinputdialog"):new{
                            title = "Editar metadatos",
                            keyboard_visible = false,
                            fields = {
                                { description = "Título", text = "Libro de prueba" },
                                { description = "Autor", text = "Autora de prueba" },
                            },
                            buttons = { {
                                { text = "Cancelar", id = "close", callback = noop },
                                { text = "Guardar", is_enter_default = true, callback = noop },
                            } },
                        })
                    end,
                },
            }

            local steps = {}
            for _i, c in ipairs(cases) do
                table.insert(steps, {
                    name = c.name,
                    wait = 0.05,
                    fn = function()
                        c.open()
                        checkModal(T, c.name, base)
                    end,
                })
            end
            return steps
        end,
    },
    {
        name = "light_dialog",
        desc = "Abrir y cerrar la hoja de luz",
        run = function(T)
            if not Device:hasFrontlight() then T.skip("Dispositivo sin luz frontal") end
            local base = T.windowCount()
            UIManager:sendEvent(Event:new("ShowFlDialog"))
            checkModal(T, "LightDialog", base)
        end,
    },
    {
        name = "classic_explorer_and_disable",
        desc = "Desactivar Aire y volver a activarlo",
        run = function(T)
            local aire = T.aire
            return {
                {
                    name = "switch_to_explorer",
                    no_shot = true,
                    fn = function()
                        aire:showExplorer()
                        T.eq(aire.view, "files", "Vista debe ser 'files'")
                        T.widgetVisible(aire.ui and aire.ui[1], "Vista explorador debe renderizar")
                    end,
                },
                {
                    name = "disable_aire",
                    no_shot = true, -- (without rebuilding the file browser mid-paint)
                    fn = function()
                        T.config.enabled = false
                        aire:apply()
                        T.eq(aire.ui[1], aire.ui._aire_orig_ui, "Interfaz original restaurada")
                        UIManager:setDirty("all", "ui")
                        T.ok(not aire:isOwnView(), "Con enabled=false, isOwnView debe ser false")
                        T.widgetVisible(aire.ui and aire.ui[1], "UI original de KOReader debe estar restaurada")
                    end,
                },
                {
                    name = "reenable_aire",
                    fn = function()
                        T.config.enabled = true
                        aire:showHome()
                        T.ok(aire:isHomeVisible(), "Al reactivar debe volver a Home")
                        T.widgetVisible(aire.ui and aire.ui[1], "Home reactivado debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "image_viewer_svg",
        desc = "Ver una imagen a pantalla completa",
        run = function(T)
            local RenderImage = require("ui/renderimage")
            local svg_path = T.plugin_dir .. "/icons/aire.home.svg"
            local bb = RenderImage:renderImageFile(svg_path, false, 240, 240)
            T.ok(bb ~= nil, "RenderImage debe renderizar SVG del plugin")
            local base = T.windowCount()
            return {
                {
                    name = "open_image_viewer",
                    no_shot = true,
                    fn = function()
                        UIManager:show(require("ui/widget/imageviewer"):new{
                            image = bb,
                            image_disposable = true,
                            title_text = "Icono de prueba",
                            caption = "Pie de imagen de prueba",
                        })
                        T.ok(T.windowCount() > base, "ImageViewer debe abrir una ventana")
                    end,
                },
                {
                    name = "close_image_viewer",
                    wait = 0.15,
                    fn = function()
                        checkModal(T, "ImageViewer", base)
                    end,
                },
            }
        end,
    },
}
