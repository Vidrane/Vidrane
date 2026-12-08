// Real libmpv client API test on the Linux CI runner. This exercises the
// headless decoder, not the pinned iOS MPVKit/OpenGL renderer.
#define _POSIX_C_SOURCE 200809L
#include <mpv/client.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static void require(int condition, const char *message) {
    if (!condition) { fprintf(stderr, "%s\n", message); exit(1); }
}

static void check(int result, const char *operation) {
    if (result < 0) {
        fprintf(stderr, "%s: %s\n", operation, mpv_error_string(result));
        exit(1);
    }
}

static double monotonic(void) {
    struct timespec ts;
    require(clock_gettime(CLOCK_MONOTONIC, &ts) == 0, "monotonic clock");
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static void option(mpv_handle *p, const char *key, const char *value) {
    check(mpv_set_option_string(p, key, value), key);
}

static void wait_event(mpv_handle *p, mpv_event_id wanted, int end_reason) {
    double deadline = monotonic() + 15;
    while (monotonic() < deadline) {
        mpv_event *event = mpv_wait_event(p, 0.1);
        if (event->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = event->data;
            require(end != NULL, "missing end-file payload");
            require(wanted == MPV_EVENT_END_FILE && (int)end->reason == end_reason,
                    "unexpected end-file reason");
            if (end_reason == MPV_END_FILE_REASON_ERROR)
                require(end->error < 0, "missing decoder error");
            return;
        }
        require(event->event_id != MPV_EVENT_SHUTDOWN, "unexpected shutdown");
        if (event->event_id == wanted) return;
    }
    fprintf(stderr, "Timed out waiting for event %d\n", (int)wanted);
    exit(1);
}

static int64_t integer(mpv_handle *p, const char *key) {
    int64_t value = 0;
    check(mpv_get_property(p, key, MPV_FORMAT_INT64, &value), key);
    return value;
}

static double position(mpv_handle *p) {
    double value = -1;
    if (mpv_get_property(p, "time-pos", MPV_FORMAT_DOUBLE, &value) < 0)
        return -1;
    return value;
}

static void set_paused(mpv_handle *p, int paused) {
    check(mpv_set_property(p, "pause", MPV_FORMAT_FLAG, &paused), "pause");
}

static void segment_repeat(const char *media) {
    mpv_handle *p = mpv_create();
    require(p != NULL, "segment test core");
    option(p, "config", "no");
    option(p, "vo", "null");
    option(p, "ao", "null");
    option(p, "hwdec", "no");
    option(p, "pause", "yes");
    check(mpv_initialize(p), "segment initialize");
    const char *load[] = {"loadfile", media, "replace", NULL};
    check(mpv_command(p, load), "segment media load");
    wait_event(p, MPV_EVENT_FILE_LOADED, -1);
    wait_event(p, MPV_EVENT_PLAYBACK_RESTART, -1);
    double a = 0.3, b = 1.2;
    check(mpv_set_property(p, "ab-loop-a", MPV_FORMAT_DOUBLE, &a), "mark A");
    check(mpv_set_property(p, "ab-loop-b", MPV_FORMAT_DOUBLE, &b), "mark B");
    set_paused(p, 0);
    for (int pass = 0; pass < 2; pass++) {
        wait_event(p, MPV_EVENT_SEEK, -1);
        wait_event(p, MPV_EVENT_PLAYBACK_RESTART, -1);
        double actual = position(p);
        require(actual >= 0 && fabs(actual - a) <= 0.45, "A-B did not return to A");
    }
    check(mpv_set_property_string(p, "ab-loop-b", "no"), "clear B");
    check(mpv_set_property_string(p, "ab-loop-a", "no"), "clear A");
    wait_event(p, MPV_EVENT_END_FILE, MPV_END_FILE_REASON_EOF);
    mpv_terminate_destroy(p);
    puts("Real libmpv A-B repeat twice, clear and natural EOF passed");
}

static void subtitle_restart(const char *media, const char *subtitle) {
    // Reopen the same resource with a fresh core, as renderer restart does.
    // Each instance must discover the new track ID, not reuse an old ID.
    for (int pass = 0; pass < 2; pass++) {
        mpv_handle *p = mpv_create();
        require(p != NULL, "subtitle test core");
        option(p, "config", "no");
        option(p, "vo", "null");
        option(p, "ao", "null");
        option(p, "hwdec", "no");
        option(p, "pause", "yes");
        option(p, "sub-auto", "no");
        check(mpv_initialize(p), "subtitle initialize");
        const char *load[] = {"loadfile", media, "replace", NULL};
        check(mpv_command(p, load), "subtitle media load");
        wait_event(p, MPV_EVENT_FILE_LOADED, -1);
        wait_event(p, MPV_EVENT_PLAYBACK_RESTART, -1);
        int64_t before = integer(p, "track-list/count");
        const char *add[] = {"sub-add", subtitle, pass == 0 ? "select" : "auto", NULL};
        check(mpv_command(p, add), "import subtitle");
        require(integer(p, "track-list/count") == before + 1, "external subtitle count");
        int64_t external = -1;
        for (int64_t i = 0; i < before + 1; i++) {
            char key[128];
            snprintf(key, sizeof(key), "track-list/%lld/external-filename", (long long)i);
            char *path = mpv_get_property_string(p, key);
            if (path && strcmp(path, subtitle) == 0) {
                snprintf(key, sizeof(key), "track-list/%lld/id", (long long)i);
                external = integer(p, key);
            }
            mpv_free(path);
        }
        require(external > 0, "imported subtitle identity");
        if (pass == 0) require(integer(p, "sid") == external, "select on import");
        check(mpv_set_property(p, "sid", MPV_FORMAT_INT64, &external), "restore external subtitle");
        require(integer(p, "sid") == external, "restored subtitle selection");
        check(mpv_set_property_string(p, "sid", "no"), "disable subtitles");
        char *sid = mpv_get_property_string(p, "sid");
        require(sid && strcmp(sid, "no") == 0, "subtitle disabled");
        mpv_free(sid);
        mpv_terminate_destroy(p);
    }
    puts("External subtitle import, fresh-core restore and explicit disable passed");
}

int main(int argc, char **argv) {
    require(argc == 4, "expected multitrack fixture, corrupt fixture and external subtitle");
    mpv_handle *p = mpv_create();
    require(p != NULL, "mpv_create");
    option(p, "config", "no");
    option(p, "vo", "null");
    option(p, "ao", "null");
    option(p, "idle", "yes");
    option(p, "pause", "yes");
    option(p, "hwdec", "no");
    check(mpv_initialize(p), "mpv_initialize");
    const char *load[] = {"loadfile", argv[1], "replace", NULL};
    check(mpv_command(p, load), "load multitrack");
    wait_event(p, MPV_EVENT_FILE_LOADED, -1);
    wait_event(p, MPV_EVENT_PLAYBACK_RESTART, -1);
    require(integer(p, "track-list/count") == 5, "expected five embedded tracks");
    char *codec = mpv_get_property_string(p, "video-codec");
    require(codec && codec[0] != '\0', "missing codec diagnostics");
    mpv_free(codec);
    char *pixel = mpv_get_property_string(p, "video-params/pixelformat");
    require(pixel && pixel[0] != '\0', "missing pixel format diagnostics");
    mpv_free(pixel);
    // A null video output does not exercise a GPU color pipeline.
    // Query what this backend reports without claiming visual processing.
    char *hwdec = mpv_get_property_string(p, "hwdec-current");
    printf("Headless active hwdec: %s\n", hwdec ? hwdec : "unavailable");
    mpv_free(hwdec);
    int64_t japanese = -1;
    for (int64_t i = 0; i < 5; i++) {
        char key[96];
        snprintf(key, sizeof(key), "track-list/%lld/type", (long long)i);
        char *type = mpv_get_property_string(p, key);
        snprintf(key, sizeof(key), "track-list/%lld/lang", (long long)i);
        char *lang = mpv_get_property_string(p, key);
        if (type && lang && strcmp(type, "audio") == 0 && strcmp(lang, "jpn") == 0) {
            snprintf(key, sizeof(key), "track-list/%lld/id", (long long)i);
            japanese = integer(p, key);
        }
        mpv_free(type);
        mpv_free(lang);
    }
    require(japanese > 0, "Japanese audio track not found");
    check(mpv_set_property(p, "aid", MPV_FORMAT_INT64, &japanese), "select audio");
    require(integer(p, "aid") == japanese, "audio selection did not apply");
    const char *seek[] = {"seek", "0.7", "absolute+exact", NULL};
    check(mpv_command(p, seek), "exact seek");
    wait_event(p, MPV_EVENT_SEEK, -1);
    wait_event(p, MPV_EVENT_PLAYBACK_RESTART, -1);
    require(fabs(position(p) - 0.7) <= 0.25, "seek target mismatch");
    const double before = position(p);
    struct timespec delay = {0, 300000000};
    nanosleep(&delay, NULL);
    require(fabs(position(p) - before) <= 0.15, "paused clock advanced");
    double rate = 2.0;
    check(mpv_set_property(p, "speed", MPV_FORMAT_DOUBLE, &rate), "speed");
    double actual = 0;
    check(mpv_get_property(p, "speed", MPV_FORMAT_DOUBLE, &actual), "read speed");
    require(fabs(actual - 2) < 0.001, "speed not applied");
    set_paused(p, 0);
    wait_event(p, MPV_EVENT_END_FILE, MPV_END_FILE_REASON_EOF);
    const char *bad[] = {"loadfile", argv[2], "replace", NULL};
    check(mpv_command(p, bad), "load corrupt fixture");
    wait_event(p, MPV_EVENT_END_FILE, MPV_END_FILE_REASON_ERROR);
    mpv_terminate_destroy(p);
    puts("Real headless libmpv load, track selection, exact seek, pause, rate, EOF and corrupt-file error passed");
    segment_repeat(argv[1]);
    subtitle_restart(argv[1], argv[3]);
    return 0;
}
