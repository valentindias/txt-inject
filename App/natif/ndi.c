#include "Pont.h"
#include "ndi/Processing.NDI.Lib.h"
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

static const NDIlib_v5 *lib;
static NDIlib_find_instance_t chercheur;
static pthread_once_t une = PTHREAD_ONCE_INIT;
static pthread_mutex_t verrou = PTHREAD_MUTEX_INITIALIZER;

static void charger(void) {
    const char *l[] = { "/usr/local/lib/libndi.dylib", "/Library/NDI SDK for Apple/lib/macOS/libndi.dylib",
                        "/Applications/NDI Launcher.app/Contents/Frameworks/libndi.dylib", "/usr/local/lib/libndi.4.dylib" };
    for (int i = 0; i < 4 && !lib; i++) {
        void *h = dlopen(l[i], RTLD_NOW | RTLD_LOCAL);
        if (!h) continue;
        const NDIlib_v5 *(*f)(void) = (const NDIlib_v5 *(*)(void))dlsym(h, "NDIlib_v5_load");
        const NDIlib_v5 *x = f ? f() : NULL;
        if (x && x->initialize()) lib = x; else dlclose(h);
    }
}
int ndi_present(void) { pthread_once(&une, charger); return lib != NULL; }

int ndi_sources(char *noms, int taille) {
    noms[0] = 0;
    if (!ndi_present()) return 0;
    pthread_mutex_lock(&verrou);
    if (!chercheur) { NDIlib_find_create_t c = { true, NULL, NULL }; chercheur = lib->find_create_v2(&c); }
    uint32_t n = 0; int k = 0;
    if (chercheur) {
        const NDIlib_source_t *s = lib->find_get_current_sources(chercheur, &n);
        for (uint32_t i = 0; i < n; i++) if (strlen(noms) + strlen(s[i].p_ndi_name) + 2 < (size_t)taille) { strcat(noms, s[i].p_ndi_name); strcat(noms, "\n"); k++; }
    }
    pthread_mutex_unlock(&verrou);
    return k;
}

typedef struct { NDIlib_recv_instance_t r; NDIlib_video_frame_v2_t v; int pleine; } recepteur;
void *ndi_ouvrir(const char *nom) {
    if (!ndi_present()) return NULL;
    NDIlib_recv_create_v3_t c; memset(&c, 0, sizeof c);
    c.source_to_connect_to.p_ndi_name = nom; c.color_format = NDIlib_recv_color_format_BGRX_BGRA;
    c.bandwidth = NDIlib_recv_bandwidth_highest; c.allow_video_fields = false; c.p_ndi_recv_name = "TXT-INJECT";
    NDIlib_recv_instance_t i = lib->recv_create_v3(&c);
    if (!i) return NULL;
    recepteur *r = calloc(1, sizeof *r); r->r = i; return r;
}
int ndi_image(void *p, int ms, const uint8_t **pixels, int *l, int *h, int *pas, float *rapport) {
    recepteur *r = p; ndi_rendre(p);
    if (lib->recv_capture_v2(r->r, &r->v, NULL, NULL, (uint32_t)ms) != NDIlib_frame_type_video) return 0;
    r->pleine = 1;
    if (!r->v.p_data || (r->v.FourCC != NDIlib_FourCC_type_BGRA && r->v.FourCC != NDIlib_FourCC_type_BGRX)) { ndi_rendre(p); return 0; }
    *pixels = r->v.p_data; *l = r->v.xres; *h = r->v.yres; *pas = r->v.line_stride_in_bytes;
    *rapport = r->v.picture_aspect_ratio > 0 ? r->v.picture_aspect_ratio : (float)r->v.xres / (float)r->v.yres;
    return 1;
}
void ndi_rendre(void *p) { recepteur *r = p; if (r->pleine) { lib->recv_free_video_v2(r->r, &r->v); r->pleine = 0; } }
void ndi_fermer(void *p) { recepteur *r = p; ndi_rendre(p); lib->recv_destroy(r->r); free(r); }
