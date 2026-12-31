<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/aire-logo-dark.png">
    <img src="docs/assets/aire-logo.png" alt="Aire" width="240">
  </picture>
</p>

<p align="center">
  A clean, modern home screen and UI overhaul for <a href="https://koreader.rocks/">KOReader</a>.
</p>

<p align="center">
  <img alt="Status: alpha" src="https://img.shields.io/badge/status-alpha-orange">
  <img alt="KOReader 2026.07+" src="https://img.shields.io/badge/KOReader-2026.07%2B-blue">
  <img alt="License: AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0--or--later-green">
  <img alt="Languages: 44" src="https://img.shields.io/badge/languages-44-lightgrey">
</p>

<p align="center">
  <img src="docs/screenshots/home.png" width="24%" alt="Home">
  <img src="docs/screenshots/library.png" width="24%" alt="Library">
  <img src="docs/screenshots/stats.png" width="24%" alt="Stats">
  <img src="docs/screenshots/book-info.png" width="24%" alt="Book information">
</p>

<details>
<summary>More screenshots</summary>
<p align="center">
  <img src="docs/screenshots/widget-picker.png" width="24%" alt="Choosing a Home widget">
  <img src="docs/screenshots/series.png" width="24%" alt="A series opened in the Library">
  <img src="docs/screenshots/collections.png" width="24%" alt="Collections, with automatic collections by author">
  <img src="docs/screenshots/history.png" width="24%" alt="History">
  <img src="docs/screenshots/book-sheet.png" width="24%" alt="Book sheet (long-press a book)">
  <img src="docs/screenshots/calendar.png" width="24%" alt="Reading calendar">
  <img src="docs/screenshots/day.png" width="24%" alt="Timeline of one day">
  <img src="docs/screenshots/recap.png" width="24%" alt="Monthly recap">
  <img src="docs/screenshots/reader-menu.png" width="24%" alt="Reader bottom menu">
  <img src="docs/screenshots/contents.png" width="24%" alt="Table of contents">
  <img src="docs/screenshots/page-browser.png" width="24%" alt="Page browser">
  <img src="docs/screenshots/menu.png" width="24%" alt="Aire's settings in the file browser menu">
</p>
</details>

<sub>Real screens at Kindle Paperwhite resolution, with public-domain books from <a href="https://standardebooks.org">Standard Ebooks</a> and sample reading statistics.</sub>

