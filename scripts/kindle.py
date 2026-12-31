"""
Copies Aire to a Kindle over KOReader's SSH server, and brings logs back.

    python scripts/kindle.py setup --host IP   save the connection (once)
    python scripts/kindle.py check             test the connection, change nothing
    python scripts/kindle.py deploy            build and install the dev variant
    python scripts/kindle.py deploy --normal   build and install the normal variant
    python scripts/kindle.py fetch             crash.log and test screenshots -> ../kindle/
    python scripts/kindle.py rollback          put the previous copy back

Needs: KOReader's SSH server running, and the public key in
koreader/settings/SSH/authorized_keys. Restart KOReader after deploy.

deploy uploads to plugins/aire.koplugin.new, checks every file (md5) and only
then swaps the folders. The previous copy stays in aire.koplugin.old until Aire
starts correctly (Aire deletes it itself, as after an update).
The connection is saved in dev/kindle.local.json (git-ignored).
"""
import argparse
import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile
import tempfile
from datetime import datetime
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
PLUGIN = Path(__file__).resolve().parent.parent
CONFIG = PLUGIN / "dev" / "kindle.local.json"
DEFAULTS = {"host": None, "port": 2222, "user": "root", "key": "~/.ssh/aire_kindle", "koreader": "/mnt/us/koreader"}


def load_config():
    if not CONFIG.is_file():
        sys.exit("Falta la conexión: python scripts/kindle.py setup --host IP")
    return {**DEFAULTS, **json.loads(CONFIG.read_text(encoding="utf-8"))}


def remote(cfg, script, data=None, timeout=300):
    """Runs a sh script on the Kindle and returns its stdout as bytes."""
    key = Path(cfg["key"]).expanduser()
    cmd = ["ssh", "-p", str(cfg["port"]), "-i", str(key), "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
           "-o", "ConnectTimeout=8", "-o", "ServerAliveInterval=10", "-o", "StrictHostKeyChecking=accept-new",
           "-o", f"UserKnownHostsFile={key.as_posix()}_known_hosts", f"{cfg['user']}@{cfg['host']}", script]
    kw = {"input": data} if data is not None else {"stdin": subprocess.DEVNULL}
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=timeout, **kw)
    except subprocess.TimeoutExpired:
        sys.exit("El Kindle ha dejado de responder.")
    if r.returncode != 0:
        err = r.stderr.decode("utf-8", "replace").strip()
        if "Permission denied" in err:
            err += "\nEl Kindle no acepta la clave: revisa koreader/settings/SSH/authorized_keys"
        elif r.returncode == 255:
            err += "\n¿Están encendidos el Wi-Fi y el servidor SSH de KOReader?"
        sys.exit(f"Error ({r.returncode}): {err}")
    return r.stdout


def paths(cfg):
    root = cfg["koreader"].rstrip("/")
    if not re.fullmatch(r"/[\w./-]+", root):
        sys.exit("Ruta de KOReader no válida")
    return root, f"{root}/plugins/aire.koplugin"


def cmd_setup(a):
    cfg = dict(DEFAULTS)
    if CONFIG.is_file():
        cfg.update(json.loads(CONFIG.read_text(encoding="utf-8")))
    for k in DEFAULTS:
        if getattr(a, k) is not None:
            cfg[k] = getattr(a, k)
    if not cfg["host"] or not re.fullmatch(r"[A-Za-z0-9][\w.:-]*", cfg["host"]):
        sys.exit("Indica la IP: --host 192.168.1.x")
    CONFIG.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8", newline="\n")
    print("Guardado en", CONFIG)


def cmd_check(cfg, _a):
    root, plug = paths(cfg)
    out = remote(cfg, f"""
[ -d {root}/plugins ] || {{ echo "no existe {root}/plugins" >&2; exit 3; }}
for t in tar gzip md5sum; do command -v $t >/dev/null || {{ echo "falta $t" >&2; exit 3; }}; done
echo "KOReader: $(cat {root}/git-rev 2>/dev/null)"
echo "Aire: $(sed -n 's/.*version *= *"\\([^"]*\\)".*/\\1/p' {plug}/_meta.lua 2>/dev/null) $([ -d {plug}/dev ] && echo dev)"
ls -d {plug}.* 2>/dev/null
df -h {root} | tail -1
""")
    print(out.decode("utf-8", "replace").strip())


def build(normal):
    tmp = tempfile.TemporaryDirectory(prefix="aire-")
    cmd = [sys.executable, "-B", str(PLUGIN / "scripts" / "kindle_copy.py"), "--out", tmp.name]
    subprocess.run(cmd + (["--no-dev"] if normal else []), check=True)
    return tmp


