#!/bin/sh
# Add Medienfang to the start menu (app launcher). The entry is written here
# with the real path, so nothing is hard-wired to one computer.
# Run by "werkstatt.py einrichten", safe to run any number of times.
HIER="$(dirname "$(realpath "$0")")"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$APPS"
cat > "$APPS/medienfang.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Medienfang
GenericName=Download images and videos
Comment=Load a page, pick images and videos, download them
Keywords=Media;Images;Pictures;Videos;Download;Page;Website;
Exec="$HIER/start.sh" %u
Icon=folder-download
Terminal=false
Categories=Network;
DESKTOP
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" 2>/dev/null
exit 0
