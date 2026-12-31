# Contributing to Aire

Thanks for your interest in Aire! Every kind of help is welcome: bug reports, ideas, translations, design and code.

## Ways to contribute

| What | How |
|---|---|
| Report a bug | Open an issue with the **Bug report** template. Include the `crash.log` lines. |
| Suggest a feature | Open an issue with the **Feature request** template. Mock-ups help. |
| Improve a translation | Edit `l10n/<language>/aire.po` and open a pull request, or use the **Translation** issue template. |
| Design | Share screenshots or mock-ups in an issue before implementing big visual changes. |
| Code | Open an issue first for anything non-trivial, then a pull request. |

## Development setup

1. Clone the repository.
2. Optional, for editor completion (LuaLS): clone KOReader into `koreader/`, inside this folder or next to it. `.luarc.json` already looks in both places, and `koreader/` is git-ignored.
3. To test, run `python scripts/kindle_copy.py` and copy the resulting `aire.koplugin` folder to `koreader/plugins/` on a device (or a KOReader emulator). On a Kindle, `python scripts/kindle.py` does it over SSH. On a PC (Linux, or Windows with WSL) with the official KOReader Linux build in `~/koreader`, `python scripts/pc.py test` runs the full suite without a window and `python scripts/pc.py open` starts KOReader with the plugin, with made-up test libraries (empty, small or full; it needs `python3`, ImageMagick and Xvfb). Restart KOReader afterwards.
4. Before copying, run the linter (syntax, undefined globals, `...` misuse, upvalue limit):
   ```bash
   python scripts/lualint.py $(find . -name "*.lua" -not -path "./koreader/*")
   ```