def cmd_deploy(cfg, a):
    root, plug = paths(cfg)
    lua = [str(p) for p in PLUGIN.rglob("*.lua")]
    lint = subprocess.run([sys.executable, "-B", str(PLUGIN / "scripts" / "lualint.py"), *lua],
                          capture_output=True, text=True, encoding="utf-8")
    if lint.returncode != 0:
        sys.exit(lint.stdout + lint.stderr + "\nNo se copia nada: lualint.py encontró errores.")
    with build(a.normal) as tmp:
        src = Path(tmp) / "aire.koplugin"
        sums, buf = [], io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.USTAR_FORMAT) as tar:
            for f in sorted(p for p in src.rglob("*") if p.is_file()):
                rel = f.relative_to(src).as_posix()
                raw = f.read_bytes()
                sums.append(f"{hashlib.md5(raw).hexdigest()}  {rel}\n")
                info = tarfile.TarInfo(rel)
                info.size, info.mode, info.mtime = len(raw), 0o644, int(f.stat().st_mtime)
                tar.addfile(info, io.BytesIO(raw))
    data = buf.getvalue()
    print(f"Subiendo {len(data) / 1024:.0f} KB a {cfg['host']}...")
    # 1) carpeta aparte: hasta el cambio, el Aire instalado no se toca
    remote(cfg, f"[ -d {root}/plugins ] && rm -rf {plug}.new && mkdir {plug}.new && tar -xzf - -C {plug}.new", data)
    # 2) comprobar cada archivo
    bad = remote(cfg, f"cd {plug}.new && {{ md5sum -c - 2>&1 | grep -v ': OK$'; find . -type f | wc -l; }}",
                 "".join(sums).encode())
    lines = bad.decode("utf-8", "replace").split("\n")
    lines = [x.strip() for x in lines if x.strip()]
    if lines != [str(len(sums))]:
        remote(cfg, f"rm -rf {plug}.new")
        sys.exit("La copia no ha llegado bien; el Aire instalado no se ha tocado:\n" + "\n".join(lines[:10]))
    # 3) cambiar las carpetas; si falla el segundo paso, se deshace el primero
    remote(cfg, f"""
rm -rf {plug}.old
if [ -d {plug} ]; then mv {plug} {plug}.old || exit 4; fi
mv {plug}.new {plug} || {{ [ -d {plug}.old ] && mv {plug}.old {plug}; exit 5; }}
sync""")
    print(f"Instalada la versión {'normal' if a.normal else 'dev'}: {len(sums)} archivos comprobados. Reinicia KOReader.")


def cmd_rollback(cfg, _a):
    _root, plug = paths(cfg)
    remote(cfg, f"""
[ -d {plug}.old ] || {{ echo "no hay copia anterior (.old)" >&2; exit 3; }}
rm -rf {plug}.new
if [ -d {plug} ]; then mv {plug} {plug}.new || exit 4; fi
mv {plug}.old {plug} || {{ [ -d {plug}.new ] && mv {plug}.new {plug}; exit 5; }}
rm -rf {plug}.new
sync""")
    print("Recuperada la copia anterior. Reinicia KOReader.")


def cmd_fetch(cfg, _a):
    root, _plug = paths(cfg)
    dest = PLUGIN.parent / "kindle" / datetime.now().strftime("%Y-%m-%d_%H%M%S")
    log = remote(cfg, f"cat {root}/crash.log")
    shots = remote(cfg, f"cd {root}/screenshots 2>/dev/null && [ -d aire_tests ] && tar -czf - aire_tests || true")
    dest.mkdir(parents=True)
    (dest / "crash.log").write_bytes(log)
    n = 0
    if shots:
        with tarfile.open(fileobj=io.BytesIO(shots), mode="r:gz") as tar:
            members = [m for m in tar.getmembers() if m.isfile()]
            tar.extractall(dest, members=members, filter="data")
            n = len(members)
    print(f"crash.log ({len(log) / 1024:.0f} KB) y {n} capturas -> {dest}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("setup")
    for k in DEFAULTS:
        s.add_argument("--" + k, type=int if k == "port" else str)
    sub.add_parser("check")
    sub.add_parser("deploy").add_argument("--normal", action="store_true")
    sub.add_parser("fetch")
    sub.add_parser("rollback")
    a = ap.parse_args()
    if a.cmd == "setup":
        cmd_setup(a)
    else:
        {"check": cmd_check, "deploy": cmd_deploy, "fetch": cmd_fetch, "rollback": cmd_rollback}[a.cmd](load_config(), a)


if __name__ == "__main__":
    main()
