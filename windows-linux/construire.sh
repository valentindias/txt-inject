#!/bin/zsh
# Construit TXT-INJECT pour Windows et Linux (x64) depuis un Mac → build/publication/
# PACKAGER permet d'indiquer un electron-packager déjà installé.
set -e
W="${0:A:h}"; R="$W/.."; B="$R/build/paquets"; O="$R/build/publication"; EL=45.8.2
P=(${=PACKAGER:-npx --yes @electron/packager@20})
rm -rf "$B"; mkdir -p "$B" "$O"
cp "$R/App/bedstead.otf" "$R/exemples/demo.tti" "$W/app/"
construire() { "${P[@]}" "$W/app" TXT-INJECT --platform=$1 --arch=x64 --electron-version=$EL --out="$B/$1" --overwrite --asar --app-copyright="TXT-INJECT" --ignore='^/node_modules' "${@:2}" >/dev/null; D="$B/$1/TXT-INJECT"; mv "$B/$1/TXT-INJECT-$1-x64" "$D"
  mkdir -p "$D/pi" "$D/exemples"; cp "$R"/pi/*.sh "$D/pi/"; cp "$R/exemples/demo.tti" "$D/exemples/"; cp "$R/LICENCES-TIERCES.md" "$W/fichiers/LISEZMOI.txt" "$D/"; }
( construire win32 --icon="$W/app/icon.ico" --win32metadata.CompanyName=TXT-INJECT --win32metadata.FileDescription=TXT-INJECT
  sed -i '' $'s/$/\r/' "$D/LISEZMOI.txt"; rm -f "$O/TXT-INJECT-Windows-x64.zip"; cd "$B/win32"; zip -qrX "$O/TXT-INJECT-Windows-x64.zip" TXT-INJECT ) & A=$!
( construire linux --executable-name=txt-inject-bin
  cp "$W"/fichiers/{txt-inject,installer-menu.sh} "$W/app/icon.png" "$D/"; chmod +x "$D"/{txt-inject,txt-inject-bin,installer-menu.sh} "$D"/pi/*.sh
  cd "$B/linux"; COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --uname root --gname root -czf "$O/TXT-INJECT-Linux-x64.tar.gz" TXT-INJECT ) & L=$!
wait $A; wait $L; ls -la "$O"
