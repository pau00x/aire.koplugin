#!/usr/bin/env python3
"""Test libraries for KOReader on the PC. Called by dev/pc/run.sh.

  library.py files <vacia|media|llena> <folder>   books, progress, history, collections and settings
  library.py stats <vacia|media|llena> <folder>   reading data (once KOReader has created its databases)

(vacia = empty, media = half full, llena = full.) Everything is made up (titles,
authors and texts) and comes out the same every time; dates are counted back
from today, so that streaks and recaps make sense.
"""
import datetime as dt
import hashlib
import json
import os
import random
import sqlite3
import subprocess
import sys
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from xml.sax.saxutils import escape

NOW = dt.datetime.now().replace(microsecond=0)
FONTS = Path.home() / "koreader/lib/koreader/fonts/noto"
WORDS_PER_PAGE = 170

SENTENCES = {
    "es": ["La lluvia había borrado las huellas del camino antes de que llegara nadie.",
           "Nadie en el puerto recordaba haber visto encendido aquel faro.",
           "Guardó la carta en el bolsillo y no volvió a mencionarla.",
           "Al otro lado del río, las campanas empezaron a sonar sin motivo.",
           "Dijo que volvería en primavera, pero no dijo de qué año.",
           "El mapa estaba equivocado, y aun así los llevó hasta la puerta.",
           "Contó los escalones dos veces; la segunda faltaba uno."],
    "ca": ["La pluja havia esborrat les petjades del camí abans que hi arribés ningú.",
           "Ningú del port no recordava haver vist encès aquell far.",
           "Va desar la carta a la butxaca i no en va tornar a parlar.",
           "A l'altra banda del riu, les campanes van començar a sonar sense motiu.",
           "El mapa era equivocat, i tanmateix els va dur fins a la porta."],
    "en": ["The rain had washed the tracks from the road before anyone arrived.",
           "No one in the harbour remembered ever seeing that lighthouse lit.",
           "She put the letter in her pocket and never spoke of it again.",
           "The map was wrong, and still it led them to the door."],
    "ja": ["雨は誰かが来る前に道の足跡を消してしまった。", "港の誰も、あの灯台が灯るのを見た覚えがなかった。",
           "地図は間違っていたが、それでも扉まで導いてくれた。"],
    "ar": ["محا المطر آثار الأقدام قبل أن يصل أحد.", "لم يتذكر أحد في الميناء أنه رأى المنارة مضاءة.",
           "كانت الخريطة خاطئة، ومع ذلك قادتهم إلى الباب."],
}
CHAPTER = {"es": "Capítulo", "ca": "Capítol", "en": "Chapter", "ja": "章", "ar": "الفصل"}
LONG_TITLE = ("Breve tratado sobre la conservación de los faros abandonados, los mapas incompletos "
              "y otras formas de perderse sin salir de casa")
SYNOPSIS = ("Cuando el último farero de Punta Sal desaparece, su sobrina hereda un cuaderno lleno de mapas que no "
            "coinciden con ninguna costa. Seguirlos la llevará a un archivo que oficialmente nunca existió.")


def B(title, author, pages=300, **kw):
    """Un libro. state: new | reading | complete | abandoned; days: cuándo se
    terminó (o se leyó por última vez), en días hacia atrás."""
    b = dict(title=title, author=author, pages=pages, series=None, idx=None, lang="es", tags=["Novela"],
             state="new", pct=0.0, days=None, span=12, cover="block", dir="", ext="epub", notes=0,
             rating=None, desc=SYNOPSIS, review=None)
    b.update(kw)
    if b["state"] == "complete":
        b["pct"] = 1.0
    return b


