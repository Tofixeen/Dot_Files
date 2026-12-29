/* Battery level and time left for the bar, as one line of JSON.
 *
 * The gauge of BAT1 (external) is wrong: it counts down normally and then falls to 7% at once
 * (from 33% on 2026-12-21, from 55% on 2026-12-28). So its percentage is not used while it runs. Instead:
 *   discharging: energy used is counted, and pulled towards what the voltage says (table below,
 *                measured from the discharges of 2026-12-21..28)
 *   charging:    energy that goes in is counted
 * BAT0 (internal) counts well but falls too: from 27% to 6% at once on 2026-12-29, and 0.6 Wh later upower
 * put the laptop to sleep. So only what is above that point counts, and the point is learned ("knee").
 * Time left = usable energy / power. The power is a mix of the last 10 minutes and of the usual use (12 h of
 * running on battery): the more hours are left, the more the usual use counts (best on 5 real discharges).
 * "Empty" is the moment upower puts the laptop to sleep.
 *
 * State is kept in ~/.local/state/macbar/battery ("percent" is its first number, the lock screen reads it).
 * Tests: BAT_ROOT (instead of /sys/class/power_supply), BAT_STATE, BAT_NOW (seconds). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TAU_P 600.0    /* s, averaging of the power */
#define TAU_L 43200.0  /* s of use on battery, averaging of the usual power */
#define USUAL_W 5.0    /* W, usual power until it is learned */
#define KNEE0 27.0     /* %, where the gauge of BAT0 falls, until it is learned */
#define AFTER0 0.6     /* Wh BAT0 still gives after its gauge has fallen */
#define SLEEP0 0.25    /* Wh its gauge shows when upower puts the laptop to sleep */
#define TAU_V 600.0    /* s, how fast the voltage corrects the counted energy */
#define R_INT 0.15     /* ohm, brings the voltage to what it would be at 5 W */
#define CHARGE_EFF 0.9 /* part of the charged energy that comes out again */
#define CAP1 21.0      /* Wh, what BAT1 really gives at "100%", until it is learned */

typedef struct { int ok, pct, stop; double e, full, p, v; char st[32]; } Bat;
typedef struct { double pct, t, real1, cap1, avgp, g1; int dis1; double avgl, knee, pct0; } State;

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
static double clamp(double x, double lo, double hi);
/* Wh of BAT0 that can be used before the laptop goes to sleep */
static double usable0(double e, double full, double pct, double knee) {
    if (full <= 0) return 0;
    if (pct <= 8) return clamp(e - SLEEP0, 0, AFTER0);
    return fmax(0, e - knee / 100 * full) + AFTER0;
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
    int got = f ? fscanf(f, "%lf %lf %lf %lf %lf %lf %d %lf %lf %lf", &s.pct, &s.t, &s.real1, &s.cap1, &s.avgp, &s.g1,
                         &s.dis1, &s.avgl, &s.knee, &s.pct0) : 0;
    int have = got >= 7
               && isfinite(s.real1) && isfinite(s.avgp) && s.cap1 > 1 && s.cap1 < 100 && s.t <= now + 60;
    if (f) fclose(f);
    double dt = have ? clamp(now - s.t, 0, 1e9) : 0;
    if (!have) { s.cap1 = CAP1; s.avgp = 0; s.dis1 = 0; }
    /* the last three are newer than the rest: an older file does not have them */
    if (!have || got < 10 || !(s.avgl > 0.5 && s.avgl < 60)) s.avgl = USUAL_W;
    if (!have || got < 10 || !(s.knee >= 3 && s.knee <= 60)) s.knee = KNEE0;
    if (!have || got < 10) s.pct0 = a.pct;
    if (a.ok && !strcmp(a.st, "Discharging") && a.pct > 0) {
        if (dt <= 180 && s.pct0 - a.pct >= 8 && a.pct <= 10) s.knee = clamp(s.pct0, 3, 60);   /* it fell just now */
        else if (a.pct > 8 && a.pct < s.knee) s.knee = a.pct;                                  /* came past it safely */
    }
    if (a.ok) s.pct0 = a.pct;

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

    if (dis && p > 0.5) {
        if (s.avgp <= 0.5) s.avgp = p;
        else if (dt > 600) s.avgp = (p + s.avgl) / 2;   /* asleep, off or on the charger */
        else s.avgp += (p - s.avgp) * (1 - exp(-dt / TAU_P));
        s.avgl += (p - s.avgl) * (1 - exp(-fmin(dt, 120) / TAU_L));
    }
    double use = s.avgp > 0.5 ? s.avgp : s.avgl;

    double cap1 = b.ok ? s.cap1 : 0, left0 = usable0(a.e, a.full, a.pct, s.knee), full0 = usable0(a.full, a.full, 100, s.knee);
    double cap = full0 + cap1, left = left0 + s.real1;
    int pct = cap > 0 ? (int)lround(clamp(100 * left / cap, 0, 100)) : 0;
    int pct1 = cap1 > 0 ? (int)lround(clamp(100 * s.real1 / cap1, 0, 100)) : 0;
    int pct0 = full0 > 0 ? (int)lround(clamp(100 * left0 / full0, 0, 100)) : 0;
    double hours = left / use, w = hours / (hours + 1);
    use = use * (1 - w) + s.avgl * w;
    int min = (int)(left / use * 60);
    double need = fmax(0, a.full * a.stop / 100 - a.e) + (b.ok ? fmax(0, cap1 * b.stop / 100 - s.real1) : 0);
    int fill = p > 0.5 ? (int)(need / p * 60) : 0;

    s.pct = pct; s.t = now; s.g1 = b.e; s.dis1 = dis1;
    snprintf(tmp, sizeof tmp, "%s.%d", path, (int)getpid());
    if ((f = fopen(tmp, "w"))) {
        int ok = fprintf(f, "%.0f %.0f %.4f %.3f %.3f %.3f %d %.3f %.1f %.0f\n", s.pct, s.t, s.real1, s.cap1, s.avgp, s.g1, s.dis1,
                         s.avgl, s.knee, s.pct0) > 0;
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
           text, head, pct0, a.st, b1, chg ? "charging" : dis ? "discharging" : "ac");
    return 0;
}
