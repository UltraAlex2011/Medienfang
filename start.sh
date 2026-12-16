#!/bin/sh
# Open Medienfang, optionally with the address of a page. First ask the
# running shell (host file, Werkstatt/Doku/Vertrag.md) - then the program
# appears in its style, in the A-Shell in the notch. If there is no shell,
# its own window.
ID=medienfang
HIER="$(dirname "$(realpath "$0")")"
ARG="$1"   # an address, not a path: pass it on unchanged
GAST="${XDG_RUNTIME_DIR:-/tmp}/programm-gastgeber"
if [ -r "$GAST" ]; then
    oeffnen="$(sed -n 's/^oeffnen=//p' "$GAST")"
    # Answer "true" = the shell knows the program and shows it
    # shellcheck disable=SC2086 # command with its arguments, paths without spaces
    [ -n "$oeffnen" ] && [ "$($oeffnen "$ID" "$ARG" 2>/dev/null)" = true ] && exit 0
fi
export PROGRAMM_ARGUMENT="$ARG"
QS="$HOME/.config/quickshell/scripts/qs"
[ -x "$QS" ] || QS=quickshell
exec "$QS" -p "$HIER/fenster" -d
