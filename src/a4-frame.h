/* SPDX-License-Identifier: GPL-3.0-or-later
 * LBP2900B USB 1.0.2, 2026-12-20.
 */
#pragma once
#include "std.h"
#include <cups/raster.h>

/* For full A4 input, read exactly one page, return owned packed K pixels
 * and adjust the header to the printer's physical window. Other formats
 * stay on the original streaming path and return NULL without reading. */
uint8_t *prepare_a4_frame(cups_raster_t *raster, cups_page_header2_t *header);
