# Changelog

All notable changes to Aire are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/) and Aire uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0-alpha.3] - 2026-12-31

### Fixed

- **Updates**: checking no longer depends on the GitHub API, which only allows 60 requests per hour from each connection and could make the check fail.

## [1.0.0-alpha.2] - 2026-12-31

### Fixed

- **Page dots** no longer move down towards the dock on pages with a lot of text, such as the list of changes of an update.

### Internal

- The code is now checked with Luacheck, with rules based on KOReader's, also in CI.
- Code comments are now in English.

## [1.0.0-alpha] - 2026-12-31

First public alpha of 1.0. Changes since 0.6.0, the last preview version (0.1.0 to 0.6.0, November 2026, were published from an earlier repository).

### Added

- **New Home widgets**: started books, reading goal (today or this year), time left, on hold, calendar, warmth, word of the day, and cloud and catalogs. The widget picker shows one group at a time, and there are two new presets: "Goals" and "Several books at once".

### Changed

- **One calendar, two views**: Days and Books share cell size, gaps and month, and are switched from the header. Statistics opens Days; the menu opens Books (the only view while reading). The first weekday follows KOReader's setting.
- **Day page**: tapping a day in Books opens Aire's timeline. Tap a book for its statistics, hold it to delete that day's time.
- **Dock**: full-screen pages opened from a page with the dock keep it; pages opened from a menu don't show it.
- **KOReader screens in Aire style**: Wi-Fi networks, plain lists, folder picker, keyboard layouts, text editor, page crop and progress windows.
- **Home in landscape**: reading card and widgets side by side.
- **Library, Collections, History and file browser grid in landscape**: two rows of covers (6 columns, or 5 with large covers) instead of one; the menu shows the columns in use.
- **Statistics**: percentages say what they compare with; Genres & habits uses the same cards as Recap; Reading progress uses the same chart as Statistics; started books without a cover show their title.
- **File browser**: the + button sheet has two columns; folders show an icon in the list with covers.
- **Menus**: both cloud storage entries share one submenu; auto suspend and power off times are no longer cut off (Spanish, Catalan). In the reader, font and typography show their value on the right, and page overlap shows none while it is off.
- **Windows**: options and checkboxes have more room between them; arrow buttons in search, text viewer and text editor use Aire icons.
- **Battery and system statistics**: in cards, like the other statistics.
- **On-screen keyboard** in Aire style: rounded keys, interface font and icons; all layouts and keyboard settings keep working.
- **Vocabulary builder**: only the next word to review has a black button; clearer button names in Spanish and Catalan.
- **Dictionary**: the window fits the definition; swipe to change result, with page dots next to the word.
- **Page dots everywhere**: long lists also use dots instead of numbers, with a hollow dash where there are more pages.
- **Consistent texts**: the same format for times, dates, counts, reading states and separators on every screen; the main button of each window is black; long questions have a short title and a normal text; data pages share margins and dock.
- **Less redrawing and memory use** on e-ink: the reader footer, page changes and Stats covers.
- **Translations**: all 44 languages are complete. Those other than Spanish and Catalan are machine-made and reviewed; corrections are welcome.
- **Faster screens**: Finished, History and Library pages with finished books or collections draw faster on e-readers, and Home and Statistics no longer compute reading habits they do not show.
- **Updates**: with an alpha or beta installed, the next ones are offered without having to turn anything on.

### Fixed

- **Read timer and dialogs**: opening the read timer no longer closes KOReader; the delete-file dialog opens again; dialogs with several fields (OPDS catalogs, metadata) show all of them.
- **Seven-day chart**: days are no longer repeated around daylight saving changes.
- **Home cover**: refreshed when the cover or the book details change.
- **Landscape**: Recap cards no longer overlap the dock; they are split into pages.
- **PDF footer**: the page number shows as soon as the document opens.
- **Search results**: matches at the start of a paragraph are no longer cut off.
- **Section titles** no longer stay alone at the bottom of a page (key/value pages, gestures).
- **Reader sheets**: the reader footer no longer shows below open sheets, including the dictionary.
- **Time range statistics**: the lists show their reading time and pages again.
- **Decimals** use a comma in the languages that write them that way (file sizes, battery and system statistics).
- **Empty sortable lists** only offer Close.
- **Other languages**: charts no longer show the same letter for every weekday (Catalan, Chinese, Vietnamese) or month; dates and times read correctly in every language, including Arabic, Hebrew and Persian; vocabulary buttons and the Home label in the dock are no longer cut off.
- **Daily reading goal while reading**: the goal line and its label show again.
- **Genres and authors** in Cyrillic, Greek and other alphabets are no longer garbled or repeated.
- **Streaks** no longer break when the clocks change.
- **Collections**: the right count and an empty state when a filter is on, and the right name when holding an automatic collection.
- **Finished books stay up to date**: the Home widget, Statistics and Recaps now pick up books marked as finished (or reset, deleted, renamed or moved) from any screen, including Home and KOReader's own menus.
- **Recap**: tapping *Finished* shows the books of that period without changing your saved filter.
- **Reading summary**: *This week* and *This month* no longer show zero for the month when nothing has been read this week yet.
- **Update time limits**: checking for and downloading an update now really stop at their total time limit on very slow connections.
- **Updates**: the progress window can no longer get stuck after an error, and pre-release versions are compared correctly (`beta.10` is newer than `beta.2`).
- **File size in Book information**: no longer shown with a decimal comma in languages that use a point.

### Internal

- Each release now has two packages of the same plugin: normal (`aire-<version>.zip`) and development (`aire_dev-<version>.zip`, with `dev/`). Each one updates to its own package. The *Tests* menu moved to `dev/menu.lua`.
- Updated `.luarc.json` (`../koreader/frontend`) and `scripts/kindle_copy.py` default output to `../dist`.
- Optimized `scripts/l10n.py compile` (single `extract_strings()` pass), added `en_GB` English-fallback handling in `check`, and added a pre-release `lualint.py` + `l10n.py check --strict=es,ca` gate to `scripts/kindle_copy.py --zip` (bypassable with `--force`).
