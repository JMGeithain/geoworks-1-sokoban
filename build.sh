#!/bin/sh
# Sokoban fuer das Ensemble-1.2-Profil bauen.
# Aufruf: SDK=/pfad/zu/pcgeos-1-sdk-v2 sh build.sh
#   -> out/SOKOBAN.GEO (deutsch) und out/en/SOKOBAEN.GEO (englisch)
# Die Level (app/levels.inc) liegen fertig bei; neu erzeugen mit
#   gcc -O3 -o out/levelgen tools/levelgen.c && python3 tools/gen_levels.py
# ebenso die Bilder (app/sprites.inc) mit python3 tools/make_sprites.py
set -eu
cd "$(dirname "$0")"
HERE=$(pwd)
SDK=${SDK:-"$HERE/../pcgeos-1-sdk-v2"}
if [ ! -f "$SDK/sdk.pl" ]; then
    echo "SDK nicht gefunden: $SDK" >&2
    echo "SDK auf das pcgeos-1-sdk-v2-Verzeichnis setzen." >&2
    exit 2
fi
mkdir -p "$HERE/out"
python3 "$HERE/tools/build_icon.py" "$HERE/icon/icon_sokoban.pcx" "$HERE/out/icon"
# ---- deutsch: Sokoban -----------------------------------------------------
: > "$HERE/app/lang.inc"
(cd "$SDK" && perl sdk.pl check --project "$HERE/app" && perl sdk.pl build --project "$HERE/app" >/dev/null)
# Hilfetext und Formatlaeufe fuer das echte Hilfefenster (Chunks 0x8a/0x8e).
GA_LANG=de python3 "$HERE/tools/gen_helptext.py" 8a 8e "$HERE/out"
SDK="$SDK" perl "$HERE/tools/postbuild.pl" \
    "$SDK/build/sokoban/sokoban.geo" "$HERE/out/SOKOBAN.GEO" "$HERE/out/icon" 640 470 de
echo "Gebaut: $HERE/out/SOKOBAN.GEO"

# ---- englisch: Sokoban EN -------------------------------------------------
EN="$HERE/out/app_en"
rm -rf "$EN"
mkdir -p "$EN" "$HERE/out/en"
cp "$HERE"/app/*.nasm "$HERE"/app/*.inc "$EN"/
echo '%define LANG_EN 1' > "$EN/lang.inc"
sed -e 's/"name": "sokoban"/"name": "sokobaen"/' \
    -e 's/"long_name": "Sokoban"/"long_name": "Sokoban EN"/' \
    -e 's/"token": "SKBN"/"token": "SKBE"/' "$HERE/app/project.json" > "$EN/project.json"
(cd "$SDK" && perl sdk.pl check --project "$EN" && perl sdk.pl build --project "$EN" >/dev/null)
GA_LANG=en python3 "$HERE/tools/gen_helptext.py" 8a 8e "$HERE/out/en"
SDK="$SDK" perl "$HERE/tools/postbuild.pl" \
    "$SDK/build/sokobaen/sokobaen.geo" "$HERE/out/en/SOKOBAEN.GEO" "$HERE/out/icon" 640 470 en
echo "Gebaut: $HERE/out/en/SOKOBAEN.GEO"
