--[[
    aire.koplugin/dev/tests/units.lua
    Unit tests for pure logic: genre/UTF-8 normalization, DST-safe streaks,
    SemVer pre-release comparison, and reader daily goal settings lookup.
--]]

-- needs_ui: uses KOReader's real widgets; dev/run_units.lua skips it
local UI = package.loaded.aire_ui

return {
    {
        name = "genres_utf8_and_aliases",
        desc = "Géneros y autores en cualquier alfabeto",
        run = function(T)
            local Genres = dofile(T.plugin_dir .. "/core/genres.lua")
            T.eq(Genres.normalize("Триллер"), "триллер", "Cirílico con 'р' no se corrompe")
            T.eq(Genres.normalize("Sci–Fi"), "sci fi", "En-dash sustituido por espacio")
            T.eq(Genres.normalize("A—B"), "a b", "Em-dash sustituido por espacio")
            local tr = Genres.resolveGenre("Триллер")
            T.ok(tr ~= nil and tr.key == "thriller", "Alias cirílico 'Триллер' -> thriller")
            local nov = Genres.resolveGenre("Роман")
            T.ok(nov ~= nil and nov.key == "novel", "Alias cirílico 'Роман' -> novel (no romance)")
            T.eq(Genres.resolveGenre("русский"), nil, "Ruido cirílico 'русский' descartado")
            T.eq(Genres.resolveGenre("французский"), nil, "Ruido cirílico 'французский' descartado")
            T.eq(Genres.resolveGenre("португальский"), nil, "Ruido cirílico 'португальский' descartado")
        end,
    },
    {
        name = "stats_best_streak_dst",
        desc = "Mejor racha, también con el cambio de hora",
        run = function(T)
            local StatsData = dofile(T.plugin_dir .. "/views/stats/data.lua")
            T.ok(type(StatsData.computeBestStreak) == "function", "StatsData.computeBestStreak exportado")
            if type(StatsData.computeBestStreak) ~= "function" then return end
            T.eq(StatsData.computeBestStreak({ "2026-03-28", "2026-03-29", "2026-03-30" }), 3, "Cambio de hora marzo (primavera)")
            T.eq(StatsData.computeBestStreak({ "2026-10-24", "2026-10-25", "2026-10-26" }), 3, "Cambio de hora octubre (otoño)")
            T.eq(StatsData.computeBestStreak({ "2024-02-28", "2024-02-29", "2024-03-01" }), 3, "Año bisiesto 29 feb")
            T.eq(StatsData.computeBestStreak({ "2026-03-28", "2026-03-30" }), 1, "Hueco de 1 día corta la racha")
            T.eq(StatsData.computeBestStreak({}), 0, "Lista vacía -> 0")
        end,
    },
    {
        name = "split_title",
        needs_ui = true,
        desc = "Preguntas largas: título corto y explicación aparte",
        run = function(T)
            local split = package.loaded.aire_sheet.splitTitle
            local t, b = split("¿Borrar?\n\nNo se puede deshacer.")
            T.eq(t, "¿Borrar?"); T.eq(b, "No se puede deshacer.")
            t, b = split("Elige una opción:")
            T.eq(t, "Elige una opción", "Sin los dos puntos finales"); T.eq(b, nil)
        end,
    },
    {
        name = "short_date",
        needs_ui = true,
        desc = "Fechas cortas, con y sin año",
        run = function(T)
            local ts = os.time{ year = 2026, month = 12, day = 9, hour = 12 }
            local f = package.loaded.aire_ui.shortDate
            T.ok(f(ts):match("^9 .+ 2026$"), "Con año")
            T.ok(not f(ts, true):find("2026", 1, true), "Sin año")
        end,
    },
    {
        name = "day_and_month_letters",
        needs_ui = true,
        desc = "Iniciales de días y meses, también en chino o vietnamita",
        run = function(T)
            local month = package.loaded.aire_ui.monthLetter
            if not (G_reader_settings:readSetting("language") or ""):match("^zh") then -- (in Chinese, always the number)
                T.eq(month(10, "Octubre"), "O"); T.eq(month(10, "октябрь"), "О", "Mayúscula fuera del ASCII")
            end
            T.eq(month(10, "10月"), "10", "Meses numerados: el número")
            T.eq(month(10, "Tháng 10"), "10", "Meses numerados: el número")
            -- The seven days cannot all come out with the same letter
            local seen, n = {}, 0
            for i = 1, 7 do
                local l = package.loaded.aire_ui.dayLetter(i)
                T.ok(l ~= "" and l ~= "?", "Día " .. i .. " con letra")
                if not seen[l] then seen[l] = true; n = n + 1 end
            end
            T.ok(n >= 4, "Letras distintas: " .. n)
        end,
    },
    {
        name = "texts_left_to_koreader",
        needs_ui = true,
        desc = "Los textos que Aire deja a KOReader, también de derecha a izquierda",
        run = function(T)
            local _ = require("gettext")
            for _i, en in ipairs({ "Home", "Forgot", "Got it", "Time spent awake" }) do
                T.eq(UI.orKOReader(en, en), _(en), en)
                T.eq(UI.orKOReader(_.wrapUntranslated(en), en), _(en), en .. " con marcas")
            end
            T.eq(UI.orKOReader("Domov", "Home"), "Domov", "El texto propio manda")
        end,
    },
    {
        name = "pack_pages_keep_title",
        needs_ui = true,
        desc = "Un título no se queda solo al pie de la página",
        run = function(T)
            local VerticalSpan = require("ui/widget/verticalspan")
            local function box(h, keep) local s = VerticalSpan:new{ width = h }; s._aire_keep_next = keep; return s end
            local title = box(20, true)
            local pages = package.loaded.aire_pages.packPages({ box(70), title, box(40) }, 100, 0)
            T.eq(#pages, 2, "Dos páginas")
            T.eq(pages[2][1], title, "El título abre la segunda")
        end,
    },
    {
        name = "pack_pages_count_gaps",
        needs_ui = true,
        desc = "Ninguna página sale más alta de lo que cabe",
        run = function(T)
            local VerticalSpan = require("ui/widget/verticalspan")
            local function box(h, gap) local s = VerticalSpan:new{ width = h }; s._aire_gap = gap; return s end
            local pack = package.loaded.aire_pages.packPages
            T.eq(#pack({ box(50), box(50) }, 100, 0), 1, "Sin hueco caben justos")
            T.eq(#pack({ box(50), box(45) }, 100, 10), 2, "El hueco común cuenta")
            T.eq(#pack({ box(50), box(45, 10) }, 100, 0), 2, "El hueco propio cuenta")
            for _i, page in ipairs(pack({ box(30), box(30), box(30), box(30) }, 100, 8)) do
                T.ok(page:getSize().h <= 100, "Página dentro del alto")
            end
        end,
    },
    {
        name = "updater_semver_prerelease",
        desc = "Saber qué versión de Aire es más nueva",
        run = function(T)
            local Upd = dofile(T.plugin_dir .. "/core/updater.lua")
            T.ok(Upd.isNewer("0.7.0", "0.6.0"), "0.7.0 > 0.6.0")
            T.ok(Upd.isNewer("0.7.0", "0.7.0-beta.3"), "Estable > pre-release")
            T.ok(not Upd.isNewer("0.7.0-beta.3", "0.7.0"), "Pre-release < estable")
            T.ok(Upd.isNewer("0.7.0-beta.10", "0.7.0-beta.2"), "beta.10 > beta.2 (numérico)")
            T.ok(not Upd.isNewer("0.7.0-beta.2", "0.7.0-beta.10"), "beta.2 < beta.10 (numérico)")
            T.ok(Upd.isNewer("1.0.0-alpha.2", "1.0.0-alpha"), "alpha.2 > alpha")
            T.ok(Upd.isNewer("1.0.0-beta.1", "1.0.0-alpha.2"), "beta > alpha")
            T.ok(Upd.wantsPrerelease(nil, "1.0.0-alpha"), "Con una alfa instalada se ofrecen las siguientes")
            T.ok(not Upd.wantsPrerelease(nil, "1.0.0"), "Con una estable, no")
            T.ok(not Upd.wantsPrerelease(false, "1.0.0-alpha"), "Manda lo que elija el usuario")
        end,
    },
    {
        name = "updater_pick_asset",
        desc = "Cada versión se actualiza con su propio paquete",
        run = function(T)
            local Upd = dofile(T.plugin_dir .. "/core/updater.lua")
            local function asset(name) return { name = name } end
            local normal, dev = asset("aire-1.0.0.zip"), asset("aire_dev-1.0.0.zip")
            for _i, list in ipairs({ { normal, dev }, { dev, normal } }) do
                T.eq(Upd.pickAsset(list, false), normal, "Normal -> aire-1.0.0.zip")
                T.eq(Upd.pickAsset(list, true), dev, "Desarrollo -> aire_dev-1.0.0.zip")
            end
            local a, is_dev = Upd.pickAsset({ normal }, true)
            T.eq(a, normal, "Sin paquete de desarrollo -> el normal")
            T.eq(is_dev, false, "Y se marca como normal (aviso de que se pierde dev/)")
            T.eq(Upd.pickAsset({ dev }, false), nil, "La normal nunca instala el de desarrollo")
            T.eq(Upd.pickAsset({ asset("aire-1.0.0.zip.asc") }, false), nil, "Ignora firmas")
        end,
    },
    {
        name = "updater_feed_and_manifest",
        desc = "Buscar versiones nuevas sin la API de GitHub",
        run = function(T)
            local Upd = dofile(T.plugin_dir .. "/core/updater.lua")
            local link = '<link rel="alternate" type="text/html" href="https://github.com/a/b/releases/tag/%s"/>'
            local feed = '<link type="text/html" rel="alternate" href="https://github.com/a/b/releases"/>'
                .. link:format("v1.0.0-alpha.2") .. link:format("notes") .. link:format("v0.9.0")
                .. "<content>&lt;a href=&quot;https://github.com/a/b/releases/tag/v9.9.9&quot;&gt;</content>"
            T.eq(table.concat(Upd.parseFeed(feed), " "), "1.0.0-alpha.2 0.9.0", "Solo las versiones publicadas")
            T.eq(#Upd.parseFeed("<html>"), 0, "Otra página -> ninguna")
            local sha = ("ab"):rep(32)
            local m = Upd.parseManifest("version 1.0.0\r\ndate 2027-01-15\r\nfile aire-1.0.0.zip 1000 " .. sha
                .. "\r\nfile aire_dev-1.0.0.zip 2000 " .. sha .. "\r\n\r\n### Fixed\r\n\r\n- One thing.\r\n")
            T.ok(m ~= nil, "version.txt entendido")
            if not m then return end
            T.eq(m.version, "1.0.0")
            T.eq(m.date, "2027-01-15")
            T.eq(m.notes, "### Fixed\n\n- One thing.\n", "Novedades")
            local dev = Upd.pickAsset(m.files, true)
            T.eq(dev.name, "aire_dev-1.0.0.zip")
            T.eq(dev.size, 2000)
            T.eq(dev.sha256, sha)
            T.eq(Upd.parseManifest("version 1.0.0\nfile ../x.zip 1000 " .. sha), nil, "Nombre de archivo raro")
            T.eq(Upd.parseManifest("version 1.0.0\nfile aire-1.0.0.zip 1000 abc"), nil, "Sin huella no hay paquete")
            T.eq(Upd.parseManifest("Not Found"), nil, "Otra cosa")
        end,
    },
    {
        name = "readerprogress_daily_goal_key",
        desc = "El objetivo diario sale en el progreso de lectura",
        run = function(T)
            local ok_rp, ReaderProgress = pcall(require, "readerprogress")
            if not ok_rp or not ReaderProgress then
                T.skip("readerprogress no disponible")
                return
            end
            local fn = ReaderProgress._aire_readDailyGoalSecs
            T.ok(type(fn) == "function", "ReaderProgress._aire_readDailyGoalSecs exportado")
            if type(fn) ~= "function" then return end
            local saved = G_reader_settings:readSetting("aire")
            local copy = {}
            if type(saved) == "table" then
                for k, v in pairs(saved) do copy[k] = v end
            end
            copy.stats_goal_daily_min = 30
            local orig_read = G_reader_settings.readSetting
            T.patch(G_reader_settings, "readSetting", function(self, key)
                if key == "aire" then return copy end
                if key == "aire_home" then return nil end
                return orig_read(self, key)
            end)
            T.eq(fn(), 1800, "30 min/día -> 1800 s desde la clave 'aire'")
        end,
    },
    {
        name = "texts_like_aire",
        needs_ui = true,
        desc = "Tiempos y fechas de KOReader escritos como en Aire",
        run = function(T)
            local datetime = require("datetime")
            -- (without the direction marks that times carry in Arabic or Hebrew)
            local function plain(s) return (s:gsub("\226\129[\166-\169]", "")) end
            T.eq(plain(UI.duration(3986)), "1 h 06 min", "Horas y minutos")
            T.eq(plain(UI.duration(65, true)), "1 min 05 s", "Con segundos")
            T.eq(plain(UI.duration(nil)), "0 min", "Sin dato")
            T.eq(plain(UI.prettyDurations("01:06:26 (3%)")), "1 h 06 min (3%)", "Tiempo dentro de un texto")
            T.eq(UI.prettyDurations("5:46"), "5:46", "Una hora del día no se toca")
            for month = 1, 12 do
                local ts = os.time{ year = 2026, month = month, day = 21, hour = 12 }
                local ko = datetime.secondsToDate(ts, true)
                T.eq(UI.prettyDate(ko), UI.shortDate(ts), "Fecha de KOReader: " .. ko)
                T.eq(UI.prettyDate(ko .. " 5:46"), UI.shortDate(ts) .. " · 5:46", "Con hora")
                T.eq(UI.prettyDate("(hace 9 días) " .. ko), UI.shortDate(ts) .. " (hace 9 días)", "Con nota delante")
            end
            local day = require("gettext").pgettext("Time", "d")
            T.eq(plain((select(2, UI.prettyPair("x", "1" .. day .. "06:12:33")))), "30 h 12 min", "Tiempo con días")
            local comma = UI.decimal("1.5") == "1,5"
            T.eq(UI.decimal("33.3 kB"), comma and "33,3 kB" or "33.3 kB", "Decimales del idioma")
            T.eq(UI.decimal("2026.07.1"), "2026.07.1", "Una versión no se toca")
            T.eq(UI.decimal("31.12.2026"), "31.12.2026", "Una fecha no se toca")
            T.eq(UI.prettyDate("Diario 3 Mar 2026"), "Diario 3 Mar 2026", "Un título no se toca")
            T.eq(UI.prettyDate("/libros/2026/a.epub"), "/libros/2026/a.epub", "Una ruta no se toca")
            T.eq(UI.capitalize("inactivo"), "Inactivo", "Mayúscula inicial")
            T.eq(UI.capitalize("último"), "Último", "Mayúscula con acento")
        end,
    },
    {
        name = "pager_groups",
        needs_ui = true,
        desc = "Puntos de página, también con muchas páginas",
        run = function(T)
            local Pager = package.loaded.aire_screen.Pager
            local function draw(cur, total, max)
                local out = {}
                for _i, m in ipairs(Pager._marks({ max_dots = max or 9 }, cur, total)) do
                    out[#out + 1] = m == "page" and "#" or m == "more" and "=" or "."
                end
                return table.concat(out)
            end
            T.eq(draw(3, 9), "..#......", "Hasta 9, un punto por página")
            T.eq(draw(1, 12), "#.......=", "Primer grupo")
            T.eq(draw(9, 12), "=....#...", "Último grupo")
            T.eq(draw(9, 123), "=#.....=", "Grupo del medio")
            T.eq(draw(123, 123), "=.......#", "Última página")
            for _i, max in ipairs({ 6, 9 }) do
                for total = 2, 60 do
                    local prev
                    for cur = 1, total do
                        local d = draw(cur, total, max)
                        local _s, n = d:gsub("#", "")
                        if n ~= 1 or #d > max or d == prev then T.ok(false, max .. ": " .. cur .. "/" .. total .. " " .. d) end
                        prev = d
                    end
                end
            end
        end,
    },
}
