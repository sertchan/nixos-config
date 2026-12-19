#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define MAX_ZONES 16
#define PATH_BUF 256

struct zone {
    char dir[128];
    char energy_path[PATH_BUF];
    char base[32];
    char index[32];
    unsigned long long max_uj;
    bool has_max;
    bool in_prom;
};

static volatile sig_atomic_t stop = 0;

static void on_signal(int sig) {
    (void)sig;
    stop = 1;
}

static bool read_line(const char *path, char *buf, size_t size) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return false;
    ssize_t n = read(fd, buf, size - 1);
    close(fd);
    if (n <= 0) return false;
    buf[n] = '\0';
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) {
        buf[--n] = '\0';
    }
    return n > 0;
}

static bool read_ull(const char *path, unsigned long long *out) {
    char buf[64];
    if (!read_line(path, buf, sizeof(buf))) return false;
    char *end = NULL;
    errno = 0;
    unsigned long long v = strtoull(buf, &end, 10);
    if (errno != 0 || end == buf || *end != '\0') return false;
    *out = v;
    return true;
}

static void strip_suffix(const char *name, char *base, size_t size) {
    size_t len = strlen(name);
    const char *dash = strrchr(name, '-');
    if (dash != NULL && dash[1] != '\0') {
        bool digits = true;
        for (const char *p = dash + 1; *p != '\0'; p++) {
            if (!isdigit((unsigned char)*p)) {
                digits = false;
                break;
            }
        }
        if (digits) len = (size_t)(dash - name);
    }
    if (len >= size) len = size - 1;
    memcpy(base, name, len);
    base[len] = '\0';
}

static bool is_prom_base(const char *base) {
    return strcmp(base, "package") == 0 ||
           strcmp(base, "core") == 0 ||
           strcmp(base, "uncore") == 0 ||
           strcmp(base, "dram") == 0 ||
           strcmp(base, "psys") == 0;
}

static int cmp_zones(const void *a, const void *b) {
    const struct zone *za = (const struct zone *)a;
    const struct zone *zb = (const struct zone *)b;
    return strcmp(za->dir, zb->dir);
}

static size_t discover_zones(struct zone *zones, size_t cap) {
    DIR *dp = opendir("/sys/class/powercap");
    if (dp == NULL) return 0;

    size_t count = 0;
    struct dirent *de;
    while ((de = readdir(dp)) != NULL && count < cap) {
        if (strncmp(de->d_name, "intel-rapl:", 11) != 0) continue;

        struct zone z;
        memset(&z, 0, sizeof(z));
        if (snprintf(z.dir, sizeof(z.dir), "%s", de->d_name) >= (int)sizeof(z.dir)) continue;
        if (snprintf(z.energy_path, sizeof(z.energy_path), "/sys/class/powercap/%s/energy_uj", de->d_name) >= (int)sizeof(z.energy_path)) continue;

        char name_path[PATH_BUF];
        char name_buf[64];
        if (snprintf(name_path, sizeof(name_path), "/sys/class/powercap/%s/name", de->d_name) >= (int)sizeof(name_path)) continue;
        if (!read_line(name_path, name_buf, sizeof(name_buf))) continue;

        unsigned long long test_uj = 0;
        if (!read_ull(z.energy_path, &test_uj)) continue;

        strip_suffix(name_buf, z.base, sizeof(z.base));
        z.in_prom = is_prom_base(z.base);

        const char *colon = strrchr(de->d_name, ':');
        if (colon == NULL) continue;
        snprintf(z.index, sizeof(z.index), "%s", colon + 1);

        char max_path[PATH_BUF];
        if (snprintf(max_path, sizeof(max_path), "/sys/class/powercap/%s/max_energy_range_uj", de->d_name) < (int)sizeof(max_path)) {
            z.has_max = read_ull(max_path, &z.max_uj);
        }

        zones[count++] = z;
    }
    closedir(dp);
    qsort(zones, count, sizeof(struct zone), cmp_zones);
    return count;
}

static bool write_atomic(const char *tmp, const char *dst, const char *data, size_t len) {
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return false;
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, data + off, len - off);
        if (w < 0) {
            if (errno == EINTR) continue;
            close(fd);
            return false;
        }
        off += (size_t)w;
    }
    if (close(fd) != 0) return false;
    return rename(tmp, dst) == 0;
}

int main(void) {
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);

    struct zone zones[MAX_ZONES];
    size_t count = discover_zones(zones, MAX_ZONES);

    static const char *raw_order[3] = {"intel-rapl:0", "intel-rapl:0:0", "intel-rapl:0:1"};
    int raw_idx[3] = {-1, -1, -1};
    for (int r = 0; r < 3; r++) {
        for (size_t i = 0; i < count; i++) {
            if (strcmp(zones[i].dir, raw_order[r]) == 0 && zones[i].has_max) {
                raw_idx[r] = (int)i;
                break;
            }
        }
    }

    unsigned long long vals[MAX_ZONES];
    bool ok[MAX_ZONES];
    char prom_buf[2048];
    char raw_buf[512];

    while (!stop) {
        for (size_t i = 0; i < count; i++) {
            ok[i] = read_ull(zones[i].energy_path, &vals[i]);
        }

        size_t plen = 0;
        for (size_t i = 0; i < count; i++) {
            if (!ok[i] || !zones[i].in_prom) continue;
            int n = snprintf(
                prom_buf + plen,
                sizeof(prom_buf) - plen,
                "node_rapl_%s_joules_total{index=\"%s\"} %llu.%06llu\n",
                zones[i].base,
                zones[i].index,
                vals[i] / 1000000ULL,
                vals[i] % 1000000ULL
            );
            if (n > 0 && (size_t)n < sizeof(prom_buf) - plen) plen += (size_t)n;
        }
        if (plen > 0) {
            write_atomic("/run/stella-metrics/rapl.prom.tmp", "/run/stella-metrics/rapl.prom", prom_buf, plen);
        }

        time_t now = time(NULL);
        size_t rlen = 0;
        int n = snprintf(raw_buf, sizeof(raw_buf), "%lld", (long long)now);
        if (n > 0) rlen = (size_t)n;
        for (int r = 0; r < 3; r++) {
            int idx = raw_idx[r];
            if (idx < 0 || !ok[idx]) continue;
            n = snprintf(raw_buf + rlen, sizeof(raw_buf) - rlen, " %llu %llu", vals[idx], zones[idx].max_uj);
            if (n > 0 && (size_t)n < sizeof(raw_buf) - rlen) rlen += (size_t)n;
        }
        if (rlen + 1 < sizeof(raw_buf)) {
            raw_buf[rlen++] = '\n';
            write_atomic("/run/hostmetrics/rapl.tmp", "/run/hostmetrics/rapl", raw_buf, rlen);
        }

        struct timespec req = {.tv_sec = 1, .tv_nsec = 0};
        nanosleep(&req, NULL);
    }

    return 0;
}
