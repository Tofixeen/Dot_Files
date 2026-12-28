/* Battery level and time left for the bar, as one line of JSON.
 *
 * The gauge of BAT1 (external) is wrong: it counts down normally and then falls to 7% at once
 * (from 33% on 2026-12-21, from 55% on 2026-12-28). So its percentage is not used while it runs. Instead:
 *   discharging: energy used is counted, and pulled towards what the voltage says (table below,
 *                measured from the discharges of 2026-12-21..28)
 *   charging:    energy that goes in is counted
 * BAT0 (internal) has a gauge that behaved well (seen down to 26%), so it is used as it is.
 * Time left = usable energy / average power of the last minutes, not the power of this second.
 *
 * State is kept in ~/.local/state/macbar/battery ("percent" is its first number, the lock screen reads it).
 * Tests: BAT_ROOT (instead of /sys/class/power_supply), BAT_STATE, BAT_NOW (seconds). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TAU_P 900.0    /* s, averaging of the power */
#define TAU_V 600.0    /* s, how fast the voltage corrects the counted energy */
#define R_INT 0.15     /* ohm, brings the voltage to what it would be at 5 W */
#define CHARGE_EFF 0.9 /* part of the charged energy that comes out again */
#define CAP1 21.0      /* Wh, what BAT1 really gives at "100%", until it is learned */

typedef struct { int ok, pct, stop; double e, full, p, v; char st[32]; } Bat;
typedef struct { double pct, t, real1, cap1, avgp, g1; int dis1; } State;

static const char *root;

static int rd(const char *b, const char *k, char *o, size_t n) {
    char p[512]; snprintf(p, sizeof p, "%s/%s/%s", root, b, k);
    FILE *f = fopen(p, "r"); o[0] = 0;
    if (!f) return 0;
    if (fgets(o, n, f)) o[strcspn(o, "\r\n")] = 0;
    fclose(f); return o[0] != 0;
}
static double num(const char *b, const char *k, double def) {
    char s[64]; return rd(b, k, s, sizeof s) ? atof(s) : def;
}
static Bat bat(const char *b) {
    Bat x = {0};
    x.full = num(b, "energy_full", 0) / 1e6;
    x.ok = x.full > 0 && num(b, "present", 1) > 0;
    if (!x.ok) { x.full = 0; strcpy(x.st, "Missing"); return x; }
    x.e = num(b, "energy_now", 0) / 1e6;
    x.p = fabs(num(b, "power_now", 0)) / 1e6;
    x.v = num(b, "voltage_now", 0) / 1e6;
    x.pct = (int)num(b, "capacity", 0);
    x.stop = (int)num(b, "charge_control_end_threshold", 100);
    if (x.stop < 1 || x.stop > 100) x.stop = 100;
    rd(b, "status", x.st, sizeof x.st);
    return x;
}

/* Wh left in BAT1 at a voltage under a load of about 5 W. Above 11 V: a guess, no measurements there yet. */
static double by_voltage(double v) {
    static const double t[][2] = {{9.5, 0}, {9.95, 0.8}, {10.15, 2.2}, {10.27, 4.2}, {10.45, 7}, {10.57, 9.7},
        {10.66, 12.9}, {10.76, 16}, {10.84, 18.9}, {11.0, 23.5}, {12.4, 48}};
    int n = sizeof t / sizeof *t;
    if (v <= t[0][0]) return 0;
    for (int i = 1; i < n; i++)
        if (v < t[i][0]) return t[i-1][1] + (v - t[i-1][0]) / (t[i][0] - t[i-1][0]) * (t[i][1] - t[i-1][1]);
    return t[n-1][1];
}
static double clamp(double x, double lo, double hi) { return x < lo ? lo : x > hi ? hi : x; }

