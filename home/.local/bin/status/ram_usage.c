#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
    FILE *f = fopen("/proc/meminfo", "r");
    if (!f) return 1;

    long mem_total = 0, mem_free = 0, mem_avail = 0, buffers = 0, cached = 0;
    char line[128];
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "MemTotal:", 9) == 0) sscanf(line + 9, "%ld", &mem_total);
        else if (strncmp(line, "MemFree:", 8) == 0) sscanf(line + 8, "%ld", &mem_free);
        else if (strncmp(line, "MemAvailable:", 13) == 0) sscanf(line + 13, "%ld", &mem_avail);
        else if (strncmp(line, "Buffers:", 8) == 0) sscanf(line + 8, "%ld", &buffers);
        else if (strncmp(line, "Cached:", 7) == 0) sscanf(line + 7, "%ld", &cached);
    }
    fclose(f);

    if (mem_total <= 0) return 1;
    if (mem_avail <= 0) mem_avail = mem_free + buffers + cached;

    long mem_used = mem_total - mem_avail;
    int pct = (int)((mem_used * 100) / mem_total);
    double used_gb = (double)mem_used / (1024.0 * 1024.0);
    double total_gb = (double)mem_total / (1024.0 * 1024.0);
    long avail_mb = mem_avail / 1024;

    const char *cls = "normal";
    if (pct >= 85) cls = "critical";
    else if (pct >= 70) cls = "warning";

    printf("{\"text\": \"%d%%\", \"tooltip\": \"RAM Usage: %d%% (%.1f GiB / %.1f GiB)\\nAvailable: %ld MiB\", \"class\": \"%s\"}\n",
           pct, pct, used_gb, total_gb, avail_mb, cls);

    return 0;
}
