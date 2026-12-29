# TXT-INJECT

Met du télétexte dans un signal vidéo qui sort de l'ordinateur. Pendant de [TXT-DIRECT](https://github.com/valentindias/txt-direct), qui l'extrait des cassettes VHS.

*Puts teletext into a video signal leaving the computer: page editor, picture-to-mosaic, subtitles, automatic news, weather and TV guide pages. Interface in French, English, Portuguese, Spanish, German and Italian.*

## Télécharger
**[Dernière version](https://github.com/valentindias/txt-inject/releases/latest)**

| | Mac (puce Apple, macOS 14 ou plus) | Windows et Linux (x64), version d'essai |
|---|---|---|
| Éditeur, images, sous-titres, pages automatiques, simulation | oui | oui |
| Sortie Raspberry Pi (composite PAL) | oui | oui |
| Sortie UltraStudio Monitor 3G (SDI), source NDI | oui | non |

Mac : au premier lancement, si macOS dit que l'app est endommagée, `xattr -dr com.apple.quarantine /Applications/TXT-INJECT.app`.
Windows : « Informations complémentaires », puis « Exécuter quand même ». Linux : `./txt-inject`.

## Développement

**État : app complète et moteur en ligne de commande. La version Windows/Linux est testée sur Mac, pas encore sur ces systèmes. Sorties Raspberry Pi et Blackmagic programmées, jamais essayées avec le matériel ni sur un téléviseur.**

    ./App/build-app.sh && open build/TXT-INJECT.app

    ./build.sh
    build/txt-inject liste exemples/demo.tti
    build/txt-inject emettre exemples/demo.tti --sortie vbi --trames 500 > essai.vbi   # à ouvrir dans TXT-DIRECT
    pi/emettre.sh utilisateur@ADRESSE exemples/demo.tti                                # vers le Raspberry Pi

Sources lues : `.t42` (TXT-DIRECT, de préférence la version `-squash`) et `.tti`.

| Fichier | Rôle |
|---|---|
| `Sources/Codage.swift` | Hamming 8/4, parité, jeux nationaux |
| `Sources/Pages.swift` | pages, lecture `.t42` et `.tti`, liens Fastext |
| `Sources/Emetteur.swift` | ordre des paquets : 16 par trame, sous-pages, heure (8/30) |
| `Sources/Signal.swift` | paquet → ligne vidéo (13,5 MHz pour Blackmagic, 27 MHz pour TXT-DIRECT) |
| `tests/lancer.sh` | relit le signal avec le décodeur de TXT-DIRECT.app |

## Sorties
- **Raspberry Pi** à sortie composite (1 avec 512 Mo, 2, 3, 4, Zero, Zero W, Zero 2 W ; pas les 400, 500 et 5) : `pi/installer.sh` (sur le Pi, Raspberry Pi OS Lite) puis `pi/emettre.sh` (sur le Mac). Utilise la [proposition n° 45](https://github.com/ali1234/raspi-teletext/pull/45) de raspi-teletext (GPL, programme séparé), version figée. L'auteur l'annonce pour les Pi 3 et 4 ; les autres suivent la [documentation officielle](https://www.raspberrypi.com/documentation/computers/config_txt.html) mais restent à essayer. Peut couper le HDMI (toujours sur le Pi 4). L'app lit le modèle à la connexion. L'app s'y connecte par SSH avec une clé (`ssh-copy-id`) et n'envoie que le télétexte. Pas encore essayé.
- **Blackmagic** (`App/natif/decklink.cpp`) : PAL 625i en SDI, image et lignes 7-22 / 320-335 (`bmdVideoOutputVANC`), sans son. Demande Desktop Video. Matériel visé : UltraStudio Monitor 3G, puis convertisseur SDI → composite conservant ces lignes (à trouver). En-têtes du SDK DeckLink 12.0 dans `App/natif/decklink/`.

## App (`App/`)
`Modele.swift` (état, simulation, éditeur, sous-titres), `Interface.swift` (fenêtre, 5 onglets), `Colorier.swift` (pinceau, gomme, frappe en couleur, effets), `Ecriture.swift` (texte en 5 tailles), `ImageTeletexte.swift` (image → mosaïque), `Langues.swift` (fr, en, pt, es, de, it), `Sorties.swift` (liaison SSH avec le Pi, images SDI, réception NDI), `ContenuAuto.swift` (actualités et sport en RSS, météo Open-Meteo, programmes XMLTV), `Mires.swift`, `natif/` (ponts C pour NDI et DeckLink), `Theme.swift` et `Rendu.swift` (repris de TXT-DIRECT). Essais : `tests/app.sh` (éditeur, fichiers, langues) et `tests/modules.sh` (faux Pi, source NDI locale, vidéo, contenu automatique, session). La simulation fait passer les vrais paquets du moteur dans un téléviseur virtuel ; rien ne sort du Mac.

Session (pages et réglages) enregistrée toutes les 3 s dans `~/Library/Application Support/TXT-INJECT/session.json`.

## Windows et Linux (`windows-linux/`)
Application Electron, portage du code Swift. `app/moteur.js` (pages, paquets), `dessin.js` (éditeur, images), `auto.js`, `liaison.js` (Pi), `renderer.js` (interface). `langues.json` et `glyphes.json` sont produits depuis l'app Mac par `outils/`.

    windows-linux/tests/moteur.sh                              # compare le moteur à celui du Mac, octet par octet
    windows-linux/tests/interface.sh <electron> <dossier>      # vrais clics et vraie frappe, faux Pi
    windows-linux/construire.sh                                # paquets dans build/publication/

## Publier une version
1. Changer le numéro dans `App/build-app.sh` et `windows-linux/app/package.json`.
2. Après une modification de l'app Mac, la reporter dans `windows-linux/app/`, puis relancer `windows-linux/outils/extraire-langues.py` si des textes ont changé.
3. Lancer tous les essais : `tests/lancer.sh`, `tests/app.sh`, `tests/modules.sh`, `windows-linux/tests/moteur.sh`, `windows-linux/tests/interface.sh`.
4. Construire : `App/build-app.sh` et `windows-linux/construire.sh`. Le zip Mac contient l'app, `pi/`, `exemples/` et `LICENCES-TIERCES.md`.
5. Joindre les trois archives et `SHA256SUMS.txt` à la version GitHub.

## À faire
État détaillé et suite du travail : `REPRISE.md`.

Essais sous Windows et Linux, essais avec le Pi, l'UltraStudio et un téléviseur. Son en SDI.
