#!/bin/zsh
# Sur le Mac : envoie des pages au Raspberry Pi.  pi/emettre.sh utilisateur@adresse fichiers…
# Ctrl-C pour arrêter.
set -e -o pipefail
[[ $# -ge 2 ]] || { echo "Usage : $0 utilisateur@adresse fichiers .t42/.tti…"; exit 2; }
CIBLE="$1"; shift
OUTIL="${0:A:h}/../build/txt-inject"
"$OUTIL" liste "$@"
ssh "$CIBLE" 'sudo -n true && test -x ~/raspi-teletext/teletext' || { echo "Pi injoignable, installer.sh pas encore lancé, ou sudo demande un mot de passe."; exit 1; }
"$OUTIL" emettre "$@" | ssh "$CIBLE" 'sudo -n ~/raspi-teletext/teletext -'
