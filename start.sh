#!/bin/sh
# Medienfang oeffnen, optional mit der Adresse einer Seite. Zuerst die
# laufende Shell fragen (Gastgeber-Datei, Werkstatt/Doku/Vertrag.md) - dann
# erscheint das Programm in ihrem Stil, in der A-Shell in der Notch. Gibt es
# keine Shell, eigenes Fenster.
ID=medienfang
HIER="$(dirname "$(realpath "$0")")"
ARG="$1"   # eine Adresse, kein Pfad: unveraendert weitergeben
GAST="${XDG_RUNTIME_DIR:-/tmp}/programm-gastgeber"
if [ -r "$GAST" ]; then
    oeffnen="$(sed -n 's/^oeffnen=//p' "$GAST")"
    # Antwort "true" = die Shell kennt das Programm und zeigt es
    # shellcheck disable=SC2086 # Befehl samt Argumenten, Pfade ohne Leerzeichen
    [ -n "$oeffnen" ] && [ "$($oeffnen "$ID" "$ARG" 2>/dev/null)" = true ] && exit 0
fi
export PROGRAMM_ARGUMENT="$ARG"
QS="$HOME/.config/quickshell/scripts/qs"
[ -x "$QS" ] || QS=quickshell
exec "$QS" -p "$HIER/fenster" -d
