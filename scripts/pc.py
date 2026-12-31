#!/usr/bin/env python3
"""KOReader with Aire on the PC (Windows + WSL Ubuntu, or plain Linux).

  python scripts/pc.py open [library]          KOReader in a window, to use by hand
  python scripts/pc.py test [tests] [library]  no window; tests: all, or texts like units,grid
  python scripts/pc.py test kindle [library]   the tests offered on the Kindle, as they run there:
                                               one KOReader, one after another, no screenshots
  python scripts/pc.py library [library]       create that test library again from scratch
  python scripts/pc.py readme                  screenshots for the README, with the books in
                                               ../resources/readme-books

Several tests run at the same time, each on its own copy of the library.
Libraries, with made-up books: vacia (empty), media (a few books), llena (55 books
and a year of reading). Without one: open uses llena, test uses vacia, library
creates the three.

Report, log and screenshots go to ../pc/<date>/ (next to the repository).
KOReader itself must be in ~/koreader inside Ubuntu (official Linux build).
"""
import datetime
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIBRARIES = ("vacia", "media", "llena")
DISTRO = os.environ.get("AIRE_WSL_DISTRO", "Ubuntu")


def linux_path(path):
    path = Path(path)
    if os.name != "nt":
        return str(path)
    return "/mnt/" + path.drive[0].lower() + path.as_posix()[2:]


def run(*args):
    cmd = ["bash", linux_path(ROOT / "dev" / "pc" / "run.sh"), *args]
    if os.name == "nt":
        cmd = ["wsl.exe", "-d", DISTRO, "--exec", *cmd]
    return subprocess.call(cmd)


def groups(wanted):
    """Test ids that can run in different KOReaders at the same time: one group
    per isolated session, sharing startup for short suites."""
    if wanted in ("kindle", "speed"):
        return [wanted]
    ids = []
    for path in sorted((ROOT / "dev" / "tests").glob("*.lua")):
        names = re.findall(r'^        name = "([^"]+)"', path.read_text(encoding="utf8"), re.M)
        ids += [(path.stem, path.stem + "/" + name) for name in names]
    parts = [p for p in wanted.split(",") if p]
    picked = [(s, i) for s, i in ids if wanted == "all" or any(p in i for p in parts)]
    if not picked:
        return [wanted]
    # Compartir el arranque en pruebas cortas. Aislar lectores, rotación y menús.
    batches = {
        "grid_views": "grid", "pilot": "grid", "regressions": "grid", "units": "grid",
        "explorer_mode": "home", "widgets": "home", "ui_styles": "home",
        "extra_screens": "dialogs", "screens/widgets": "dialogs",
        "real_data": "books", "screens/library_states": "books", "screens/aire_sheets": "books",
    }
    out = {}
    for suite, name in picked:
        key = name if suite == "screens" else suite
        out.setdefault(batches.get(key, key), []).append("^" + name)
    return [",".join(v) for v in out.values()]


def run_tests(lib, wanted, out):
    """Runs the groups in parallel and joins their reports, logs and pictures."""
    def one(item):
        n, tests = item
        part = out / f"parte{n:02d}"
        part.mkdir()
        cmd = ["bash", linux_path(ROOT / "dev" / "pc" / "run.sh"), "test", lib, tests, linux_path(part)]
        if os.name == "nt":
            cmd = ["wsl.exe", "-d", DISTRO, "--exec", *cmd]
        done = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return part, tests, done.returncode, done.stdout.decode("utf8", "replace")

    with ThreadPoolExecutor(int(os.environ.get("AIRE_JOBS", "5"))) as pool:
        results = list(pool.map(one, enumerate(groups(wanted), 1)))
    totals, details, worst = [0, 0, 0], [], 0
    log = (out / "crash.log").open("w", encoding="utf8", newline="\n")
    shots = out / "aire_tests"
    for part, tests, code, text in results:
        worst = max(worst, code)
        head = re.search(r"(\d+) OK, (\d+) FAIL, (\d+) SKIP", text)
        if head:
            counts = list(map(int, head.groups()))
            totals = [a + b for a, b in zip(totals, counts)]
            if tests.startswith("^") and sum(counts) != len(tests.split(",")):
                totals[1] += 1
                details.append(f"FAIL Recuento inesperado en {tests} ({sum(counts)})")
            rest = text[head.end():].strip()
            if rest:
                details.append(rest)
        else:
            totals[1] += 1
            details.append(f"FAIL {tests}\n{text.strip()}")
        if (part / "crash.log").exists():
            log.write(f"===== {tests}\n" + (part / "crash.log").read_text(encoding="utf8", errors="replace"))
        for shot in sorted((part / "aire_tests").glob("*.png")):
            shots.mkdir(exist_ok=True)
            shot.replace(shots / re.sub(r"^\d+_", "", shot.name))
        shutil.rmtree(part)
    log.close()
    report = "{} OK, {} FAIL, {} SKIP".format(*totals) + "".join("\n\n" + d for d in details)
    (out / "informe.txt").write_text(report + "\n", encoding="utf8")
    print(report)
    return worst or int(totals[1] > 0)


def main():
    args = sys.argv[1:]
    mode = args.pop(0) if args else ""
    libs = [a for a in args if a in LIBRARIES]
    rest = [a for a in args if a not in LIBRARIES]
    if len(libs) > 1 or len(rest) > (1 if mode == "test" else 0):
        mode = ""
    if mode == "library":
        return max(run("library", lib) for lib in libs or LIBRARIES)
    if mode == "open":
        return run("open", *(libs or ["llena"]))
    if mode == "readme":
        out = ROOT.parent / "pc" / (datetime.datetime.now().strftime("%Y-%m-%d_%H%M%S") + "_readme")
        out.mkdir(parents=True)
        code = run("readme", "vacia", linux_path(ROOT.parent / "resources" / "readme-books"), linux_path(out))
        print("\nCapturas en", out)
        return code
    if mode == "test":
        lib = libs[0] if libs else "vacia"
        name = datetime.datetime.now().strftime("%Y-%m-%d_%H%M%S") + "_" + lib
        if rest == ["kindle"]:
            name += "-kindle"
        out = ROOT.parent / "pc" / name
        out.mkdir(parents=True)
        code = run_tests(lib, rest[0] if rest else "all", out)
        print("\nResultados en", out)
        return code
    print(__doc__)
    return 2


if __name__ == "__main__":
    # (los informes en otros alfabetos no caben en la consola de Windows por defecto)
    sys.stdout.reconfigure(encoding="utf8", errors="replace")
    sys.exit(main())
