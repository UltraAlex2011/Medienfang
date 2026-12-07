#!/bin/sh
# Medienfang ins Startmenue (App-Launcher) eintragen. Der Eintrag wird hier
# mit dem echten Pfad geschrieben, damit nichts auf einen Rechner verdrahtet
# ist. Laeuft von "werkstatt.py einrichten" aus, darf beliebig oft laufen.
HIER="$(dirname "$(realpath "$0")")"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$APPS"
cat > "$APPS/medienfang.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Medienfang
GenericName=Bilder und Videos herunterladen
Comment=Seite laden, Bilder und Videos auswählen, herunterladen
Keywords=Medienempfänger;Bilder;Videos;Download;Herunterladen;Seite;
Exec="$HIER/start.sh" %u
Icon=folder-download
Terminal=false
Categories=Network;
DESKTOP
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" 2>/dev/null
exit 0
