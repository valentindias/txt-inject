#!/bin/bash
# À lancer SUR le Raspberry Pi (Raspberry Pi OS Lite, sans bureau) : bash installer.sh
# Modèles : Pi 1 (512 Mo), 2, 3, 4, Zero, Zero W, Zero 2 W. Pas les Pi 400, 500 et 5.
# Active la sortie composite PAL et compile l'émetteur de télétexte.
# ATTENTION : la sortie HDMI peut être coupée (toujours sur le Pi 4) après le redémarrage. Garder l'accès SSH.
set -euo pipefail
CONFIG="${CONFIG:-/boot/firmware/config.txt}"
[ -f "$CONFIG" ] || CONFIG=/boot/config.txt
# Version de raspi-teletext pour les systèmes récents, annoncée compatible Pi 3 et Pi 4 (proposition n° 45, pas encore intégrée au projet d'origine)
DEPOT=https://github.com/itewreed/raspi-teletext.git
VERSION=c23ef96ae08f4abcaa1e11cd2bcc74333050c58f

# Lit la configuration sur l'entrée standard, écrit la nouvelle sur la sortie.
configurer() {
  awk '
    /^[ \t]*dtoverlay=vc4-kms-v3d([,\r]|$)/ { if (!v) { print "dtoverlay=vc4-kms-v3d,composite"; v = 1 }; next }
    /^[ \t]*enable_tvout=/ { next }
    { print }
    END { print "\n[all]"; if (!v) print "dtoverlay=vc4-kms-v3d,composite"; print "enable_tvout=1" }'
}
if [ "${1:-}" = --essai ]; then configurer; exit; fi

compatible() {
  case "$1" in
    *"Pi 5"*|*"Pi 400"*|*"Pi 500"*|*"Module 5"*) return 1;;
    *"Raspberry Pi"*) return 0;;
  esac
  return 1
}
if [ "${1:-}" = --modele ]; then compatible "$2"; exit; fi
MODELE="$(tr -d '\0' < /proc/device-tree/model)"
compatible "$MODELE" || { echo "$MODELE : pas de sortie composite utilisable. Prends un Pi 1 à 4 ou un Zero."; exit 1; }
# le pilote graphique refuse de se charger avec 256 Mo
[ "$(awk '/^MemTotal/ { print $2 }' /proc/meminfo)" -gt 300000 ] || { echo "$MODELE : il faut au moins 512 Mo de mémoire."; exit 1; }
echo "✓ $MODELE"
sudo apt-get update
sudo apt-get install -y git build-essential pkg-config libdrm-dev
if [ ! -d "$HOME/raspi-teletext" ]; then git clone "$DEPOT" "$HOME/raspi-teletext"; fi
cd "$HOME/raspi-teletext"
git checkout -q "$VERSION"
make RENDER=kms teletext

if ! grep -q '^enable_tvout=1' "$CONFIG" || ! grep -q '^dtoverlay=vc4-kms-v3d,composite' "$CONFIG"; then
  SAUVEGARDE="$CONFIG.avant-txt-inject"
  [ -f "$SAUVEGARDE" ] || sudo cp "$CONFIG" "$SAUVEGARDE"
  configurer < "$SAUVEGARDE" > /tmp/config-txt-inject
  sudo cp /tmp/config-txt-inject "$CONFIG"
  echo "✓ $CONFIG modifié (original : $SAUVEGARDE)"
fi
echo "✓ Terminé. Redémarre le Pi : sudo reboot"
echo "  Essai sans le Mac : sudo ~/raspi-teletext/teletext   puis touche TEXTE de la télécommande, page 100"
