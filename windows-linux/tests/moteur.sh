#!/bin/zsh
# Compare le moteur Windows/Linux à celui de l'app Mac. « --glyphes » refait aussi app/glyphes.json.
# La référence du code Mac est gardée dans build/ et refaite dès qu'un fichier Swift change.
set -e
cd "${0:A:h}/../.."; R=build/reference; mkdir -p $R
S=(Sources/{Codage,Pages,Emetteur,Signal}.swift App/{Theme,Rendu,Colorier,Langues,Ecriture,ImageTeletexte,ContenuAuto}.swift)
construire() { swiftc -import-objc-header App/natif/Pont.h -swift-version 5 -parse-as-library -target arm64-apple-macos14 -o "$R/$2" $S "$1" 2>&1 | grep error: && exit 1 || true; }
cp App/bedstead.otf $R/
E1=$(cat $S windows-linux/tests/Reference.swift exemples/demo.tti | shasum)
if [[ ! -s $R/reference.json || "$(cat $R/empreinte 2>/dev/null)" != "$E1" ]]; then construire windows-linux/tests/Reference.swift reference; $R/reference exemples/demo.tti > $R/reference.json; echo "$E1" > $R/empreinte; fi &
[[ "$1" == --glyphes ]] && { construire windows-linux/outils/glyphes.swift glyphes; $R/glyphes > windows-linux/app/glyphes.json; }
wait
node windows-linux/tests/moteur.js $R/reference.json exemples/demo.tti
