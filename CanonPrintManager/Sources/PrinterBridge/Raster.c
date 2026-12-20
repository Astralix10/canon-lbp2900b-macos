/* SPDX-License-Identifier: GPL-3.0-or-later
 * LBP2900B USB 1.0.2, 2026-12-20. Protect thin lines close to A4 edges.
 */
/* Adapted for local preview, without a printer. */
#include "PrinterBridge.h"
#include <cups/raster.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Physical CAPT geometry validated by the 1.0.1 A4 test print, 600 dpi.
 * Reserve 32 white dots (1.35 mm) inside the printable window when needed.
 * The full sheet is used ONLY as input. Never transmit a borderless page. */
enum {
    OUT_W = 4722, OUT_H = 6780, OUT_BYTES = (OUT_W + 7) / 8,
    INSET = 32, SAFE_W = OUT_W - 2*INSET, SAFE_H = OUT_H - 2*INSET,
    UNITY = 10000, FIT_FRAME = 9900
};

static unsigned smaller(unsigned a, unsigned b) { return a < b ? a : b; }

static unsigned origin(unsigned first, unsigned span, unsigned total,
                       unsigned out_span, unsigned out_total)
{
    /* Keep the same physical position if possible. Translate a frame only
     * as far as necessary for BOTH edges to clear the mechanical limit. */
    int result = ((int)out_total - (int)out_span) / 2;
    int offset = 2*(int)first + (int)span - (int)total;
    result += (offset * (int)out_span) / (2*(int)span);
    if (out_span == span)
        result = (int)first - (int)((total - out_total) / 2);
    if (result < INSET) return INSET;
    return smaller((unsigned)result, out_total - INSET - out_span);
}

static unsigned place(unsigned i, unsigned src, unsigned dest)
{
    /* Forward map pixel centers. If two dots coincide, black wins.
     * This preserves isolated one-dot strokes under downscaling. */
    return ((2*i + 1) * dest) / (2*src);
}

static uint8_t *prepare_a4_frame(cups_raster_t *raster, cups_page_header2_t *h, CPMPage *p)
{
    unsigned width = h->cupsWidth, height = h->cupsHeight;
    unsigned pitch = h->cupsBytesPerLine;
    /* Accept rounding differences between the system and application A4
     * definitions. Avoid scaling a previously cropped raster a second time. */
    if (h->PageSize[0] < 594 || h->PageSize[0] > 596 ||
        h->PageSize[1] < 840 || h->PageSize[1] > 843 ||
        width < 4948 || width > 4970 || height < 7005 || height > 7028)
        return NULL;
    if (h->cupsBitsPerPixel != 1 || h->cupsBitsPerColor != 1 ||
        h->cupsColorSpace != CUPS_CSPACE_K || pitch != (width+7)/8 ||
        h->HWResolution[0] != 600 || h->HWResolution[1] != 600) {
        fprintf(stderr, "ERROR: CAPT: invalid full-sheet raster.\n");
        return NULL;
    }

    uint8_t *input = calloc(height, pitch);
    if (!input) return NULL;
    unsigned x0 = width, x1 = 0, y0 = height, y1 = 0;
    for (unsigned y = 0; y < height; y++) {
        uint8_t *row = input + (size_t)y*pitch;
        if (cupsRasterReadPixels(raster, row, pitch) != pitch) {
            free(input);
            fprintf(stderr, "ERROR: CAPT: truncated A4 raster.\n");
            return NULL;
        }
        if (width & 7) row[pitch-1] &= (uint8_t)(255u << (8 - (width & 7)));
        unsigned lo = 0, hi = pitch;
        while (lo < pitch && !row[lo]) ++lo;
        if (lo == pitch) continue;
        while (!row[hi-1]) --hi;
        unsigned l = lo*8, r = hi*8;
        while (!(row[lo] & (0x80u >> (l & 7)))) ++l;
        while (!(row[hi-1] & (0x80u >> ((r-1) & 7)))) --r;
        if (l < x0) x0 = l;
        if (r > x1) x1 = r;
        if (y < y0) y0 = y;
        y1 = y + 1;
    }

    uint8_t *out = calloc(OUT_H, OUT_BYTES);
    if (!out) { free(input); return NULL; }
    if (y1 > y0) {
        unsigned w = x1-x0, high = y1-y0;
        unsigned scale = UNITY;
        if (w > SAFE_W || high > SAFE_H) {
            scale = smaller(FIT_FRAME, smaller(SAFE_W * UNITY / w, SAFE_H * UNITY / high));
        }
        unsigned dw = (w*scale + UNITY/2) / UNITY;
        unsigned dh = (high*scale + UNITY/2) / UNITY;
        unsigned left = origin(x0, w, width, dw, OUT_W);
        unsigned top = origin(y0, high, height, dh, OUT_H);
        unsigned cols[4970];
        for (unsigned x = 0; x < w; x++)
            cols[x] = left + place(x, w, dw);
        for (unsigned y = 0; y < high; y++) {
            const uint8_t *src = input + (size_t)(y + y0)*pitch;
            uint8_t *dst = out + (size_t)(top + place(y, high, dh))*OUT_BYTES;
            for (unsigned b = x0/8; b < (x1+7)/8; ++b) {
                unsigned bits = src[b];
                while (bits) {
                    unsigned k = (unsigned)__builtin_ctz(bits);
                    unsigned x = b*8 + 7-k;
                    /* Every set bit is inside the measured ink rectangle. */
                    unsigned u = cols[x-x0];
                    dst[u/8] |= (uint8_t)(0x80u >> (u & 7));
                    bits &= bits-1;
                }
            }
        }
        p->top=top; p->left=left; p->bottom=OUT_H-top-dh;
        p->right=OUT_W-left-dw; p->scale=scale;
    }
    free(input);
    return out;
}

void cpm_map(uint8_t *pixels, size_t count, const uint8_t *table) {
    for (size_t i=0; i<count; i++) pixels[i]=table[pixels[i]];
}
void *cpm_open(int fd) { return cupsRasterOpen(fd, CUPS_RASTER_READ); }
void cpm_close(void *raster) { cupsRasterClose(raster); }

// Preview luminance is derived from the exact output bitmap, counting each black dot once.
int cpm_page(void *raster, CPMPage *p, uint8_t *preview, size_t size) {
    cups_page_header2_t header;
    if (!cupsRasterReadHeader2(raster,&header)) return 0;
    *p=(CPMPage){ .scale=UNITY, .width=(int)header.cupsWidth, .height=(int)header.cupsHeight };
    uint8_t *out=prepare_a4_frame(raster,&header,p);
    if(!out) return -1;
    int pitch=(p->width+3)/4, rows=(p->height+3)/4;
    if(size<(size_t)pitch*rows){ free(out); return -1; }
    memset(preview,0,pitch*rows);
    int dx=(p->width-OUT_W)/2, dy=(p->height-OUT_H)/2;
    for(int y=0;y<OUT_H;y++) {
        const uint8_t *row=out+y*OUT_BYTES;
        uint8_t *dest=preview+(y+dy)/4*pitch;
        for(int b=0;b<OUT_BYTES;b++) {
            unsigned bits=row[b];
            while(bits) {
                unsigned i=b*8 + 7 - (unsigned)__builtin_ctz(bits);
                dest[(i+dx)/4]++;
                p->dots++;
                bits&=bits-1;
            }
        }
    }
    for(int i=0;i<pitch*rows;i++) preview[i]=255-((int)preview[i]*255+8)/16;
    free(out);
    return 1;
}
