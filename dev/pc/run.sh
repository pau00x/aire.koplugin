#!/bin/bash
# KOReader con Aire en el PC (Ubuntu/WSL). Se lanza con scripts/pc.py.
#   run.sh library <biblioteca>                 crea de cero una biblioteca de prueba
#   run.sh open <biblioteca>                    ventana normal, a mitad de tamaño
#   run.sh test <biblioteca> <pruebas> <salida> sin ventana, con informe y capturas
#   run.sh readme <biblioteca> <libros> <salida> capturas del README con esos libros
# Bibliotecas: vacia, media, llena (dev/pc/library.py), en ~/aire-bibliotecas.
# Pantalla del Paperwhite 6: 1272x1696 a 300 ppp.
set -eu
mode="$1"
lib="$2"
src="$(cd "$(dirname "$0")/../.." && pwd)"
app="$HOME/koreader/lib/koreader"
root="$HOME/aire-bibliotecas/$lib"
export KO_HOME="$root/koreader" LC_ALL=C.UTF-8

case "$lib" in vacia|media|llena) ;; *) echo "Biblioteca desconocida: $lib"; exit 2 ;; esac
[ -x "$app/luajit" ] || { echo "Falta KOReader en $app"; exit 2; }

# Las pruebas usan una copia de la biblioteca, puesta en su misma ruta solo para
# ellas (así pueden ir varias a la vez y la biblioteca no cambia). Abrirla o
# crearla, de una en una.
mkdir -p "$HOME/aire-bibliotecas"
exec 9> "$HOME/aire-bibliotecas/.$lib.lock"
if { [ "$mode" = test ] || [ "$mode" = readme ]; } && [ -f "$root/biblioteca.json" ]; then
    flock -sn 9 || { echo "La biblioteca «$lib» está abierta en otro KOReader."; exit 2; }
    if [ -z "${AIRE_COPY:-}" ]; then
        AIRE_COPY="$(mktemp -d /tmp/aire-prueba.XXXXXX)"
        export AIRE_COPY
        trap 'rm -rf "$AIRE_COPY"' EXIT
        cp -a "$root/." "$AIRE_COPY/"
        code=0
        unshare -rm bash "$0" "$@" || code=$?
        exit "$code"
    fi
    mount --bind "$AIRE_COPY" "$root"
else
    flock -n 9 || { echo "La biblioteca «$lib» ya está abierta en otro KOReader."; exit 2; }
fi

plugin() { # copia limpia de Aire y del arranque automático
    rm -rf "$KO_HOME/plugins/aire.koplugin"
    mkdir -p "$KO_HOME/plugins/aire.koplugin" "$KO_HOME/patches"
    tar -C "$src" --exclude=.git --exclude=dev/notas --exclude=dev/kindle.local.json -cf - . \
        | tar -C "$KO_HOME/plugins/aire.koplugin" -xf -
    cp "$src/dev/pc/autorun.lua" "$KO_HOME/patches/2-aire-autorun.lua"
}

hidden() { # KOReader en una pantalla virtual; el registro queda en crash.log
    EMULATE_READER_W=1272 EMULATE_READER_H=1696 EMULATE_READER_DPI=300 SDL_VIDEODRIVER=x11 \
        timeout 600 xvfb-run -a -n $((100 + $$ % 20000)) -s "-screen 0 1272x1696x24" ./luajit reader.lua > "$KO_HOME/crash.log" 2>&1
}

create() {
    rm -rf "$root"
    python3 "$src/dev/pc/library.py" files "$lib" "$root"
    plugin
    # Primer arranque: KOReader crea sus bases de datos y lee portadas y series
    AIRE_INDEX=1 AIRE_REPORT="$KO_HOME/informe.txt" hidden || true
    cat "$KO_HOME/informe.txt"
    python3 "$src/dev/pc/library.py" stats "$lib" "$root"
}

cd "$app"
if [ "$mode" = library ] || [ ! -f "$root/biblioteca.json" ]; then create; fi
[ "$mode" = library ] && exit 0
plugin

if [ "$mode" = open ]; then
    export EMULATE_READER_W=636 EMULATE_READER_H=848 EMULATE_READER_DPI=150
    code=85
    while [ "$code" = 85 ]; do code=0; ./luajit reader.lua || code=$?; done
    exit "$code"
fi

out="$4"
mkdir -p "$out"
export AIRE_TMP="$root/tmp" AIRE_REPORT="$KO_HOME/informe.txt"
# (un enlace, como /tmp en el Kindle)
rm -rf "$AIRE_TMP"
mkdir -p "$root/tmp-real"
ln -s "$root/tmp-real" "$AIRE_TMP"
# "kindle": como allí, todas seguidas y sin nada de lo que es solo del PC
[ "$3" = kindle ] && unset AIRE_TMP
rm -rf "$AIRE_REPORT" "$KO_HOME/screenshots/aire_tests" "$KO_HOME/screenshots/aire_readme"
if [ "$mode" = readme ]; then
    # En inglés y con los libros en una ruta sin nada personal (sale en una
    # captura); es una carpeta en memoria que solo ve este proceso
    export AIRE_README=/media/Books
    mount -t tmpfs tmpfs /media
    cp -r "$3" "$AIRE_README"
    sed -i 's/\["language"\] = "es"/["language"] = "en"/' "$KO_HOME/settings.reader.lua"
else
    export AIRE_TESTS="$3"
    # AIRE_LANG=de: la interfaz en otro idioma, para ver si los textos caben
    [ -z "${AIRE_LANG:-}" ] || sed -i "s/\[\"language\"\] = \"es\"/[\"language\"] = \"$AIRE_LANG\"/" "$KO_HOME/settings.reader.lua"
fi
code=0
hidden || code=$?
cp "$KO_HOME/crash.log" "$out/"
[ -d "$KO_HOME/screenshots/aire_readme" ] && cp "$KO_HOME/screenshots/aire_readme/"*.png "$out/"
[ -d "$KO_HOME/screenshots/aire_tests" ] && cp -r "$KO_HOME/screenshots/aire_tests" "$out/"
if [ -f "$AIRE_REPORT" ]; then
    cp "$AIRE_REPORT" "$out/"
    cat "$AIRE_REPORT"
else
    echo "KOReader se ha cerrado sin informe (código $code):"
    tail -n 30 "$KO_HOME/crash.log"
    exit 2
fi
exit "$code"
