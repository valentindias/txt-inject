#!/bin/zsh
# Remplace ssh pendant les essais : répond comme le Pi et garde les paquets reçus.
m() { echo "TXT-INJECT-MODELE:$1"; }
for a in "$@"; do case "$a" in *@cinq) m 'Raspberry Pi 5 Model B Rev 1.0'; exit 5;; *@trois) m 'Raspberry Pi 3 Model B Plus Rev 1.3';; *@absent) exit 3;; *@motdepasse) exit 4;; *@refus) echo "Permission denied (publickey)." >&2; exit 255;; *@coupe) echo TXT-INJECT-PRET; sleep 0.6; exit 255;; esac; done
echo TXT-INJECT-PRET
[[ "${@[-1]}" == *"teletext -"* ]] && exec cat > "$TXI_PAQUETS"
exit 0