5. Run [Luacheck](https://github.com/lunarmodules/luacheck), with rules based on KOReader's: `luacheck .` (it must report 0 warnings; CI runs it too).
6. Check `crash.log` after every test. Aire's log lines start with `Aire` (`Aire/Grid`, `Aire/UI`, `Aire/BookInfo`…).

The `dev/` folder holds the test tools. It adds **Advanced → Tests** to Aire's menu (`dev/menu.lua`): automatic tests that run on the device (`dev/test_runner.lua`, `dev/tests/`), sample data and swipe galleries (`dev/devtools.lua`). The README screenshots are taken on the computer with `python scripts/pc.py readme`. It ships only in the development download, so nothing outside `dev/` may depend on it.

Tests of pure logic (`dev/tests/units.lua`) also run on a computer with LuaJIT, from the repository folder:

```bash
luajit dev/run_units.lua
```

## Code guidelines

- **Language**: Lua 5.1 / LuaJIT, as in KOReader. Follow KOReader's style (4 spaces, `local` everything, `require` at the top).
- **File names**: lowercase, no separators, named after what they change (`styles/reader/toc.lua` restyles KOReader's table of contents).
- **Where things go**:
  - `core/`: core helpers (settings, l10n, icons, compatibility check, OTA updater).
  - `ui/`: shared UI primitives (theme, screen metrics, bottom sheets, card lists, full-screen pages).
  - `views/`: Aire's own screens (`views/*.lua` and `views/*/init.lua` for multi-file views).
  - `styles/reader/`, `styles/filemanager/`, `styles/plugins/`: restyling of KOReader screens grouped by area.
  - `styles/ui/`: KOReader-wide changes, loaded **in order** by `styles/ui/init.lua`. Several parts wrap the same KOReader methods, so do not reorder them without checking.
- **Never edit KOReader or official plugins.** Wrap methods at runtime, keep a reference to the original (`local orig_x = Class.x`) and always call it.
- **Fail safely**: anything that hooks into KOReader internals must survive a missing method or upvalue (`pcall`, nil checks) and log a warning instead of breaking KOReader's startup.
- **LuaJIT limits**: a function can use at most 60 upvalues (variables from outside it); with 61 the whole file fails to load. The view modules (`views/*.lua` and `views/*/init.lua`, except `booksheet.lua`) and `menu.lua` are one big "mixin" function (`return function(Aire, ctx) … end`): declare the modules it uses **inside** it (they are already there), not as new locals at the top of the file. Check with `python scripts/lualint.py -t <files>`, which lists the functions with most upvalues and fails above 60.
- **Vararg**: never use `...` inside a closure; capture it first (`local args = { ... }`).
- **Log tags**: `logger.warn("Aire/<Module>: …")`.
- **Icons**: bundled icons are `icons/aire.<name>.svg` and are referenced as `"aire.<name>"`.
- **Strings**: wrap every user-visible string (see below).

## Translations

All user-visible text must go through gettext:

```lua
local _ = require("gettext")
local C_ = _.pgettext
local N_ = _.ngettext
local T = require("ffi/util").template

_("Library")                                   -- plain string
C_("aire", "Remove")                           -- Aire's own meaning of a common word
T(N_("%1 book", "%1 books", n), n)             -- plurals: always with N_
T(_("of %1"), size)                            -- whole sentences with placeholders
```

Rules:

- **Never build sentences from pieces** (`_("of") .. " " .. size`): translators cannot reorder them.
- **Use `N_` for anything counted**; KOReader's own plural rules are used for every language.
- **Strings that must match KOReader's text** (for example the book information keys) are listed in `KOREADER_ONLY` in `scripts/l10n.py` and are never translated by Aire.
- Aire's `.mo` files never override KOReader's translations: strings KOReader already translates are marked `#, koreader` in the `.po` files and left out of the `.mo`.

Workflow:

```bash
python scripts/l10n.py extract   # after changing strings in the code
python scripts/l10n.py check     # must report 0 missing / 0 bad placeholders / 0 overrides
python scripts/l10n.py compile   # build the .mo files
```

When translating, keep labels short (they appear under icons and on small buttons), keep `%1`/`%2` placeholders, and use the terms KOReader already uses in your language.

## Branches and commits

- `main` is always releasable. Work in short-lived branches: `feat/…`, `fix/…`, `perf/…`, `refactor/…`, `docs/…`, `test/…`, `chore/…`.
- Commit messages and pull request titles follow [Conventional Commits](https://www.conventionalcommits.org/), in English and in the imperative:
  ```text
  feat(widgets): add daily goal
  fix(updater): stop slow downloads at the time limit
  ```
  Usual scopes: `home`, `widgets`, `library`, `collections`, `history`, `stats`, `explorer`, `reader`, `ui`, `updater`, `l10n`, `dev`.
- Pull requests are squash-merged once CI passes, so the title becomes the commit on `main`.

## Pull requests

- One topic per pull request; small is better.
- Describe what changed and why, and how you tested it (device, KOReader version, orientation).
- Add screenshots for visual changes.
- Add visible changes to `[Unreleased]` in `CHANGELOG.md`.
- Mention any new interaction with KOReader internals (which method you wrap and why).

## Versions and releases

Aire follows [Semantic Versioning](https://semver.org/). The version lives only in `_meta.lua`; `main.lua` writes it to `crash.log`.

1. Update `_meta.lua` and move `[Unreleased]` in `CHANGELOG.md` to the new version.
2. Run `python scripts/kindle_copy.py --zip`. It checks the code and translations and builds both packages and `version.txt`.
3. Tag the commit (`v1.0.0`) and create the GitHub release with **both** zips and `version.txt`. Installed copies read that file to find the new version, its size and its changes (taken from `CHANGELOG.md`); without it they cannot update.
4. Mark it as a pre-release **only** for versions such as `1.0.0-beta.1`: Aire only offers pre-releases to people who already have one installed or turn on beta versions.

Do not rename the packages. Aire finds updates by file name, and versions up to 0.6.0 install the first `aire-*.zip` in a release, so the development package must not start with `aire-`.

## License

By contributing, you agree that your contributions are licensed under the project's license, the **GNU AGPL-3.0**.
