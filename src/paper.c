/* LBP2900B USB, modified 2026-12-20. Changes listed in README.md. */
/*
 * Copyright (C) 2013 Alexey Galakhov <agalakhov@gmail.com>
 *
 * Licensed under the GNU General Public License Version 3
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

#include "paper.h"
#include <cups/raster.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

void page_set_dims(struct page_dims_s *dims, const struct cups_page_header2_s *header)
{
    /* Only the raster produced by the accompanying monochrome PPD. */
    if (header->HWResolution[0] != 600 || header->HWResolution[1] != 600 ||
        header->cupsColorSpace != CUPS_CSPACE_K || header->cupsBitsPerPixel != 1 ||
        header->cupsBitsPerColor != 1 || header->cupsMediaType > 5 ||
        header->cupsWidth < 1000 || header->cupsWidth > 5100 ||
        header->cupsHeight < 2000 || header->cupsHeight > 8400 ||
        header->cupsBytesPerLine != (header->cupsWidth + 7) / 8) {
        fprintf(stderr, "ERROR: CAPT: invalid raster. Expected 600 dpi, 1 bit black.\n");
        exit(1);
    }
    dims->media_type = header->cupsMediaType;
    snprintf(dims->media_size, sizeof(dims->media_size), "%.63s", header->cupsPageSizeName);
    dims->paper_width  = header->cupsWidth;
    dims->paper_height = header->cupsHeight;
    dims->toner_save = !!header->cupsInteger[0];
    dims->ink_k = header->cupsInteger[1] & 7;
    dims->manual_duplex = !!header->cupsInteger[2];
    /* Use raster bytes, padded to a 32-bit boundary. A4 is 591 -> 592. */
    dims->line_size = (header->cupsBytesPerLine + 3u) & ~3u;
    dims->num_lines = header->cupsHeight;
    dims->band_size = 70;
    dims->margin_height = header->Margins[1];
    dims->margin_width = header->Margins[0];
    dims->media_adapt = 0x11;
}
