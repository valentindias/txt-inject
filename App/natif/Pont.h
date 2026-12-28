// Fonctions C appelées par l'app Swift : réception NDI et sortie Blackmagic.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// --- NDI (bibliothèque chargée à la demande, non fournie avec l'app)
int ndi_present(void);
int ndi_sources(char *noms, int taille);                    // un nom par ligne ; renvoie leur nombre
void *ndi_ouvrir(const char *nom);
// 1 = image reçue (BGRA/BGRX, à rendre avec ndi_rendre), 0 = rien dans le délai
int ndi_image(void *r, int ms, const uint8_t **pixels, int *l, int *h, int *pas, float *rapport);
void ndi_rendre(void *r);
void ndi_fermer(void *r);

// --- Blackmagic DeckLink / UltraStudio, PAL 625i en SDI
int dl_liste(char *noms, int taille);                       // -1 = pilote absent
// Remplit une image 720 × 576 en UYVY et `lignes` lignes invisibles par trame (trame 1 puis trame 2), 1440 octets chacune.
typedef void (*dl_remplir)(void *contexte, uint8_t *image, int pas, uint8_t *vbi, int lignes);
void *dl_ouvrir(int rang, dl_remplir remplir, void *contexte, char *erreur, int taille);
int dl_lignes(void *s);                                     // lignes invisibles utilisables par trame (16 au plus)
int dl_retards(void *s);
void dl_fermer(void *s);
#ifdef __cplusplus
}
#endif
