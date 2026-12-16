#!/bin/sh
# Python from the frozen runtime (scripts/laufzeit-einfrieren.py).
# All of the shell's helper scripts run through this - a Python update on Arch
# (new version, removed modules) does not touch them. Without a runtime,
# the system python3.
LZ="$HOME/.local/share/quickshell-laufzeit/aktuell"
# The loader lives in different places per distro (Arch /usr/lib, Gentoo /lib64).
# QS_OHNE_LAUFZEIT=1 (install.sh sets this outside of Arch): the frozen
# Arch libraries don't fit every glibc.
# Outside of Arch install.sh creates this marker (also applies when the
# session doesn't know the environment variable)
[ -e "$HOME/.config/a-shell/ohne-laufzeit" ] && QS_OHNE_LAUFZEIT=1
LOADER=
for l in /usr/lib/ld-linux-x86-64.so.2 /lib64/ld-linux-x86-64.so.2 /usr/lib64/ld-linux-x86-64.so.2; do
    [ -x "$l" ] && { LOADER=$l; break; }
done
if [ -z "$QS_OHNE_LAUFZEIT" ] && [ -x "$LZ/python/bin/python3" ] && [ -n "$LOADER" ]; then
    exec "$LOADER" --library-path "$LZ/lib" "$LZ/python/bin/python3" "$@"
fi
exec python3 "$@"
