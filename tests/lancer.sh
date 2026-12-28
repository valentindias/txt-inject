#!/bin/zsh
# Recompile le moteur, puis utilise le Python et numpy livrés dans TXT-DIRECT.app
"${0:A:h}/../build.sh" || exit 1
D=/Applications/TXT-DIRECT.app/Contents/Resources/decoder
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$D/site-packages" exec "$D/python/bin/python3" "${0:A:h}/verifier.py"