> [!WARNING]
> **Aire is in alpha.** It works and is used daily on a Kindle Paperwhite 6, but it has not been tried on other devices yet, and things may still change before 1.0. If something breaks, see [Troubleshooting](#troubleshooting) and please [report it](#reporting-bugs).

---

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Updating and uninstalling](#updating-and-uninstalling)
- [Integration with official KOReader plugins](#integration-with-official-koreader-plugins)
- [Compatibility with patches and other plugins](#compatibility-with-patches-and-other-plugins)
- [Troubleshooting](#troubleshooting)
- [Settings and data](#settings-and-data)
- [Known limitations](#known-limitations)
- [Reporting bugs](#reporting-bugs)
- [Requesting features](#requesting-features)
- [Contributing](#contributing)
- [Localization](#localization)
- [Project structure](#project-structure)
- [Changelog](CHANGELOG.md)
- [License](#license)

## Features

### Home

- **Currently reading** card: cover, title, author, series, progress and optional synopsis. Tap to resume, hold for its information.
- **Widgets** in a 4-column grid, small or large, grouped by what they do:
  - *My reading*: today and streak, daily or yearly goal, time left, calendar, quote, word of the day, read timer.
  - *Books*: started books, next in series, previous, on hold, random, recent, favorites, finished.
  - *Device*: frontlight, warmth, Wi-Fi, night mode, battery, storage, screen refresh, screenshot, SSH.
  - *Find and open*: file search, dictionary, Wikipedia, bookmarks, folder shortcuts, cloud storage and OPDS catalogs.
- **Presets** to start from, optional large clock, and a top bar with status icons and a power menu.

### Your books

- **Library**: cover grid of your home folder. Filter by status, sort by title, author or recent, and see each series as one group.
- **Collections**: KOReader's collections, plus optional automatic ones by author, genre or language.
- **History**: recently read books, with the same filters.
- **Hold any book** to change its status, add it to a collection or open its information.

### Your reading

- **Stats**: today, streak, last 7 days, started and finished books, goals.
- **Calendar** by days or by books, with a timeline of each day.
- **Recap** of any month, any year, or all time.

### The rest of KOReader

- **One style everywhere**: rounded dialogs, bottom sheets, dots instead of page numbers, a cleaner top menu and reader menu, and an on-screen keyboard to match.
- **Redesigned screens**: book information, table of contents, bookmarks, search, dictionary, book map, page browser, image viewer, book status, Wi-Fi networks and the screens of [several official plugins](#integration-with-official-koreader-plugins).
- **Portrait and landscape**, and **44 languages**.

The bottom **dock** takes you to Library, Collections, Home, History and Stats. Hold **Home** to switch between Aire and KOReader's own file browser.

## Requirements

| Requirement | Details |
|---|---|
| KOReader | **2026.07 or newer**. Developed and tested on 2026.07.2. Older versions may work but are not supported. |
| Device | Any touch-screen device supported by KOReader. Used daily on a **Kindle Paperwhite 6**; other devices have not been tried yet. |
| CoverBrowser plugin (official) | **Recommended.** Aire reads book metadata and covers from CoverBrowser's cache. Without it, views still work but show titles from file names and no covers. |
| Statistics plugin (official) | **Recommended.** Needed for the Stats tab, the Recap, the calendar, reading times and the "today/streak" widgets. Without it, those parts show an empty state. |
| Other official plugins | Optional: Reading timer, SSH, Vocabulary builder and Battery statistics enable the matching widgets and restyled screens. |

Aire has **no external dependencies**: it only uses KOReader's own modules. It works offline; the network is only used to check for and download Aire updates.

## Installation

1. Download Aire from the [releases page](https://github.com/pau00x/aire.koplugin/releases) and unzip it. (Not the green *Code* button: that copy has the source files, not a ready package.) Every release has two downloads of the same plugin:

   | Download | For | Contents |
   |---|---|---|
   | **`aire-<version>.zip`** | Everyone | Aire |
   | `aire_dev-<version>.zip` | Development and testing | Aire plus `dev/`: automatic tests, galleries and sample data |

   Both contain a folder named **`aire.koplugin`**, use the same settings and update to their own kind. Install one or the other, not both.
2. Copy it into KOReader's `plugins/` folder:
   ```text
   koreader/
   └── plugins/
       └── aire.koplugin/
   ```
   On a Kindle connected by USB, `koreader/` is at the top level of the drive.
3. Restart KOReader.
4. If Aire is not active, enable it in **Tools → More tools → Plugin management**.

Aire's options are at the top of the first tab of the file browser menu: **Home and widgets**, **Top bar**, **Library and covers**, **File browser**, **Dock** and **Advanced**.

## Updating and uninstalling

- **Update from the device**: **Update Aire** in the top menu, below KOReader's own update entry. A weekly check runs when Wi-Fi is already on; it can be turned off.
- **Alpha and beta versions**: if you have one installed, the next ones are offered too. With a stable version they are not, unless you turn on **Include beta versions** in the same menu.
- **Update by hand, or switch between the normal and development downloads**: delete the old `aire.koplugin` folder from the device first, then copy the new one. Copying over the old folder can leave renamed or removed files behind.
- **Uninstall**: disable Aire in Plugin management and restart, or delete the `aire.koplugin` folder. Settings are kept in `settings.reader.lua` under the key `aire`; remove that entry to reset them.

Disabling Aire restores KOReader's original screens after a restart. While Aire is enabled, long-pressing **Home** only switches between Aire's home screen and the classic file browser; the KOReader-wide restyling stays active.

## Integration with official KOReader plugins

Aire does not modify any official plugin files. It adapts some of their screens at runtime and uses their data when they are available:

| Official plugin | What Aire adds or changes | If the plugin is disabled |
|---|---|---|
| **CoverBrowser** | Reads metadata and covers for Library, Collections, History and widgets. Removes CoverBrowser's own indicators in the file browser and applies a 3- or 4-column grid. | No covers; titles from file names. |
| **Statistics** | Stats tab, Recap, calendar heatmap, reading times in book information. Restyles **Reading progress** and the **Calendar**. Deleting stats from Aire's Stats tab writes to `statistics.sqlite3`. | Stats tab and related widgets show an empty state. |
| **Vocabulary builder** | Restyled review screen and the "Word of the day" widget. | Widget not offered. |
| **Reading timer** | "Read timer" widget (start/stop). | Widget not offered. |
| **SSH** | "SSH" widget (toggle server, port). | Widget not offered. |
| **Battery and system statistics** | Shown in cards. Holding the battery widget opens the battery one. | Hold does nothing. |

## Compatibility with patches and other plugins

Aire replaces the file browser's home view and restyles much of KOReader, so some user patches and plugins overlap with it. On startup Aire checks for them (**Advanced → Check patches and plugins on startup**):

- **Community patches that do the same as Aire or conflict with it** (they are renamed to `.disabled`): mainly patches that change covers in the file browser and patches that replace the reader status bar.
- **Plugins that replace the same screens** (they are disabled): other home screen and file browser replacements.

Aire tells you what it disabled and offers to restart. Patches that do not overlap are left alone and are listed as new the first time they appear.

## Troubleshooting

- **KOReader does not start, or a screen fails**: connect the device to a computer, move `aire.koplugin` out of `koreader/plugins/` and start KOReader again. Your books and settings are not affected.
- **No covers or titles**: enable the CoverBrowser plugin. Covers appear as KOReader reads each book.
- **Empty Stats**: enable the Statistics plugin. It only counts what you read while it is on.
- **A Home cell is empty**: its widget belongs to a plugin that is disabled. Enable the plugin or choose another widget.

## Settings and data

- All settings live in `settings.reader.lua` under `aire`. Nothing is written to your books or their `.sdr` folders.
- Aire reads CoverBrowser's cache, KOReader's history and collections, and `statistics.sqlite3`. It only writes to them when you ask it to (remove from history or a collection, change a book's status, delete statistics).
- Aire only connects to GitHub, to check for updates (weekly, only if Wi-Fi is already on; it can be turned off) and to download them when you ask. It collects no data.

## Known limitations

- **Alpha.** Tested on one device (Kindle Paperwhite 6) and on the desktop version of KOReader at the same resolution. Small screens and other devices may show layout issues.
- **Translations** other than Spanish and Catalan were machine-generated using KOReader's own terminology. Corrections from native speakers are very welcome.
- Aire hooks into KOReader internals. A future KOReader version can break parts of it; the affected part logs a warning and the rest keeps working.

## Reporting bugs

Please open an issue with the **Bug report** template. A good report includes:

1. **Aire version** and **KOReader version**. Aire writes its version to `crash.log` at startup (`Aire version 1.0.0-alpha`); KOReader's is in Help → About.
2. **Device**, model and **orientation**.
3. **KOReader language**.
4. **Steps to reproduce**: what you tapped, ideally starting from a fresh start.
5. **What happened** and **what you expected**.
6. **`crash.log`**: the lines around the problem (search for `Aire` and `ERROR`). It is in KOReader's folder (`koreader/crash.log`; on Kindle `/mnt/us/koreader/crash.log`). Remove personal paths or book titles if you prefer.
7. **Other user patches and plugins** you have enabled.
8. **Screenshots** if it is a visual problem.

````markdown
**Aire version:**
**KOReader version:**
**Device / model:**
**Orientation:** portrait / landscape
**Language:**

**Steps to reproduce**
1.
2.

**What happened**

**What I expected**

**crash.log (relevant lines)**
```
paste here
```

**Other patches / plugins enabled**

**Screenshots**
````

## Requesting features

Open an issue with the **Feature request** template. Describe the problem you want to solve, your idea, which screen it affects, and the alternatives you considered. Mock-ups or sketches help a lot, since most of Aire is visual.

## Contributing

Contributions are welcome; see **[CONTRIBUTING.md](CONTRIBUTING.md)**. In short:

- **Bugs and ideas**: use the issue templates.
- **Translations**: edit `l10n/<language>/aire.po`, run `python scripts/l10n.py check` and open a pull request. Native-speaker reviews of the machine-generated languages are especially valuable.
- **Code**: keep changes small and focused, test them on a device, and attach the relevant `crash.log` lines to the pull request.
- **Design**: screenshots and mock-ups for new screens or improvements.

## Localization

Aire ships translations for 44 languages. Strings that KOReader already translates are left to KOReader, so Aire never overrides KOReader's own wording.

```bash
python scripts/l10n.py extract   # Extract strings from the Lua files and update the .po files
python scripts/l10n.py check     # Missing translations, placeholders, conflicts with KOReader
python scripts/l10n.py compile   # Compile .po files to .mo
```

## Project structure

```text
aire.koplugin/
├── _meta.lua          # Plugin metadata
├── main.lua           # Entry point: loads everything, plugin class, view switching
├── menu.lua           # Aire's settings menu and clean-up of KOReader's menus
├── core/              # Core helpers: settings, bundled icons, l10n loader, compatibility check, OTA updater
├── ui/                # Shared UI primitives: theme, screen metrics, bottom sheets, card lists, full-screen pages
├── views/             # Aire's own screens: home, topbar, dock, explorer, power (power sheet),
│                      #   update_sheet (OTA UI), booksheet (hold sheets),
│                      #   grid/ (Library, Collections, History: init, data, cells, actions, covers, thumbnails),
│                      #   stats/ (Stats, Calendar, Recap, goals, charts),
│                      #   widgets/ (Home widgets: init, parts, catalog, picker/presets)
├── styles/            # Restyling of KOReader screens grouped by area:
│                      #   reader/ (toc, bookmark, search, skim, highlight, dictionary, footer, bookmap, pagebrowser),
│                      #   filemanager/ (bookinfo/, bookstatus, collections, covers, plusmenu, shortcuts, sortwidget, imageviewer),
│                      #   plugins/ (calendar, devicestats, gestures, readerprogress, statspages, vocabbuilder),
│                      #   ui/ (KOReader-wide dialogs, menus, sheets… loaded in order by ui/init.lua)
├── icons/             # Bundled SVG icons (aire.*) and their licenses (icons/LICENSE.md)
├── l10n/              # Gettext translation catalogs (.pot and .po sources, compiled .mo)
├── scripts/           # Maintenance scripts (l10n.py, lualint.py, kindle_copy.py, kindle.py, pc.py)
├── dev/               # Tests, galleries and sample data (only in the development download)
└── docs/              # Logo and screenshots for this README (not needed on the device)
```

## License

Aire is licensed under the **GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)**, the same license as KOReader. See [LICENSE](LICENSE).

Most icons are based on [Lucide](https://lucide.dev) (ISC License); see [icons/LICENSE.md](icons/LICENSE.md).

Aire is an independent project and is not affiliated with the KOReader team.
