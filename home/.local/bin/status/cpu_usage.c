#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define NUM_CORES 8

typedef struct {
    long user, nice, system, idle, iowait, irq, softirq;
} CpuTime;

static int read_proc_stat(CpuTime *tot, CpuTime cores[NUM_CORES]) {
    FILE *f = fopen("/proc/stat", "r");
    if (!f) return -1;

    char line[256];
    int core_idx = 0;

    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "cpu ", 4) == 0) {
            sscanf(line + 4, "%ld %ld %ld %ld %ld %ld %ld",
                   &tot->user, &tot->nice, &tot->system, &tot->idle,
                   &tot->iowait, &tot->irq, &tot->softirq);
        } else if (strncmp(line, "cpu", 3) == 0 && line[3] >= '0' && line[3] <= '7') {
            int idx = line[3] - '0';
            if (idx >= 0 && idx < NUM_CORES) {
                sscanf(line + 5, "%ld %ld %ld %ld %ld %ld %ld",
                       &cores[idx].user, &cores[idx].nice, &cores[idx].system,
                       &cores[idx].idle, &cores[idx].iowait, &cores[idx].irq,
                       &cores[idx].softirq);
            }
        } else if (strncmp(line, "intr", 4) == 0) {
            break;
        }
    }

    fclose(f);
    return 0;
}

static long calc_usage(CpuTime *t1, CpuTime *t2) {
    long idle1 = t1->idle + t1->iowait;
    long idle2 = t2->idle + t2->iowait;
    long total1 = t1->user + t1->nice + t1->system + t1->idle + t1->iowait + t1->irq + t1->softirq;
    long total2 = t2->user + t2->nice + t2->system + t2->idle + t2->iowait + t2->irq + t2->softirq;

    long diff_total = total2 - total1;
    long diff_idle = idle2 - idle1;

    if (diff_total <= 0) return 0;
    long usage = ((diff_total - diff_idle) * 100) / diff_total;
    if (usage < 0) usage = 0;
    if (usage > 100) usage = 100;
    return usage;
}

static void render_bar(char *bar, size_t sz, long pct) {
    int total_chars = 10;
    int filled = (int)((pct * total_chars + 50) / 100);
    if (filled > total_chars) filled = total_chars;
    if (filled < 0) filled = 0;

    int pos = 0;
    bar[pos++] = '[';
    for (int i = 0; i < filled; i++) {
        bar[pos++] = '|';
    }
    for (int i = filled; i < total_chars; i++) {
        bar[pos++] = ' ';
    }
    bar[pos++] = ']';
    bar[pos] = '\0';
}

int main(void) {
    CpuTime tot1, tot2;
    CpuTime cores1[NUM_CORES], cores2[NUM_CORES];
    memset(&tot1, 0, sizeof(tot1));
    memset(&tot2, 0, sizeof(tot2));
    memset(cores1, 0, sizeof(cores1));
    memset(cores2, 0, sizeof(cores2));

    if (read_proc_stat(&tot1, cores1) != 0) {
        printf("{\"text\": \"0%%\"}\n");
        return 0;
    }

    usleep(80000); // 80ms sample

    if (read_proc_stat(&tot2, cores2) != 0) {
        printf("{\"text\": \"0%%\"}\n");
        return 0;
    }

    long total_pct = calc_usage(&tot1, &tot2);

    /* Construct htop-style per-core visualization */
    char tooltip[1024];
    int offset = snprintf(tooltip, sizeof(tooltip), "CPU Utilization (Per Core):\\n");

    for (int i = 0; i < 4; i++) {
        long u_left = calc_usage(&cores1[i], &cores2[i]);
        long u_right = calc_usage(&cores1[i + 4], &cores2[i + 4]);

        char bar_left[32], bar_right[32];
        render_bar(bar_left, sizeof(bar_left), u_left);
        render_bar(bar_right, sizeof(bar_right), u_right);

        offset += snprintf(tooltip + offset, sizeof(tooltip) - offset,
                           "%d %s %3ld%%   |   %d %s %3ld%%\\n",
                           i, bar_left, u_left,
                           i + 4, bar_right, u_right);
    }

    const char *cls = "normal";
    if (total_pct >= 85) cls = "critical";
    else if (total_pct >= 60) cls = "warning";

    printf("{\"text\": \"%ld%%\", \"tooltip\": \"%s\", \"class\": \"%s\"}\n",
           total_pct, tooltip, cls);

    return 0;
}