def books_full():
    out = []
    mareas = ["El faro de sal", "La marea negra", "Cartografía del agua", "El puerto sin nombre", "La última pleamar"]
    for i, t in enumerate(mareas, 1):
        kw = [dict(state="complete", days=150, rating=5, notes=6), dict(state="complete", days=118, rating=4),
              dict(state="reading", pct=0.57, days=0, span=11, notes=9), {}, {}][i - 1]
        out.append(B(t, "Irene Valcárcel", 280 + 35 * i, series="Las mareas de Punta Sal", idx=i,
                     tags=["Fantasía", "Aventuras"], cover="waves", dir="Las mareas de Punta Sal", **kw))
    for i, t in enumerate(["Els arxius de la boira", "La torre de vidre", "El rellotger cec"], 1):
        out.append(B(t, "Martí Rocafort", 240 + 20 * i, series="Crònica de la Boira", idx=i, lang="ca",
                     tags=["Fantasia", "Misteri"], cover="bars", state="complete", days=330 - 25 * i, rating=i + 2))
    for i in range(1, 13):
        kw = dict(state="complete", days=395 - 6 * i, span=4) if i <= 7 else {}
        out.append(B(f"Inspectora Lobo {i}: " + ["Ceniza", "Hielo", "Barro", "Humo", "Cristal", "Óxido", "Arena",
                     "Niebla", "Carbón", "Tiza", "Mimbre", "Plomo"][i - 1], "Teo Marchante", 170 + 5 * i,
                     series="Inspectora Lobo", idx=i, tags=["Novela negra"], cover="dark", dir="Inspectora Lobo", **kw))
    out += [
        B("Precuela: antes de la sal", "Irene Valcárcel", 90, series="Las mareas de Punta Sal", idx=0.5,
          tags=["Fantasía"], cover="waves", dir="Las mareas de Punta Sal"),
        B("The Quiet Orchard", "Eleanor Whitcombe", 412, lang="en", tags=["Fiction", "Family"], cover="light",
          state="reading", pct=0.03, days=2, span=2),
        B("Salt and Compass", "Eleanor Whitcombe", 366, lang="en", tags=["Fiction"], cover="circle",
          state="complete", days=62, rating=3, review="Le sobra el último tercio, pero el personaje del capitán es magnífico."),
        B("Manual de astronomía para insomnes", "Julia Ferrán", 520, tags=["Ciencia", "Ensayo"], cover="circle",
          state="reading", pct=0.98, days=1, span=25, notes=26),
        B("Historia mínima del silencio", "Bruno Aldecoa", 198, tags=["Ensayo", "Historia"], cover="light",
          state="complete", days=8, rating=4, notes=3),
        B("Cocina de invierno", "Carmen Ibarrola", 260, tags=["Cocina"], cover="square"),
        B("Atlas de islas que no existen", "Nil Escofet", 144, tags=["Viajes", "Ilustrado"], cover="wide",
          state="complete", days=0, span=3, rating=5),
        B(LONG_TITLE, "Maximiliano Fernández de la Encarnación y Ortiz de Zárate", 890, tags=["Ensayo"], cover="light",
          state="abandoned", pct=0.22, days=90, span=15, desc=" ".join([SYNOPSIS] * 9)),
        B("Ñ", "Ú", 60, tags=["Poesía"], cover="block", state="complete", days=200, span=1),
        B("Antología de voces nuevas", "Ana Prado\nLuis Cid\nMarta Oliver\nPau Riera\nSofía Lema\nHugo Vidal", 334,
          tags=["Relatos", "Antología", "Narrativa contemporánea", "Autores jóvenes", "Premios 2025"], cover="tall"),
        B("Libro sin portada", "Rosa Quintana", 210, cover=None, state="reading", pct=0.41, days=20, span=6),
        B("Otro libro sin portada, con un título bastante más largo de lo normal", "Rosa Quintana", 230, cover=None),
        B("", "", 120, cover=None, tags=[], desc="", file="escaneado_final_v2 (1)"),
        B("Sin autor conocido", "", 150, cover="block", tags=[], desc=""),
        B("霧の灯台", "佐藤 美咲", 180, lang="ja", tags=["小説"], cover="cjk"),
        B("منارة الضباب", "ليلى حداد", 176, lang="ar", tags=["رواية"], cover="arabic"),
        B("L'última carta d'en Pol·lux", "Mercè Vilagrau", 205, lang="ca", tags=["Novel·la"], cover="bars",
          state="complete", days=245, rating=2),
        B("El jardinero de relojes", "Óscar Peñalba", 318, cover="circle", state="complete", days=95, rating=4),
        B("Cien días sin mapa", "Nil Escofet", 275, tags=["Viajes"], cover="waves", state="complete", days=78, rating=5, notes=4),
        B("La casa de los pájaros mecánicos", "Julia Ferrán", 402, tags=["Ciencia ficción"], cover="dark",
          state="complete", days=40, rating=5, span=14),
        B("Protocolo Ariadna", "Bruno Aldecoa", 356, tags=["Ciencia ficción"], cover="bars", state="complete", days=24, rating=3),
        B("Todo lo que cabe en una maleta", "Carmen Ibarrola", 188, cover="block", state="abandoned", pct=0.6, days=170, span=5),
        B("Guía del observador de nubes", "Julia Ferrán", 96, ext="pdf", cover=None, state="reading", pct=0.3, days=5, span=2),
        B("Informe anual del faro", "Archivo de Punta Sal", 24, ext="pdf", cover=None, dir="Documentos"),
        B("Boira, volum 1", "Martí Rocafort", 32, ext="cbz", cover=None, lang="ca", dir="Cómics"),
        B("Notas sueltas", "", 6, ext="txt", cover=None, dir="Documentos"),
        B("Archivo estropeado", "", 10, ext="broken", cover=None, dir="Documentos"),
    ]
    for i in range(1, 9):
        out.append(B(f"Cuentos del desván, volumen {i}", ["Hugo Santacana", "Lía Montes"][i % 2], 110 + 9 * i,
                     tags=["Relatos"], cover=["block", "circle", "light", "waves"][i % 4], dir="Relatos/Desván"))
    return out


