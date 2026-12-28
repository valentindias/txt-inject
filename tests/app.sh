#!/bin/zsh
# Essaie l'éditeur, les fichiers, les sous-titres et la simulation, sans fenêtre.
set -e
cd "${0:A:h}/.."; D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
App/natif/compiler.sh "$D/natif"
swiftc -import-objc-header App/natif/Pont.h -swift-version 5 -parse-as-library -target arm64-apple-macos14 -o "$D/essai" \
  Sources/{Codage,Pages,Emetteur,Signal}.swift App/{Modele,Theme,Rendu,Colorier,Langues,Ecriture,ImageTeletexte,Sorties,ContenuAuto,Mires,ModelePi}.swift tests/EssaiApp.swift "$D"/natif/*.o -lc++ 2>&1 | grep error && exit 1 || true
cp exemples/demo.tti App/bedstead.otf "$D/"; "$D/essai"
