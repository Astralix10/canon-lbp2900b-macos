/* SPDX-License-Identifier: GPL-3.0-or-later
 * Private, bounded, best-effort counters. No titles, serials or document bytes.
 * One filter process handles exactly one job. Failure must not break printing.
 */
#include "meter.h"
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static struct {
    unsigned id, count, eco;
    uid_t uid;
    time_t start;
    uint64_t dots, area;
} report;

uint64_t black_dots(const uint8_t *bytes, size_t count) {
    uint64_t dots = 0;
    for (size_t i = 0; i < count; ++i) dots += __builtin_popcount(bytes[i]);
    return dots;
}

void meter_begin(const char *id, const char *user) {
    const char *printer = getenv("PRINTER");
    if (!printer || strcmp(printer, "LBP2900B_USB") || !*id || !*user ||
        strspn(id, "0123456789") != strlen(id)) return;
    unsigned long number = strtoul(id, NULL, 10);
    if (!number || number > INT32_MAX) return;
    struct passwd *pw = getpwnam(user);
    if (!pw || pw->pw_uid < 500) return;
    report.uid = pw->pw_uid;
    report.start = time(NULL);
    report.id = (unsigned)number;
}

void meter_add(uint64_t dots, uint64_t area, int economy) {
    if (!report.id) return;
    if (dots > area || !area || report.count >= 1000000) { report.id = 0; return; }
    report.count++;
    report.eco |= !!economy;
    report.dots += dots;
    report.area += area;
}

void meter_finish(void) {
    if (!report.id || !report.count) return;
    char path[512], stage[64], dest[32], data[256];
#ifndef CPM_TEST_METER
    const char *root = "/Library/Application Support/CanonPrintMeter";
#else
    const char *root = getenv("CPM_TEST_ROOT");
    if (!root || strlen(root) > 450) return;
#endif
    snprintf(path, sizeof(path), "%s/%u", root, report.uid);
    int dir = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dir < 0) return;
    struct stat st;
    if (fstat(dir, &st) || st.st_uid != geteuid() || (st.st_mode & 0022)) {
        close(dir);
        return;
    }
    snprintf(stage, sizeof(stage), ".%u-%u-%08x", report.id, getpid(), arc4random());
    snprintf(dest, sizeof(dest), "%u.cpm", report.id % 1024);
    int len = snprintf(data, sizeof(data), "CPM1 %u %lld %lld %u %" PRIu64 " %" PRIu64 " %u\n",
        report.id, (long long)report.start, (long long)time(NULL),
        report.count, report.dots, report.area, report.eco);
    int file = openat(dir, stage, O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW|O_CLOEXEC, 0600);
    if (file >= 0) {
        ssize_t n = write(file, data, (size_t)len);
        if (close(file) || n != len || renameat(dir,stage,dir,dest))
            (void)unlinkat(dir,stage,0);
    }
    close(dir);
}
