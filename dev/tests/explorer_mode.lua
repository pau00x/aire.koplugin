--[[
    aire.koplugin/dev/tests/explorer_mode.lua
    Tests dedicados al modo Explorador (FileChooser, cambio de ruta con carpetas/archivos/libros, dock y modos de vista).
--]]

local lfs = require("libs/libkoreader-lfs")

local function prepareMixedExplorerDir(T)
    local epub = T.prepareTempEpub("aire_explorer_root.epub")
    local base_dir = epub:match("^(.+)/[^/]+$")
    local mix_dir = base_dir .. "/explorer_mix"
    lfs.mkdir(mix_dir)
    lfs.mkdir(mix_dir .. "/Folder_A")
    lfs.mkdir(mix_dir .. "/Folder_B")
    T.prepareTempEpub("explorer_mix/Book_With_Cover.epub")
    T.prepareTempEpub("explorer_mix/Folder_A/Nested_Book.epub")
    for _i, name in ipairs({ "notes.txt", "readme.md" }) do
        local f = io.open(mix_dir .. "/" .. name, "wb")
        if f then
            f:write("Aire test file: " .. name .. "\n")
            f:close()
        end
    end
    return mix_dir
end

return {
    {
        name = "explorer_switch_and_path_navigation",
        desc = "Entrar en el explorador, abrir una carpeta y volver a la principal",
        run = function(T)
            local aire = T.aire
            local fm = aire.ui
            local mix_dir = prepareMixedExplorerDir(T)

            return {
                {
                    name = "enter_explorer",
                    fn = function()
                        aire:showExplorer()
                        T.eq(T.config.mode, "explorer", "config.mode debe ser 'explorer'")
                        T.eq(aire.view, "files", "aire.view debe ser 'files'")
                        T.ok(not aire:isOwnView(), "isOwnView() debe ser false en modo explorador")
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador debe renderizar")
                    end,
                },
                {
                    name = "navigate_to_mixed_dir",
                    wait = 0.15,
                    fn = function()
                        fm.file_chooser:changeToPath(mix_dir)
                        T.eq(fm.file_chooser.path, mix_dir)
                        T.ok(not aire:isAtHomeFolder(), "No debe estar en la carpeta de inicio")
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador en carpeta mixta debe renderizar")
                    end,
                },
                {
                    name = "go_home_folder",
                    no_shot = true,
                    fn = function()
                        aire:showFiles(true)
                        T.ok(aire:isAtHomeFolder(), "showFiles(true) debe volver a la carpeta de inicio")
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador en carpeta de inicio debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "explorer_dock_and_options",
        desc = "Explorador con y sin ruta, y con y sin nombres en el dock",
        run = function(T)
            local aire = T.aire
            return {
                {
                    name = "explorer_hide_path_and_labels",
                    fn = function()
                        T.config.explorer_show_path = false
                        T.config.dock_labels = false
                        aire:showExplorer()
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador sin ruta ni etiquetas debe renderizar")
                    end,
                },
                {
                    name = "explorer_show_path_and_labels",
                    no_shot = true,
                    fn = function()
                        T.config.explorer_show_path = true
                        T.config.dock_labels = true
                        aire:apply()
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador con ruta y etiquetas debe renderizar")
                    end,
                },
            }
        end,
    },
    {
        name = "explorer_hold_home_toggles_mode",
        desc = "Mantener pulsado Inicio cambia entre Inicio y Explorador",
        run = function(T)
            local aire = T.aire
            return {
                {
                    name = "hold_home_to_explorer",
                    no_shot = true,
                    fn = function()
                        aire:showHome()
                        aire:onNavHold("home")
                        T.eq(T.config.mode, "explorer", "Mantener 'home' debe pasar a modo explorer")
                        T.eq(aire.view, "files")
                    end,
                },
                {
                    name = "hold_fm_home_to_library",
                    no_shot = true,
                    fn = function()
                        aire:onNavHold("fm_home")
                        T.eq(T.config.mode, "library", "Mantener 'fm_home' debe volver a modo library")
                        T.eq(aire.view, "home")
                        T.ok(aire:isHomeVisible(), "Inicio debe quedar visible")
                    end,
                },
            }
        end,
    },
    {
        name = "explorer_display_modes",
        desc = "Explorador en lista y en mosaico",
        run = function(T)
            local aire = T.aire
            local fm = aire.ui
            local cb = fm and fm.coverbrowser
            if not (cb and cb.setupFileManagerDisplayMode) then
                T.skip("CoverBrowser no disponible")
            end

            local mix_dir = prepareMixedExplorerDir(T)
            local BIM = require("bookinfomanager")
            local orig_mode = BIM:getSetting("filemanager_display_mode")
            T.patch(BIM, "saveSetting", function() end)
            T.cleanup(function()
                pcall(cb.setupFileManagerDisplayMode, cb, orig_mode)
            end)

            local modes = {
                { id = "mosaic_image", name = "mosaic_image" },
                { id = "mosaic_text", name = "mosaic_text" },
                { id = "list_image_meta", name = "list_image_meta" },
                { id = "list_only_meta", name = "list_only_meta" },
                { id = "list_image_filename", name = "list_image_filename" },
            }

            local steps = {
                {
                    name = "enter_explorer_mixed",
                    no_shot = true,
                    fn = function()
                        aire:showExplorer()
                        fm.file_chooser:changeToPath(mix_dir)
                        T.eq(fm.file_chooser.path, mix_dir)
                    end,
                },
            }
            for _i, m in ipairs(modes) do
                table.insert(steps, {
                    name = "mode_" .. m.name,
                    wait = 0.12,
                    fn = function()
                        cb:setupFileManagerDisplayMode(m.id)
                        local fc = fm.file_chooser
                        T.eq(fc._do_cover_images, m.id ~= "mosaic_text" and m.id ~= "list_only_meta")
                        if m.id:match("^list") then T.eq(fc._do_filename_only, m.id == "list_image_filename") end
                        aire:apply()
                        T.widgetVisible(aire.ui and aire.ui[1], "Explorador en modo " .. m.name)
                    end,
                })
            end
            return steps
        end,
    },
}
