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
        unsigned dx=(width-OUT_W)/2, dy=(height-OUT_H)/2;
        p->edges=(x0<dx+INSET ? 1:0) | (y0<dy+INSET ? 2:0) |
                 (x1>dx+OUT_W-INSET ? 4:0) | (y1>dy+OUT_H-INSET ? 8:0);
        // Long, opposed horizontal and vertical rules near the sheet edges.
        // Count actual pixels, including one-dot lines. No OCR or document text.
        if (w>width*6/10 && high>height*7/10) {
            unsigned cols[4970]={0}, mask=0;
            for (unsigned y=y0; y<y1; ++y) {
                const uint8_t *r=input+(size_t)y*pitch;
                unsigned count=0;
                for (unsigned b=x0/8;b<(x1+7)/8;b++) {
                    unsigned bits=r[b];
                    count+=__builtin_popcount(bits);
                    if (b*8>width/5 && b*8+8<width*4/5) continue;
                    while (bits) {
                        ++cols[b*8+7-__builtin_ctz(bits)];
                        bits &= bits-1;
                    }
                }
                if (count>width*6/10) mask|=(y<height/5 ? 2 : y>height*4/5 ? 8 : 0);
            }
            for (unsigned x=x0;x<x1;x++) {
                if (cols[x]>height*6/10) mask|=(x<width/5 ? 1 : x>width*4/5 ? 4 : 0);
            }
            p->frame=mask==15;
        }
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

// Preserve dark strokes by comparing two sides of each dot at 600 dpi.
 // A rolling copy of the preceding rows keeps neighbours independent of scan order.
void cpm_tone(uint8_t *pixels, size_t w, size_t h, const uint8_t *table,
              int economy, int cleanup, int preserve) {
    if (!pixels || !w || !h || w>5100 || h>8400) return;
    if (economy<0) economy=0;
    if (economy>50) economy=50;
    uint8_t curve[256];
    for (int i=0;i<256;i++) {
        int gray=table[i];
        if (cleanup && gray>165) {
            gray+= (gray-165)*3/8;
            if (gray>=237) gray=255;
        }
        curve[i]=(uint8_t)gray;
    }
    uint8_t prior[9][5100];
    for (size_t y=0;y<h;y++) {
        uint8_t *dst=pixels+y*w;
        uint8_t *row=prior[y%9];
        memcpy(row,dst,w);
        const uint8_t *above=prior[(y>=8 ? y-8 : 0)%9];
        const uint8_t *below=(y+8<h ? pixels+(y+8)*w : row);
        for (size_t x=0;x<w;x++) {
            int v=row[x], out=curve[v];
            if (economy) {
                int protect = preserve && v<120 &&
                    (row[x>=8 ? x-8 : x]-v>72 || row[x+8<w ? x+8 : x]-v>72 ||
                     above[x]-v>72 || below[x]-v>72);
                if (!protect) out+=((255-out)*economy+50)/100;
            }
            dst[x]=(uint8_t)out;
        }
    }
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
