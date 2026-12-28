#!/bin/sh
# Ajoute TXT-INJECT au menu des applications (pour ton compte uniquement)
D=$(dirname "$(readlink -f "$0")")
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/txt-inject.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=TXT-INJECT
Comment=Télétexte dans un signal vidéo
Exec="$D/txt-inject"
Icon=$D/icon.png
Categories=AudioVideo;Video;
Terminal=false
DESK
echo "TXT-INJECT ajouté au menu des applications."
