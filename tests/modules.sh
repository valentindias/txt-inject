#!/bin/zsh
# Essaie les sorties, la source NDI, le contenu automatique et la session.
set -e
cd "${0:A:h}/.."; D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
App/natif/compiler.sh "$D/natif" & a=$!
clang -c -I App/natif tests/ndi_envoi.c -o "$D/envoi.o"; wait $a
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14 -import-objc-header App/natif/Pont.h -o "$D/essai" \
  Sources/{Codage,Pages,Emetteur,Signal}.swift App/{Modele,Theme,Rendu,Colorier,Langues,Ecriture,ImageTeletexte,Sorties,ContenuAuto,Mires,ModelePi}.swift tests/EssaiModules.swift \
  "$D"/natif/*.o "$D/envoi.o" -lc++ 2>&1 | grep -A3 error && exit 1 || true
"$D/essai" "$D" "$PWD"