int main(void) {
    root = getenv("BAT_ROOT"); if (!root) root = "/sys/class/power_supply";
    char path[512], tmp[560];
    const char *sp = getenv("BAT_STATE"), *home = getenv("HOME");
    if (sp) snprintf(path, sizeof path, "%s", sp);
    else snprintf(path, sizeof path, "%s/.local/state/macbar/battery", home ? home : "/tmp");
    double now = getenv("BAT_NOW") ? atof(getenv("BAT_NOW")) : (double)time(NULL);

    Bat a = bat("BAT0"), b = bat("BAT1");
    int dis1 = !strcmp(b.st, "Discharging"), chg1 = !strcmp(b.st, "Charging");
    int dis = dis1 || !strcmp(a.st, "Discharging"), chg = chg1 || !strcmp(a.st, "Charging");
    double p = a.p + b.p;

    State s = {0}; FILE *f = fopen(path, "r");
    int have = f && fscanf(f, "%lf %lf %lf %lf %lf %lf %d", &s.pct, &s.t, &s.real1, &s.cap1, &s.avgp, &s.g1, &s.dis1) == 7
               && isfinite(s.real1) && isfinite(s.avgp) && s.cap1 > 1 && s.cap1 < 100 && s.t <= now + 60;
    if (f) fclose(f);
    double dt = have ? clamp(now - s.t, 0, 1e9) : 0;
    if (!have) { s.cap1 = CAP1; s.avgp = 0; s.dis1 = 0; }

    if (b.ok) {
        double volt = by_voltage(b.v + R_INT * (b.v > 1 ? (b.p - 5) / b.v : 0));
        if (!have) s.real1 = dis1 ? volt : b.pct / 100.0 * CAP1;
        else if (dt > 180) {   /* asleep or off: only the change of the gauge is known */
            double d = b.e - s.g1;
            if (d > 0) s.real1 += d * (s.g1 < 4 ? 0.5 : 0.8);
            else if (b.pct > 7) s.real1 += d;
        } else if (dis1) s.real1 -= b.p * dt / 3600;
        else if (chg1) s.real1 += b.p * dt / 3600 * CHARGE_EFF;
        /* not in the first seconds of a discharge: the voltage is still falling from charging or rest */
        if (dis1 && s.dis1 && have) s.real1 += (volt - s.real1) * (1 - exp(-fmin(dt, 180) / TAU_V));
        if (b.pct <= 7 && !chg1) s.real1 = fmin(s.real1, b.pct * 0.05);   /* the gauge has fallen: it is empty */
        s.real1 = clamp(s.real1, 0, b.full);
        if (!dis1 && b.pct >= b.stop - 1 && b.pct >= 50 && s.real1 > 5)   /* charging is done: learn what fits in */
            s.cap1 = s.real1 / (b.pct / 100.0);
        if (s.real1 > s.cap1) s.cap1 = s.real1;
    } else s.real1 = 0;

    if (dis && p > 0.5) s.avgp = s.avgp > 0.5 && dt < 1800 ? s.avgp + (p - s.avgp) * (1 - exp(-dt / TAU_P))
                              : s.avgp > 0.5 ? (s.avgp + p) / 2 : p;
    double use = s.avgp > 0.5 ? s.avgp : 5.0;

    double cap1 = b.ok ? s.cap1 : 0, cap = a.full + cap1, e = a.e + s.real1;
    int pct = cap > 0 ? (int)lround(clamp(100 * e / cap, 0, 100)) : 0;
    int pct1 = cap1 > 0 ? (int)lround(clamp(100 * s.real1 / cap1, 0, 100)) : 0;
    /* upower puts the laptop to sleep at 2% of what the gauges call full */
    double left = fmax(0, e - 0.02 * (a.full + b.full));
    int min = (int)(left / use * 60);
    double need = fmax(0, a.full * a.stop / 100 - a.e) + (b.ok ? fmax(0, cap1 * b.stop / 100 - s.real1) : 0);
    int fill = p > 0.5 ? (int)(need / p * 60) : 0;

    s.pct = pct; s.t = now; s.g1 = b.e; s.dis1 = dis1;
    snprintf(tmp, sizeof tmp, "%s.%d", path, (int)getpid());
    if ((f = fopen(tmp, "w"))) {
        int ok = fprintf(f, "%.0f %.0f %.4f %.3f %.3f %.3f %d\n", s.pct, s.t, s.real1, s.cap1, s.avgp, s.g1, s.dis1) > 0;
        if (fclose(f) == 0 && ok) rename(tmp, path); else remove(tmp);
    }

    char text[96], head[160], b1[96] = "";
    if (dis) {
        snprintf(text, sizeof text, "%d%% (%dh%02dm left)", pct, min / 60, min % 60);
        snprintf(head, sizeof head, "Discharging: %dh%02dm remaining\\nDischarge Rate: %.2f W", min / 60, min % 60, p);
    } else if (chg && fill > 0) {
        snprintf(text, sizeof text, "%d%% (+%dh%02dm to full)", pct, fill / 60, fill % 60);
        snprintf(head, sizeof head, "Charging: %dh%02dm remaining to full\\nCharge Rate: %.2f W", fill / 60, fill % 60, p);
    } else if (chg) {
        snprintf(text, sizeof text, "%d%% (+charging)", pct); snprintf(head, sizeof head, "Charging");
    } else {
        snprintf(text, sizeof text, "%d%% [AC] (~%dh%02dm)", pct, min / 60, min % 60);
        snprintf(head, sizeof head, "Power: On AC (Full / Idle)\\nEstimated runtime on battery: ~%dh%02dm", min / 60, min % 60);
    }
    if (b.ok) snprintf(b1, sizeof b1, "\\nBAT1 (External): %d%% [%s]", pct1, b.st);
    printf("{\"text\": \"%s\", \"tooltip\": \"%s\\nBAT0 (Internal): %d%% [%s]%s\", \"class\": \"%s\"}\n",
           text, head, a.pct, a.st, b1, chg ? "charging" : dis ? "discharging" : "ac");
    return 0;
}
