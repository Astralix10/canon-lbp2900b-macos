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

#include "capt-command.h"

#include "std.h"
#include "word.h"

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
#include <time.h>

#include <cups/cups.h>
#include <cups/sidechannel.h>

static uint8_t capt_iobuf[0x10000];
static size_t  capt_iosize;

static void capt_debug_buf(const char *level, size_t size)
{
	size_t i;
	if (size > capt_iosize)
		size = capt_iosize;
	for (i = 0; i < size; ++i) {
		if (i != 0 && (i % 16) == 0)
			fprintf(stderr, "\n%s: CAPT:", level);
		fprintf(stderr, " %02X", capt_iobuf[i]);
	}
	if (size < capt_iosize)
		fprintf(stderr, "... (%u more)", (unsigned) (capt_iosize - size));
	fprintf(stderr, "\n");
}

static void capt_send_buf(void)
{
	const uint8_t *iopos = capt_iobuf;
	size_t iosize = capt_iosize;

	if (debug) {
		fprintf(stderr, "DEBUG: CAPT: send ");
		capt_debug_buf("DEBUG", 128);
	}

	while (iosize) {
		cups_sc_status_t status;
		uint8_t tmpbuf[128];
		int tmpsize = sizeof(tmpbuf);
		size_t sendsize = iosize;
		if (sendsize > 4096)
			sendsize = 4096;

		if (fwrite(iopos, 1, sendsize, stdout) != sendsize || fflush(stdout)) {
            fprintf(stderr, "ERROR: CAPT: USB output unavailable.\n");
            exit(1);
        }
		iopos += sendsize;
		iosize -= sendsize;

		status = cupsSideChannelDoRequest(CUPS_SC_CMD_DRAIN_OUTPUT,
				(char *) tmpbuf, &tmpsize, 1.0);
		if (status != CUPS_SC_STATUS_OK) {
			if (status == CUPS_SC_STATUS_TIMEOUT) {
				/* Overcome race conditions in usb backend */
				fprintf(stderr, "DEBUG: CAPT: output already empty, not drained\n");
			} else {
				fprintf(stderr, "ERROR: CAPT: no reply from backend, err=%i\n",
					(int) status);
				exit(1);
			}
		}
	}
}

/* The printer splits a response after the first 6 bytes. CUPS can
 * further fragment either part. Bound the total time for one packet. */
static void read_through(size_t end, uint64_t deadline)
{
    while (capt_iosize < end) {
        uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC);
        if (now >= deadline || end > sizeof(capt_iobuf)) {
            fprintf(stderr, "ERROR: CAPT: USB response timeout.\n");
            exit(1);
        }
        ssize_t n = cupsBackChannelRead((char *)capt_iobuf + capt_iosize,
                    end - capt_iosize, (deadline - now) / 1e9);
        if (n <= 0) {
            fprintf(stderr, "ERROR: CAPT: no reply from printer over USB.\n");
            exit(1);
        }
        capt_iosize += (size_t)n;
    }
}

const char *capt_identify(void)
{
    for (int attempt = 0; attempt < 3; ++attempt) {
        int n = 2047;
        cups_sc_status_t result = cupsSideChannelDoRequest(CUPS_SC_CMD_GET_DEVICE_ID,
                (char *)capt_iobuf, &n, 10.0);
        if (result == CUPS_SC_STATUS_OK && n > 0 && n <= 2047) {
            capt_iobuf[n] = 0;
            return (const char *)capt_iobuf;
        }
        sleep(1);
    }
    fprintf(stderr, "ERROR: CAPT: unable to identify USB printer.\n");
    exit(1);
}

static void capt_copy_cmd(uint16_t cmd, const void *buf, size_t size)
{
	if (capt_iosize + 4 + size > sizeof(capt_iobuf)) {
		fprintf(stderr, "ALERT: bug in CAPT driver, output buffer overflow\n");
		exit(1);
	}
	if (buf)
		memcpy(capt_iobuf + capt_iosize + 4, buf, size);
	else
		size = 0;
	capt_iobuf[capt_iosize + 0] = LO(cmd);
	capt_iobuf[capt_iosize + 1] = HI(cmd);
	capt_iobuf[capt_iosize + 2] = LO(size + 4);
	capt_iobuf[capt_iosize + 3] = HI(size + 4);
	capt_iosize += size + 4;
}

void capt_send(uint16_t cmd, const void *buf, size_t size)
{
	check_cancelled();
	capt_iosize = 0;
	capt_copy_cmd(cmd, buf, size);
	capt_send_buf();
}

void capt_sendrecv(uint16_t cmd, const void *buf, size_t size, void *reply, size_t *reply_size)
{
	capt_send(cmd, buf, size);
    uint64_t deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 15000000000ULL;
    capt_iosize = 0;
    read_through(6, deadline);
    uint16_t length = WORD(capt_iobuf[2], capt_iobuf[3]);
    if (WORD(capt_iobuf[0], capt_iobuf[1]) != cmd || length < 6) {
        fprintf(stderr, "ERROR: CAPT: unexpected response to %04X.\n", cmd);
        exit(1);
    }
    /* Both A1A1 and A0A8 on the LBP2900B report binary lengths.
     * A 56-byte packet must not be mistaken for 38 bytes at a USB split. */
    read_through(length, deadline);
    size_t payload = capt_iosize - 4;
    if (reply && reply_size) {
        if (payload > *reply_size)
            payload = *reply_size;
        memcpy(reply, capt_iobuf + 4, payload);
        *reply_size = payload;
    }
}

void capt_multi_begin(uint16_t cmd)
{
	capt_iobuf[0] = LO(cmd);
	capt_iobuf[1] = HI(cmd);
	capt_iosize = 4;
}

void capt_multi_add(uint16_t cmd, const void *buf, size_t size)
{
	capt_copy_cmd(cmd, buf, size);
}

void capt_multi_send(void)
{
	capt_iobuf[2] = LO(capt_iosize);
	capt_iobuf[3] = HI(capt_iosize);
	capt_send_buf();
}

