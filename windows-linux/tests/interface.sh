#!/bin/zsh
# Essaie l'interface, les quatre parties en même temps. $1 = programme electron, $2 = dossier des captures.
cd "${0:A:h}/.."; r=0; for p in editeur sorties langues reseau; do "$1" tests/interface.js "$2/$p" $p > "$2-$p.txt" 2>&1 & done
wait; for p in editeur sorties langues reseau; do echo "── $p"; grep -E -A6 '✓|✗|ÉCHECS|PASSE' "$2-$p.txt" | grep -v '^--'; grep -q 'TOUT PASSE' "$2-$p.txt" || r=1; done; exit $r
