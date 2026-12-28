// Source NDI d'essai : une image unie, 25 fois par seconde.
#include "ndi/Processing.NDI.Lib.h"
#include <dlfcn.h>
#include <stdlib.h>
#include <unistd.h>
int essai_ndi(const char *nom, int images) {
    void *h = dlopen("/usr/local/lib/libndi.dylib", RTLD_NOW | RTLD_LOCAL); if (!h) return 0;
    const NDIlib_v5 *l = ((const NDIlib_v5 *(*)(void))dlsym(h, "NDIlib_v5_load"))();
    NDIlib_send_create_t c = { nom, NULL, true, false };
    NDIlib_send_instance_t s = l->send_create(&c); if (!s) return 0;
    unsigned char *p = malloc(640 * 360 * 4);
    for (int i = 0; i < 640 * 360; i++) { p[i * 4] = 0; p[i * 4 + 1] = 255; p[i * 4 + 2] = 0; p[i * 4 + 3] = 255; }
    NDIlib_video_frame_v2_t v = { 0 };
    v.xres = 640; v.yres = 360; v.FourCC = NDIlib_FourCC_type_BGRX; v.frame_rate_N = 25; v.frame_rate_D = 1; v.picture_aspect_ratio = 16.f / 9;
    v.frame_format_type = NDIlib_frame_format_type_progressive; v.timecode = NDIlib_send_timecode_synthesize; v.p_data = p; v.line_stride_in_bytes = 640 * 4;
    for (int i = 0; i < images; i++) l->send_send_video_v2(s, &v);
    l->send_destroy(s); free(p); return 1;
}
