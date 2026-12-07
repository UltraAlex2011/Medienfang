#!/bin/sh
# Python aus der eingefrorenen Laufzeit (scripts/laufzeit-einfrieren.py).
# Alle Hilfsskripte der Shell laufen hierueber - ein Python-Update von Arch
# (neue Version, entfernte Module) beruehrt sie nicht. Gibt es keine
# Laufzeit, das System-python3.
LZ="$HOME/.local/share/quickshell-laufzeit/aktuell"
# Der Loader liegt je nach Distro woanders (Arch /usr/lib, Gentoo /lib64).
# QS_OHNE_LAUFZEIT=1 (install.sh setzt das ausserhalb von Arch): die
# eingefrorenen Arch-Bibliotheken passen nicht zu jeder glibc.
# install.sh legt ausserhalb von Arch diese Markierung an (gilt auch, wenn
# die Sitzung die Umgebungsvariable nicht kennt)
[ -e "$HOME/.config/a-shell/ohne-laufzeit" ] && QS_OHNE_LAUFZEIT=1
LOADER=
for l in /usr/lib/ld-linux-x86-64.so.2 /lib64/ld-linux-x86-64.so.2 /usr/lib64/ld-linux-x86-64.so.2; do
    [ -x "$l" ] && { LOADER=$l; break; }
done
if [ -z "$QS_OHNE_LAUFZEIT" ] && [ -x "$LZ/python/bin/python3" ] && [ -n "$LOADER" ]; then
    exec "$LOADER" --library-path "$LZ/lib" "$LZ/python/bin/python3" "$@"
fi
exec python3 "$@"
