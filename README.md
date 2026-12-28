# TXT-INJECT

Pendant de TXT-DIRECT : fabrique un signal contenant du télétexte.

**État : app complète et moteur en ligne de commande. Sorties Raspberry Pi et Blackmagic programmées, jamais essayées avec le matériel ni sur un téléviseur.**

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
`Modele.swift` (état, simulation, éditeur, sous-titres), `Interface.swift` (fenêtre, 5 onglets), `Colorier.swift` (pinceau, gomme, frappe en couleur, effets), `Ecriture.swift` (texte en 5 tailles), `ImageTeletexte.swift` (image → mosaïque), `Langues.swift` (fr, en, pt, es, de), `Sorties.swift` (liaison SSH avec le Pi, images SDI, réception NDI), `ContenuAuto.swift` (actualités et sport en RSS, météo Open-Meteo, programmes XMLTV), `Mires.swift`, `natif/` (ponts C pour NDI et DeckLink), `Theme.swift` et `Rendu.swift` (repris de TXT-DIRECT). Essais : `tests/app.sh` (éditeur, fichiers, langues) et `tests/modules.sh` (faux Pi, source NDI locale, vidéo, contenu automatique, session). La simulation fait passer les vrais paquets du moteur dans un téléviseur virtuel ; rien ne sort du Mac.

Session (pages et réglages) enregistrée toutes les 3 s dans `~/Library/Application Support/TXT-INJECT/session.json`.

## À faire
Essais avec le Pi, l'UltraStudio et un téléviseur. Son en SDI.
