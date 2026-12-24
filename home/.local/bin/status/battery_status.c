#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static long read_long(const char *path) {
    FILE *f = fopen(path, "r");
    if (!f) return -1;
    long v = -1;
    if (fscanf(f, "%ld", &v) != 1) v = -1;
    fclose(f);
    return v;
}

static void read_str(const char *path, char *buf, size_t sz) {
    FILE *f = fopen(path, "r");
    if (!f) { buf[0] = '\0'; return; }
    if (fgets(buf, sz, f)) {
        buf[strcspn(buf, "\r\n")] = '\0';
    } else {
        buf[0] = '\0';
    }
    fclose(f);
}

int main(int argc, char *argv[]) {
    long en0 = read_long("/sys/class/power_supply/BAT0/energy_now");
    long en1 = read_long("/sys/class/power_supply/BAT1/energy_now");
    long ef0 = read_long("/sys/class/power_supply/BAT0/energy_full");
    long ef1 = read_long("/sys/class/power_supply/BAT1/energy_full");
    long pw0 = read_long("/sys/class/power_supply/BAT0/power_now");
    long pw1 = read_long("/sys/class/power_supply/BAT1/power_now");
    long cur0 = read_long("/sys/class/power_supply/BAT0/current_now");
    long cur1 = read_long("/sys/class/power_supply/BAT1/current_now");
    long vol0 = read_long("/sys/class/power_supply/BAT0/voltage_now");
    long vol1 = read_long("/sys/class/power_supply/BAT1/voltage_now");
    long cap0 = read_long("/sys/class/power_supply/BAT0/capacity");
    long cap1 = read_long("/sys/class/power_supply/BAT1/capacity");

    char st0[32] = {0}, st1[32] = {0};
    read_str("/sys/class/power_supply/BAT0/status", st0, sizeof(st0));
    read_str("/sys/class/power_supply/BAT1/status", st1, sizeof(st1));

    if (cap0 < 0) cap0 = 0;
    if (cap1 < 0) cap1 = 0;
    if (en0 < 0) en0 = 0;
    if (en1 < 0) en1 = 0;
    if (ef0 < 0) ef0 = 0;
    if (ef1 < 0) ef1 = 0;
    if (pw0 < 0) pw0 = 0;
    if (pw1 < 0) pw1 = 0;

    if (pw0 <= 0 && cur0 > 0 && vol0 > 0) pw0 = (cur0 * vol0) / 1000000;
    if (pw1 <= 0 && cur1 > 0 && vol1 > 0) pw1 = (cur1 * vol1) / 1000000;

    long e_total = en0 + en1;
    long ef_total = ef0 + ef1;
    long p_total = pw0 + pw1;

    int is_discharging = (strcmp(st0, "Discharging") == 0 || strcmp(st1, "Discharging") == 0);
    int is_charging = (strcmp(st0, "Charging") == 0 || strcmp(st1, "Charging") == 0);

    /* Construct text for Waybar */
    char text[96];
    if (is_discharging && p_total > 0 && e_total > 0) {
        long minutes = (e_total * 60) / p_total;
        snprintf(text, sizeof(text), "%ld%% / %ld%% (%ldh%02ldm left)", cap0, cap1, minutes / 60, minutes % 60);
    } else if (is_discharging && e_total > 0) {
        long minutes = (e_total * 60) / 5000000;
        snprintf(text, sizeof(text), "%ld%% / %ld%% (~%ldh%02ldm left)", cap0, cap1, minutes / 60, minutes % 60);
    } else if (is_charging) {
        long e_needed = (ef_total > e_total) ? (ef_total - e_total) : 0;
        if (p_total > 0 && e_needed > 0) {
            long minutes = (e_needed * 60) / p_total;
            snprintf(text, sizeof(text), "%ld%% / %ld%% (+%ldh%02ldm to full)", cap0, cap1, minutes / 60, minutes % 60);
        } else {
            snprintf(text, sizeof(text), "%ld%% / %ld%% (+charging)", cap0, cap1);
        }
    } else {
        /* On AC power */
        if (e_total > 0) {
            long minutes = (e_total * 60) / 5000000;
            snprintf(text, sizeof(text), "%ld%% / %ld%% [AC] (~%ldh%02ldm)", cap0, cap1, minutes / 60, minutes % 60);
        } else {
            snprintf(text, sizeof(text), "%ld%% / %ld%% [AC]", cap0, cap1);
        }
    }

    /* Construct hover tooltip */
    char tooltip[384];
    if (is_charging) {
        long e_needed = (ef_total > e_total) ? (ef_total - e_total) : 0;
        if (p_total > 0 && e_needed > 0) {
            long minutes = (e_needed * 60) / p_total;
            snprintf(tooltip, sizeof(tooltip),
                     "Charging: %ldh%02ldm remaining to full\\n"
                     "Charge Rate: %.2f W\\n"
                     "BAT0 (Internal): %ld%% [%s]\\n"
                     "BAT1 (External): %ld%% [%s]",
                     minutes / 60, minutes % 60,
                     (double)p_total / 1000000.0,
                     cap0, st0, cap1, st1);
        } else {
            snprintf(tooltip, sizeof(tooltip),
                     "Charging\\n"
                     "BAT0 (Internal): %ld%% [%s]\\n"
                     "BAT1 (External): %ld%% [%s]",
                     cap0, st0, cap1, st1);
        }
    } else if (is_discharging) {
        if (p_total > 0 && e_total > 0) {
            long minutes = (e_total * 60) / p_total;
            snprintf(tooltip, sizeof(tooltip),
                     "Discharging: %ldh%02ldm remaining\\n"
                     "Discharge Rate: %.2f W\\n"
                     "BAT0 (Internal): %ld%% [%s]\\n"
                     "BAT1 (External): %ld%% [%s]",
                     minutes / 60, minutes % 60,
                     (double)p_total / 1000000.0,
                     cap0, st0, cap1, st1);
        } else {
            long minutes = (e_total * 60) / 5000000;
            snprintf(tooltip, sizeof(tooltip),
                     "Discharging: ~%ldh%02ldm estimated\\n"
                     "BAT0 (Internal): %ld%% [%s]\\n"
                     "BAT1 (External): %ld%% [%s]",
                     minutes / 60, minutes % 60,
                     cap0, st0, cap1, st1);
        }
    } else {
        long minutes = (e_total * 60) / 5000000;
        snprintf(tooltip, sizeof(tooltip),
                 "Power: On AC (Full / Idle)\\n"
                 "Estimated runtime on battery: ~%ldh%02ldm\\n"
                 "BAT0 (Internal): %ld%% [%s]\\n"
                 "BAT1 (External): %ld%% [%s]",
                 minutes / 60, minutes % 60,
                 cap0, st0, cap1, st1);
    }

    printf("{\"text\": \"%s\", \"tooltip\": \"%s\", \"class\": \"%s\"}\n",
           text, tooltip, is_charging ? "charging" : (is_discharging ? "discharging" : "ac"));

    return 0;
}