def books_half():
    return [
        B("El faro de sal", "Irene Valcárcel", 315, series="Las mareas de Punta Sal", idx=1, tags=["Fantasía"],
          cover="waves", state="complete", days=9, rating=4, span=6),
        B("La marea negra", "Irene Valcárcel", 350, series="Las mareas de Punta Sal", idx=2, tags=["Fantasía"],
          cover="waves", state="reading", pct=0.34, days=1, span=3, notes=2),
        B("The Quiet Orchard", "Eleanor Whitcombe", 412, lang="en", tags=["Fiction"], cover="light"),
        B("Manual de astronomía para insomnes", "Julia Ferrán", 520, tags=["Ciencia"], cover="circle"),
        B("Libro sin portada", "Rosa Quintana", 210, cover=None),
    ]


def library(name):
    books = {"vacia": list, "media": books_half, "llena": books_full}[name]()
    for i, b in enumerate(books):
        b["seed"] = i * 7919 + 13
        stem = b.get("file") or (f"{b['title']} - {b['author'].split(chr(10))[0]}" if b["author"] else b["title"])
        b["name"] = stem[:90].replace("/", "-").strip() + "." + ("epub" if b["ext"] == "broken" else b["ext"])
        b["path"] = str(Path(b["dir"]) / b["name"])
    return books


# --- Lua -------------------------------------------------------------------
def lua(v, ind=0):
    pad = "    " * (ind + 1)
    if v is True or v is False:
        return str(v).lower()
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(v, list):
        v = {i + 1: x for i, x in enumerate(v)}
    rows = [f"{pad}[{lua(k)}] = {lua(x, ind + 1)}," for k, x in v.items() if x is not None]
    return "{\n" + "\n".join(rows) + ("\n" if rows else "") + "    " * ind + "}"


