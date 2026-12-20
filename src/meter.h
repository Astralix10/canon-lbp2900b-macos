/* SPDX-License-Identifier: GPL-3.0-or-later */
#pragma once
#include <stdint.h>
#include <stddef.h>

uint64_t black_dots(const uint8_t *bytes, size_t count);
void meter_begin(const char *id, const char *user);
void meter_add(uint64_t dots, uint64_t area, int economy);
void meter_finish(void);
