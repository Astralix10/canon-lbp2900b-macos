#pragma once
#include <stdint.h>
#include <stddef.h>

typedef struct {
    int id, state, sheets, impressions, created, completed, eco;
} CPMJob;
typedef struct {
    int state, accepting, usb, matches, driver, faults, queued;
} CPMStatus;

typedef void (*CPMAdd)(void *context, CPMJob job);
int cpm_history(CPMStatus *status, void *context, CPMAdd add);
int cpm_submit(const uint8_t *pdf, size_t count, int copies, int eco, const char *media);
typedef struct {
    int top, left, bottom, right, scale, width, height;
    int edges, frame;
    uint64_t dots;
} CPMPage;
void *cpm_open(int fd);
void cpm_close(void *raster);
int cpm_page(void *raster, CPMPage *page, uint8_t *preview, size_t size);
void cpm_tone(uint8_t *pixels, size_t width, size_t height, const uint8_t *table, int economy, int cleanup, int preserve);
void cpm_map(uint8_t *pixels, size_t count, const uint8_t *table);
