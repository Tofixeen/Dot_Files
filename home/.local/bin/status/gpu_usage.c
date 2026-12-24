/* GPU load for the bar: how busy the engines really were since the last call,
 * summed over this user's programs (drm-engine-* in /proc/PID/fdinfo).
 * The old number, 100 - rc6, was the time the GPU was awake: far too high.
 * Build: cc -O2 -o gpu_usage gpu_usage.c */
#define _GNU_SOURCE
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { RENDER, COPY, VIDEO, ENHANCE, ENGINES };
static const char *const names[ENGINES] = {"render", "copy", "video", "video-enhance"};

typedef struct { unsigned id; long long ns[ENGINES]; } Client;
typedef struct { long long t, rc6; int n; Client c[512]; } Snap;

static long long now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

static long long card(const char *file) {
    char path[128];
    long long v = -1;
    for (int i = 0; i < 3 && v < 0; i++) {
        snprintf(path, sizeof path, "/sys/class/drm/card%d/%s", i, file);
        FILE *f = fopen(path, "r");
        if (!f) continue;
        if (fscanf(f, "%lld", &v) != 1) v = -1;
        fclose(f);
    }
    return v;
}

static void readclient(const char *path, Snap *s) {
    char line[256], name[64];
    Client c = {0};
    long long v;
    int have = 0;
    FILE *f = fopen(path, "r");
    if (!f) return;
    while (fgets(line, sizeof line, f)) {
        if (sscanf(line, "drm-client-id: %u", &c.id) == 1) have = 1;
        else if (sscanf(line, "drm-engine-%63[^:]: %lld ns", name, &v) == 2)
            for (int e = 0; e < ENGINES; e++)
                if (!strcmp(name, names[e])) c.ns[e] = v;
    }
    fclose(f);
    if (!have) return;
    for (int i = 0; i < s->n; i++)
        if (s->c[i].id == c.id) return; /* same client through another fd */
    if (s->n < 512) s->c[s->n++] = c;
}

static void snap(Snap *s) {
    char path[600], link[64];
    struct dirent *p, *d;
    DIR *proc = opendir("/proc"), *fds;
    memset(s, 0, sizeof *s);
    s->t = now();
    s->rc6 = card("gt/gt0/rc6_residency_ms");
    while (proc && (p = readdir(proc))) {
        if (p->d_name[0] < '1' || p->d_name[0] > '9') continue;
        snprintf(path, sizeof path, "/proc/%s/fd", p->d_name);
        if (!(fds = opendir(path))) continue; /* another user's */
        while ((d = readdir(fds))) {
            ssize_t n = readlinkat(dirfd(fds), d->d_name, link, sizeof link - 1);
            if (n < 0) continue;
            link[n] = 0;
            if (strncmp(link, "/dev/dri/", 9)) continue;
            snprintf(path, sizeof path, "/proc/%s/fdinfo/%s", p->d_name, d->d_name);
            readclient(path, s);
        }
        closedir(fds);
    }
    if (proc) closedir(proc);
}

static int clamp(double v) { return v < 0 ? 0 : v > 100 ? 100 : (int)(v + 0.5); }

int main(void) {
    static Snap a, b;
    char state[256], tmp[300];
    const char *dir = getenv("XDG_RUNTIME_DIR");
    int ok = 0, use[ENGINES], pct = 0;
    FILE *f;

    snprintf(state, sizeof state, "%s/gpu_usage.state", dir ? dir : "/tmp");
    if (dir && (f = fopen(state, "rb"))) {
        ok = fread(&a, sizeof a, 1, f) == 1 && a.n >= 0 && a.n <= 512;
        fclose(f);
    }
    long long age = now() - a.t;
    if (!ok || age < 500000000LL || age > 60000000000LL) {
        snap(&a);
        usleep(300000);
    }
    snap(&b);
    if (dir) {
        snprintf(tmp, sizeof tmp, "%s.%d", state, (int)getpid());
        if ((f = fopen(tmp, "wb"))) {
            int w = fwrite(&b, sizeof b, 1, f) == 1;
            if (fclose(f) == 0 && w) rename(tmp, state);
            else unlink(tmp);
        }
    }

    double dt = b.t - a.t;
    for (int e = 0; e < ENGINES; e++) {
        long long sum = 0;
        for (int i = 0; i < b.n; i++) {
            long long old = 0; /* a new program started from 0 */
            for (int j = 0; j < a.n; j++)
                if (a.c[j].id == b.c[i].id) old = a.c[j].ns[e];
            if (b.c[i].ns[e] > old) sum += b.c[i].ns[e] - old;
        }
        use[e] = clamp(100.0 * sum / dt);
        if (use[e] > pct) pct = use[e]; /* the busiest engine, like other monitors */
    }
    int awake = b.rc6 < 0 || a.rc6 < 0 ? 0 : clamp(100 - 100.0 * (b.rc6 - a.rc6) * 1e6 / dt);

    printf("{\"text\": \"%d%%\", \"tooltip\": \"Intel UHD Graphics 620\\nGPU Load: %d%%\\n"
           "3D: %d%%   Video: %d%%   Awake: %d%%\\nClock: %lld MHz (Min: %lld MHz, Max: %lld MHz)\", \"class\": \"%s\"}\n",
           pct, pct, use[RENDER], use[VIDEO] > use[ENHANCE] ? use[VIDEO] : use[ENHANCE], awake,
           card("gt_act_freq_mhz"), card("gt_RPn_freq_mhz"), card("gt_RP0_freq_mhz"),
           pct >= 85 ? "critical" : pct >= 60 ? "warning" : "normal");
    return 0;
}
