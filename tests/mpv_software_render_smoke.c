// Real CPU pixel output, with no display server or GL context.
#define _POSIX_C_SOURCE 200809L
#include <mpv/client.h>
#include <mpv/render.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <string.h>

static void check(int rc, const char *label) {
    if (rc < 0) { fprintf(stderr, "%s: %s\n", label, mpv_error_string(rc)); exit(1); }
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    mpv_handle *core = mpv_create();
    if (!core) return 1;
    check(mpv_set_option_string(core, "config", "no"), "config");
    check(mpv_set_option_string(core, "vo", "libmpv"), "vo");
    check(mpv_set_option_string(core, "ao", "null"), "ao");
    check(mpv_set_option_string(core, "hwdec", "no"), "hwdec");
    check(mpv_set_option_string(core, "pause", "yes"), "pause");
    check(mpv_initialize(core), "initialize");
    mpv_render_context *ctx = NULL;
    mpv_render_param init[] = {
        {MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_SW}, {0, NULL}
    };
    check(mpv_render_context_create(&ctx, core, init), "software context");
    const char *load[] = {"loadfile", argv[1], NULL};
    check(mpv_command(core, load), "load");
    int size[2] = {320, 180};
    size_t stride = 1280;
    size_t count = stride * (size_t)size[1];
    unsigned char *pixels = NULL;
    if (posix_memalign((void **)&pixels, 64, count)) return 1;
    memset(pixels, 0, count);
    int block = 0;
    mpv_render_param frame[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size},
        {MPV_RENDER_PARAM_SW_FORMAT, (void *)"bgr0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride},
        {MPV_RENDER_PARAM_SW_POINTER, pixels},
        {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
        {0, NULL}
    };
    int colorful = 0, loaded = 0;
    double deadline = now() + 12;
    while (now() < deadline && !colorful) {
        mpv_event *event;
        do {
            event = mpv_wait_event(core, 0);
            if (event->event_id == MPV_EVENT_FILE_LOADED) loaded = 1;
            if (event->event_id == MPV_EVENT_SHUTDOWN) return 1;
            if (event->event_id == MPV_EVENT_END_FILE) {
                fprintf(stderr, "Unexpected EOF before rendered frame\n");
                return 1;
            }
        } while (event->event_id != MPV_EVENT_NONE);
        uint64_t flags = mpv_render_context_update(ctx);
        if (flags & MPV_RENDER_UPDATE_FRAME) {
            check(mpv_render_context_render(ctx, frame), "render");
            // The unused fourth byte is deliberately ignored. A real
            // test-pattern frame has many non-gray pixels.
            int samples = 0;
            for (size_t i = 0; i < count; i += 4) {
                if (abs((int)pixels[i] - (int)pixels[i+2]) > 20) samples++;
            }
            if (samples > 100) colorful = 1;
        }
        struct timespec delay = {0, 33000000};
        nanosleep(&delay, NULL);
    }
    mpv_render_context_free(ctx);
    mpv_terminate_destroy(core);
    free(pixels);
    if (!loaded || !colorful) { fprintf(stderr, "No decoded color frame\n"); return 1; }
    puts("Software render API: real non-gray pixels, no OpenGL, ordered teardown passed");
    return 0;
}
