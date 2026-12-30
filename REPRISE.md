# Point de reprise — 30 décembre 2026

Version publiée : **1.1** (Mac, Windows, Linux). `main` est à jour, rien en attente.

## Machines
- **TXT-INJECT** se compile sur le MacBook (Mac, Windows et Linux). Étapes : « Publier une version » dans `README.md`.
- **TXT-DIRECT** se compile sur le Mac Mini.
- **Mac Mini** (relevé le 30 décembre) : sources dans `~/Desktop/txt-inject`, app 1.1 dans `~/Applications` (elle démarre).
  La construction de TXT-INJECT n'y a pas encore été essayée.
- **Blackmagic sur le Mac Mini** : Desktop Video 15.1 installé, pilotes activés (MacBook : 14.2.1). Le boîtier branché est un
  **UltraStudio Recorder 3G** : entrées seulement, il ne peut pas émettre. Pour la sortie, brancher l'UltraStudio Monitor 3G
  et vérifier d'abord qu'il est détecté.

## Fait dans la 1.1
- Italien, sixième langue. `tr(...)` prend 6 textes : fr, en, pt, es, de, it. Tout nouveau texte doit les avoir tous, puis
  relancer `windows-linux/outils/extraire-langues.py`. Traduction pas encore relue par un italophone.
- Une nouvelle page créée en italien prend le jeu de caractères télétexte italien (à è é ì ò ù).

## À faire
1. **Premier essai avec un Raspberry Pi 4 et un téléviseur (à faire en premier)** : aucune sortie n'a encore été essayée avec du vrai matériel.
   Il faut un Pi sous Raspberry Pi OS Lite, un câble jack 3,5 mm vers composite et un téléviseur avec télétexte.
2. Lancer les versions Windows et Linux sur de vrais PC : leurs essais n'ont tourné que sur Mac.
3. UltraStudio Monitor 3G : trouver un convertisseur SDI vers composite qui conserve les lignes du télétexte.
4. Émission d'Antiope : le décodeur et un générateur de signal sont dans la branche `antiope` de `txt-direct` (`ANTIOPE.md`).
   À faire une fois le décodeur validé sur une vraie
   capture. Débit différent (6,203125 Mbit/s) : sortie par le Pi à étudier.
5. Choisir la licence du dépôt.

## Pièges
- Juste après une publication, le lien `releases/latest` peut servir l'ancienne version quelques minutes.
- `gh release edit --target` : donner `main` ou l'identifiant complet du commit.