def write_lua(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("return " + lua(value) + "\n", encoding="utf-8")


# --- Libros ----------------------------------------------------------------
def draw_cover(b, path):
    rnd = random.Random(b["seed"])
    w, h = {"square": (700, 700), "wide": (900, 600), "tall": (420, 900)}.get(b["cover"], (600, 900))
    dark = b["cover"] in ("dark", "waves", "cjk")
    bg, fg = ("gray%d" % rnd.randint(8, 28), "white") if dark else ("gray%d" % rnd.randint(68, 90), "gray10")
    if b["cover"] in ("light",):
        bg = "white"
    mid = "gray%d" % rnd.randint(40, 58)
    draw = []
    if b["cover"] == "waves":
        for y in range(5):
            draw.append(f"fill none stroke {mid} stroke-width 14 path 'M 0,{h*.5+y*60} "
                        + " ".join(f"q 50,{-40 - 6*y} 100,0 t 100,0" for _ in range(4)) + "'")
    elif b["cover"] == "circle":
        draw.append(f"fill {mid} circle {w/2},{h*.66} {w/2},{h*.66 - w*.27}")
    elif b["cover"] == "bars":
        for x in range(6):
            draw.append(f"fill {mid} rectangle {w*.1 + x*w*.14},{h - rnd.randint(120, 420)} {w*.18 + x*w*.14},{h}")
    elif b["cover"] in ("block", "square", "dark"):
        draw.append(f"fill {mid} rectangle 0,{h*.56} {w},{h*.82}")
    font = FONTS / {"cjk": "NotoSansCJKsc-Regular.otf", "arabic": "NotoNaskhArabic-Bold.ttf"}.get(b["cover"], "NotoSans-Bold.ttf")
    afont = FONTS / {"cjk": "NotoSansCJKsc-Regular.otf", "arabic": "NotoNaskhArabic-Regular.ttf"}.get(b["cover"], "NotoSans-Regular.ttf")
    cmd = ["convert", "-size", f"{w}x{h}", f"xc:{bg}"]
    for d in draw:
        cmd += ["-draw", d]
    cmd += ["(", "-background", "none", "-fill", fg, "-font", str(font), "-gravity", "center",
            "-size", f"{int(w*.84)}x{int(h*.36)}", "caption:" + b["title"], ")",
            "-gravity", "north", "-geometry", f"+0+{int(h*.07)}", "-composite"]
    if b["author"]:
        cmd += ["(", "-background", "none", "-fill", fg, "-font", str(afont), "-gravity", "center",
                "-size", f"{int(w*.8)}x{int(h*.09)}", "caption:" + b["author"].replace("\n", ", "), ")",
                "-gravity", "south", "-geometry", f"+0+{int(h*.04)}", "-composite"]
    subprocess.run(cmd + ["-quality", "85", str(path)], check=True)


def chapters(b):
    """[(título, [párrafos])]: tan largo como dicen sus páginas."""
    rnd = random.Random(b["seed"])
    n = max(3, min(40, b["pages"] // 22))
    pool = SENTENCES[b["lang"]]
    per = 1 if b["lang"] == "ja" else 11
    paragraphs = max(4, b["pages"] * WORDS_PER_PAGE // (per * 5) // n) if b["lang"] != "ja" else b["pages"] * 4 // n
    return [(f"{CHAPTER[b['lang']]} {c}", [" ".join(rnd.choice(pool) for _ in range(5)) for _ in range(paragraphs)])
            for c in range(1, n + 1)]


def make_epub(b, path, cover):
    meta = [f"<dc:title>{escape(b['title'])}</dc:title>" if b["title"] else "",
            f"<dc:language>{b['lang']}</dc:language>",
            f"<dc:identifier id='id'>aire-{b['seed']}</dc:identifier>"]
    meta += [f"<dc:creator>{escape(a)}</dc:creator>" for a in b["author"].split("\n") if a]
    meta += [f"<dc:subject>{escape(t)}</dc:subject>" for t in b["tags"]]
    if b["desc"]:
        meta.append(f"<dc:description>{escape(b['desc'])}</dc:description>")
    if b["series"]:
        meta.append(f"<meta name='calibre:series' content='{escape(b['series'])}'/>"
                    f"<meta name='calibre:series_index' content='{b['idx']}'/>")
    items, spine, nav = [], [], []
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("mimetype", "application/epub+zip", zipfile.ZIP_STORED)
        z.writestr("META-INF/container.xml", "<?xml version='1.0'?><container version='1.0' xmlns='urn:oasis:names:tc:"
                   "opendocument:xmlns:container'><rootfiles><rootfile full-path='content.opf' "
                   "media-type='application/oebps-package+xml'/></rootfiles></container>")
        if cover:
            z.write(cover, "cover.jpg")
            meta.append("<meta name='cover' content='cover'/>")
            items.append("<item id='cover' href='cover.jpg' media-type='image/jpeg'/>")
        rtl = " dir='rtl'" if b["lang"] == "ar" else ""
        for i, (title, paras) in enumerate(chapters(b), 1):
            z.writestr(f"c{i}.xhtml", f"<?xml version='1.0' encoding='utf-8'?><html xmlns='http://www.w3.org/1999/xhtml'>"
                       f"<head><title>{title}</title></head><body{rtl}><h1>{title}</h1>"
                       + "".join(f"<p>{escape(p)}</p>" for p in paras) + "</body></html>")
            items.append(f"<item id='c{i}' href='c{i}.xhtml' media-type='application/xhtml+xml'/>")
            spine.append(f"<itemref idref='c{i}'/>")
            nav.append(f"<navPoint id='n{i}' playOrder='{i}'><navLabel><text>{title}</text></navLabel>"
                       f"<content src='c{i}.xhtml'/></navPoint>")
        items.append("<item id='ncx' href='toc.ncx' media-type='application/x-dtbncx+xml'/>")
        z.writestr("toc.ncx", "<?xml version='1.0'?><ncx xmlns='http://www.daisy.org/z3986/2005/ncx/' version='2005-1'>"
                   "<head/><docTitle><text/></docTitle><navMap>" + "".join(nav) + "</navMap></ncx>")
        z.writestr("content.opf", "<?xml version='1.0' encoding='utf-8'?><package xmlns='http://www.idpf.org/2007/opf' "
                   "version='2.0' unique-identifier='id'><metadata xmlns:dc='http://purl.org/dc/elements/1.1/'>"
                   + "".join(meta) + "</metadata><manifest>" + "".join(items) + "</manifest><spine toc='ncx'>"
                   + "".join(spine) + "</spine></package>")


def make_pdf(b, path):
    objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"", b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>",
            b"<</Title(" + b["title"].encode("latin-1") + b")/Author(" + b["author"].encode("latin-1") + b")>>"]
    kids = []
    rnd = random.Random(b["seed"])
    for p in range(1, b["pages"] + 1):
        text = "BT /F1 20 Tf 60 770 Td (%s - %d) Tj /F1 11 Tf 0 -40 Td " % (b["title"], p)
        text += " ".join("(%s) Tj 0 -18 Td" % rnd.choice(SENTENCES["es"]) for _ in range(34)) + " ET"
        data = text.encode("latin-1")
        objs.append(b"<</Length %d>>stream\n" % len(data) + data + b"\nendstream")
        objs.append(b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F1 3 0 R>>>>/Contents %d 0 R>>" % len(objs))
        kids.append(b"%d 0 R" % len(objs))
    objs[1] = b"<</Type/Pages/Count %d/Kids[" % len(kids) + b" ".join(kids) + b"]>>"
    out, offs = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offs.append(len(out))
        out += b"%d 0 obj" % i + o + b"endobj\n"
    x = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offs)
    out += b"trailer<</Size %d/Root 1 0 R/Info 4 0 R>>startxref\n%d\n%%%%EOF" % (len(objs) + 1, x)
    path.write_bytes(out)


def make_cbz(b, path, tmp):
    one = tmp / f"cbz{b['seed']}.png"
    with zipfile.ZipFile(path, "w") as z:
        for p in range(1, b["pages"] + 1):
            subprocess.run(["convert", "-size", "600x900", "xc:white", "-fill", "none", "-stroke", "black", "-strokewidth", "6",
                            "-draw", "rectangle 30,30 570,430 rectangle 30,460 285,870 rectangle 315,460 570,870",
                            "-fill", "black", "-stroke", "none", "-font", str(FONTS / "NotoSans-Bold.ttf"), "-pointsize", "90",
                            "-gravity", "center", "-annotate", "+0-220", str(p), "-colors", "8", str(one)], check=True)
            z.write(one, f"{p:03d}.png")
    one.unlink()


def make_book(b, base, tmp):
    path = base / b["path"]
    path.parent.mkdir(parents=True, exist_ok=True)
    if b["ext"] == "pdf":
        make_pdf(b, path)
    elif b["ext"] == "cbz":
        make_cbz(b, path, tmp)
    elif b["ext"] == "txt":
        path.write_text("\n\n".join(" ".join(SENTENCES["es"]) for _ in range(30)), encoding="utf-8")
    elif b["ext"] == "broken":
        path.write_bytes(b"esto no es un libro\n" * 50)
    else:
        cover = None
        if b["cover"]:
            cover = tmp / f"cover{b['seed']}.jpg"
            draw_cover(b, cover)
        make_epub(b, path, cover)
    added = NOW - dt.timedelta(days=(b["days"] or 0) + b["span"] + 5 + b["seed"] % 40)
    os.utime(path, (added.timestamp(),) * 2)


def partial_md5(path):
    """El mismo resumen que util.partialMD5 de KOReader."""
    m = hashlib.md5()
    with open(path, "rb") as f:
        for off in [0] + [1024 << (2 * i) for i in range(11)]:
            f.seek(off)
            s = f.read(1024)
            if not s:
                break
            m.update(s)
    return m.hexdigest()


def last_read(b):
    t = NOW - dt.timedelta(days=b["days"])
    return NOW - dt.timedelta(minutes=5) if b["days"] == 0 else t.replace(hour=22, minute=b["seed"] % 60)


def annotations(b):
    if not b["notes"]:
        return []
    rnd, chs, out = random.Random(b["seed"]), chapters(b), []
    done = max(1, int(len(chs) * b["pct"]))
    spots = sorted({(rnd.randrange(done), rnd.randrange(len(chs[0][1]))) for _ in range(b["notes"])})
    for k, (c, p) in enumerate(spots):
        when = last_read(b) - dt.timedelta(days=b["span"] * (1 - k / len(spots)))
        where = f"/body/DocFragment[{c + 1}]/body/p[{p + 1}]/text()"
        text = chs[c][1][p]
        end = text.index(".") + 1 if k % 3 else len(text)
        a = dict(datetime=when.strftime("%Y-%m-%d %H:%M:%S"), chapter=chs[c][0],
                 pageno=1 + int((c + p / len(chs[c][1])) * b["pages"] / len(chs)), page=where + ".0")
        if k % 5 == 4:      # bookmark
            a["text"] = "en " + chs[c][0]
        else:
            a.update(text=text[:end], pos0=where + ".0", pos1=f"{where}.{end}", drawer="lighten", color="gray")
            if k % 4 == 1:
                a["note"] = "Volver a esto."
            elif k % 4 == 3:
                a["note"] = ("Nota personal larga para comprobar cómo se ajusta el texto dentro de la tarjeta: "
                             "conecta con lo que dice el farero al principio y con el mapa del segundo capítulo.")
        out.append(a)
    return out


def position(b):
    """Dónde se quedó la lectura, como lo guarda KOReader en los EPUB."""
    chs = chapters(b)
    at = min(b["pct"], 0.999) * len(chs)
    para = int((at % 1) * len(chs[0][1])) + 1
    return f"/body/DocFragment[{int(at) + 1}]/body/p[{para}]/text().0"


def write_sidecar(b, base):
    path = base / b["path"]
    title = b["title"] or path.stem
    write_lua(path.with_suffix(".sdr") / f"metadata{path.suffix}.lua", dict(
        doc_path=str(path), doc_pages=b["pages"], partial_md5_checksum=partial_md5(path),
        percent_finished=b["pct"], last_xpointer=position(b) if b["ext"] == "epub" else None,
        last_page=max(1, int(b["pages"] * b["pct"])) if b["ext"] == "pdf" else None,
        annotations=annotations(b),
        doc_props=dict(title=title, authors=b["author"] or None, series=b["series"], series_index=b["idx"],
                       language=b["lang"], keywords="\n".join(b["tags"]) or None, description=b["desc"] or None),
        stats=dict(title=title, authors=b["author"] or "N/A", series=f"{b['series']} #{b['idx']}" if b["series"] else "N/A",
                   language=b["lang"], pages=b["pages"], highlights=b["notes"], notes=0),
        summary=dict(status=b["state"], modified=last_read(b).strftime("%Y-%m-%d"), rating=b["rating"], note=b["review"])))


def files(name, root):
    base, data, tmp = root / "libros", root / "koreader", root / "tmp"
    for d in (base, data / "settings", tmp):
        d.mkdir(parents=True, exist_ok=True)
    books = library(name)
    with ThreadPoolExecutor() as ex:
        list(ex.map(lambda b: make_book(b, base, tmp), books))
    used = sorted((b for b in books if b["state"] != "new"), key=last_read, reverse=True)
    for b in used:
        write_sidecar(b, base)
    reading = [b for b in used if b["state"] == "reading"]

    settings = dict(color_rendering=False, home_dir=str(base), language="es", quickstart_shown_version=9999999999)
    if reading:
        settings["lastfile"] = str(base / reading[0]["path"])
        history = [dict(time=int(last_read(b).timestamp()), file=str(base / b["path"])) for b in used]
        if name == "llena":     # history book that no longer exists
            history.insert(3, dict(time=history[2]["time"] - 60, file=str(base / "Libro borrado - Nadie.epub")))
        write_lua(data / "history.lua", history)

        def coll(order, sel):
            return dict([("settings", dict(order=order))] +
                        [(i + 1, dict(file=str(base / b["path"]), order=i + 1)) for i, b in enumerate(sel)])
        colls = dict(favorites=coll(1, [b for b in books if b["rating"] == 5] or books[:1]))
        if name == "media":
            colls["Para el verano"] = coll(2, books[2:4])
        else:
            settings["aire"] = dict(stats_goal_daily_min=30, stats_goal_yearly_books=24)
            settings["folder_shortcuts"] = {str(base / d): dict(time=int(NOW.timestamp()) - i)
                                            for i, d in enumerate(["Relatos", "Documentos"])}
            colls["Para el verano"] = coll(2, [b for b in books if b["state"] == "new"][:7])
            colls["Colección vacía"] = coll(3, [])
            colls["Lecturas del club de los jueves por la tarde en la biblioteca"] = coll(4, books[8:11])
            colls["Un solo libro"] = coll(5, books[20:21])
            colls["Todo"] = coll(6, books)
        write_lua(data / "settings/collection.lua", colls)
    write_lua(data / "settings.reader.lua", settings)
    subprocess.run(["rm", "-rf", str(tmp)], check=True)
    (root / "biblioteca.json").write_text(json.dumps(dict(creada=NOW.isoformat(), libros=len(books))))
    print(f"Biblioteca «{name}»: {len(books)} libros, {len(used)} empezados o terminados")


# --- Lecturas --------------------------------------------------------------
def sessions(b):
    """(página, inicio, segundos) desde la 1 hasta donde se haya llegado."""
    rnd = random.Random(b["seed"])
    end = last_read(b)
    total = max(1, round(b["pages"] * b["pct"]))
    days = [d for d in range(b["span"]) if d in (0, b["span"] - 1) or b["days"] + d < 12 or rnd.random() < 0.8]
    days = sorted(days, reverse=True)[:total]
    out, page = [], 1
    for k, d in enumerate(days):
        upto = total if k == len(days) - 1 else round(total * (k + 1) / len(days))
        durs = [rnd.randint(28, 95) for _ in range(upto - page + 1)]
        stop = end - dt.timedelta(days=d)
        if d or b["days"]:
            stop = stop.replace(hour=rnd.choice([8, 14, 18, 21, 22, 22, 23]), minute=rnd.randrange(60))
        t = int(stop.timestamp()) - sum(durs)
        for s in durs:
            out.append((page, t, s))
            t += s
            page += 1
    return out


def stats(name, root):
    base, data = root / "libros", root / "koreader"
    used = [b for b in library(name) if b["state"] != "new"]
    con = sqlite3.connect(data / "settings/statistics.sqlite3")
    con.execute("DELETE FROM page_stat_data")
    con.execute("DELETE FROM book")
    rows = 0
    for i, b in enumerate(used, 1):
        ses = sessions(b)
        con.execute("INSERT INTO book (id,title,authors,notes,last_open,highlights,pages,series,language,md5,"
                    "total_read_time,total_read_pages) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                    (i, b["title"] or Path(b["name"]).stem, b["author"] or "N/A", 0, int(last_read(b).timestamp()), b["notes"],
                     b["pages"], f"{b['series']} #{b['idx']}" if b["series"] else "N/A", b["lang"],
                     partial_md5(base / b["path"]), sum(s for _, _, s in ses), len(ses)))
        con.executemany("INSERT OR IGNORE INTO page_stat_data VALUES (?,?,?,?,?)",
                        [(i, p, t, s, b["pages"]) for p, t, s in ses])
        rows += len(ses)
    con.commit()
    con.close()
    if name == "llena":
        con = sqlite3.connect(data / "settings/vocabulary_builder.sqlite3")
        con.execute("INSERT OR IGNORE INTO title (id,name) VALUES (1,'La marea negra'),(2,'The Quiet Orchard')")
        now = int(NOW.timestamp())
        for i, w in enumerate(["bajamar", "sotavento", "cartógrafo", "orchard", "harbour", "desasosegadamente", "ñandú", "pleamar",
                               "farero", "bruma", "estribor", "lighthouse", "ancla", "marejada", "brújula", "vidre"]):
            con.execute("INSERT OR IGNORE INTO vocabulary (word,title_id,create_time,review_time,due_time,review_count,"
                        "prev_context,next_context,streak_count) VALUES (?,?,?,?,?,?,?,?,?)",
                        (w, 1 + i % 2, now - 86400 * (i + 1), now - 40000 * i or None, now + 43200 * (i - 6), i % 6,
                         "La lluvia había borrado", "antes de que llegara nadie", i % 5))
        con.commit()
        con.close()
    print(f"Estadísticas: {len(used)} libros, {rows} páginas leídas")


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("files", "stats") or sys.argv[2] not in ("vacia", "media", "llena"):
        sys.exit(__doc__)
    {"files": files, "stats": stats}[sys.argv[1]](sys.argv[2], Path(sys.argv[3]))
