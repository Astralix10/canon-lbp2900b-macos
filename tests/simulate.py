#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline CUPS/Canon LBP2900 simulator. No printer or spooler calls.

Run with a local filter, a macOS CUPS raster, its PPD and an expected page count.
--repeat 2 repeats the raster in RAM. --paper tests a transient paper shortage.
--fragments splits CAPT replies. Fault options verify safe rejection before a job.
The Hi-SCoA reference decoder follows the captdriver format (A. Galakhov et al.).
"""
import argparse
import os
from pathlib import Path
import re
import selectors
import socket
import struct
import subprocess
import sys
import time

def check(ok, message):
    if not ok:
        raise ValueError(message)

def u16(data, offset=0):
    return struct.unpack_from('<H', data, offset)[0]

def decode_band(data, stride, max_size):
    """Decode a Hi-SCoA band with the LBP2900 default dictionary."""
    bits = ''.join(f'{v ^ 0x43:08b}' for v in data)
    pos = 0
    def read(n):
        nonlocal pos
        pos += n
        check(pos <= len(bits), 'truncated Hi-SCoA code')
        return int(bits[pos-n:pos], 2) if n else 0
    def unary(limit):
        n = 0
        while n < limit and read(1):
            n += 1
        return n

    origin = [stride, 0, stride - 7, 1, 0, 4]
    remembered = []
    out = bytearray()
    prefix = 0
    while True:
        check(len(out) <= max_size, 'oversized Hi-SCoA band')
        op = unary(8)
        if op == 7:
            check(not prefix and read(2) == 0, 'bad band terminator')
            check(len(data) % 4 == 0 and len(bits) - pos <= 32 and
                  '0' not in bits[pos:], 'bad band padding')
            return bytes(out)
        if op == 8:
            continue
        if op == 6 and not read(1):
            n = read(2)
            prefix = 128 * ((2 << n) - 1 - read(n))
            continue
        if op in (1, 6) or (op == 2 and read(1)):
            check(prefix == 0, 'unexpected prefix on literal')
            if op == 1:
                b = remembered.pop(15 - read(4))
            else:
                b = 0 if op == 6 else read(8)
            remembered = [b] + remembered[:15]
            out.append(b)
        else:
            n = unary(6)
            if n == 0:
                length = 1 if not read(1) else 3 - read(1)
            else:
                length = 0 if n == 6 else (4 << n) - 1 - read(n + 1)
            length += prefix
            distance = origin[op]
            check(0 < distance <= len(out) and length > 0, 'invalid Hi-SCoA reference')
            out.extend((out[-distance:] * ((length+distance-1)//distance))[:length])
            if op in (2, 5):
                origin[op], origin[op-2] = origin[op-2], origin[op]
        prefix = 0

def verify_pixels(raster, pages):
    """Compare every raster byte, including the driver's horizontal padding."""
    check(raster[:4] in (b'3SaR', b'RaS3'), 'pixel test requires uncompressed CUPS v3')
    order = '<' if raster[:4] == b'3SaR' else '>'
    pos = 4
    for number, (params, bands) in enumerate(pages, 1):
        header = raster[pos:pos+1796]
        pos += 1796
        width, height, media, _, bpp, line, _, color, _, rows = struct.unpack_from(
            order + '10I', header, 372)
        check(bpp == 1 and color == 3 and rows > 0, 'not a monochrome test raster')
        stride, sent_h, sent_w, paper_h = struct.unpack_from('<4H', params, 26)
        dx, dy = struct.unpack_from(order + '2I', header, 276)
        pw, ph = struct.unpack_from(order + '2I', header, 352)
        check((dx, dy) == (600, 600), 'expected a 600 dpi input raster')
        # The supplied A4.pdf has generous margins and must stay at
        # 100%. Compare every dot inside the physical CAPT window.
        if (width, height) == (4958, 7017):
            check((stride, sent_h, sent_w, paper_h) == (592, 6780, 4722, 6780),
                  'wrong CAPT window')
            check(params[12] == media and params[19] == struct.unpack_from(order+'I',header,452)[0],
                  'incorrect A4 media or toner')
            check(len(bands)==97, 'wrong A4 band count')
            result = b''.join(decode_band(b, stride, stride*70) for b in bands)
            check(len(result)==stride*sent_h, 'bad decoded length')
            for y in range(sent_h):
                k = pos + (y+118)*line
                row = int.from_bytes(raster[k:k+line], 'big')
                content = (row >> (8*line-118-sent_w)) & ((1<<sent_w)-1)
                expected = content << (8*stride-sent_w)
                actual = int.from_bytes(result[y*stride:(y+1)*stride], 'big')
                check(expected == actual, f'unexpected scale or shift at row {y}')
            pos += line*height
            continue
        full_page = abs(sent_w - pw*dx/72) < 10 and abs(paper_h - ph*dy/72) < 10
        image_area = paper_h == height and sent_w == width
        check(sent_h == height and (full_page or image_area), 'wrong page dimensions')
        check(params[12] == media, 'wrong media type')
        check(params[19] == struct.unpack_from(order + 'I', header, 452)[0],
              'wrong toner save setting')
        check(stride == (line + 3) & ~3, 'wrong 32-bit row alignment')
        paper_key = header[1732:1796].split(b'\0')[0]
        codes = {b'A4': 2, b'A5': 3, b'B5': 7, b'Executive': 10, b'Legal': 12,
                 b'Letter': 13, b'EnvC5': 21, b'Env10': 22, b'EnvMonarch': 23,
                 b'EnvDL': 24, b'3x5': 64, b'PRC16K': 212}
        if paper_key in codes:
            check(params[4] == codes[paper_key], f'wrong page size {paper_key!r}')
        check(len(bands) == (height + rows - 1)//rows, 'wrong band count')
        pad_l = bytes((stride - line)//2)
        pad_r = bytes(stride - line - len(pad_l))
        for index, data in enumerate(bands):
            nlines = min(rows, height - index * rows)
            expected = b''.join(pad_l + raster[i:i+line] + pad_r
                                for i in range(pos, pos+nlines*line, line))
            decoded = decode_band(data, stride, stride*nlines)
            check(len(decoded) == nlines * stride and decoded == expected,
                  f'pixel mismatch on page {number}, band {index+1}')
            pos += nlines * line
    check(pos == len(raster), 'raster did not match all transmitted pages')

class Printer:
    JOB = 0x1234

    def __init__(self, back, args):
        self.back = back
        self.args = args
        self.pages = []
        self.pending = bytearray()
        self.requests = bytearray()
        self.setup = []
        self.started = self.ended = self.identified = False
        self.ejected = self.fired = self.xstatus = self.packets = 0
        self.empty = self.blinked = False
        self.page = None
        self.chunks = []

    def flush_chunk(self):
        if self.chunks and time.monotonic() >= self.chunks[0][0]:
            _, chunk = self.chunks.pop(0)
            self.back.sendall(chunk)

    def counter(self, count):
        return (self.args.counter + count) & 0xFFFF

    def side(self, sock, chunk):
        self.requests.extend(chunk)
        while len(self.requests) >= 4:
            cmd, _, size = struct.unpack_from('>BBH', self.requests)
            if len(self.requests) < 4 + size:
                return
            self.requests = self.requests[4+size:]
            if cmd == 4:
                self.identified = True
                device = b'LBP3000' if self.args.wrong_device else self.args.model.encode('ascii')
                if self.args.mac_id or self.args.wrong_serial:
                    serial = b'DIFFERENT' if self.args.wrong_serial else b'SIMULATED'
                    payload = b'MFG:Canon;MDL:Canon CAPT USB Device;SERN:' + serial + b';'
                else:
                    payload = b'MFG:Canon;MDL:' + device + b';CMD:CAPT;CLS:PRINTER;'
            elif cmd == 2:
                payload = b''
            elif cmd in (3, 8):
                payload = b'\x01'
            else:
                raise ValueError(f'unknown CUPS request {cmd}')
            sock.sendall(struct.pack('>BBH', cmd, 1, len(payload)) + payload)

    def stdout(self, chunk):
        self.pending.extend(chunk)
        while len(self.pending) >= 4:
            command, size = struct.unpack_from('<HH', self.pending)
            check(size >= 4, 'invalid CAPT length')
            if len(self.pending) < size:
                return
            body = bytes(self.pending[4:size])
            self.pending = self.pending[size:]
            self.packets += 1
            self.packet(command, body)

    def packet(self, cmd, payload):
        check(self.identified and not self.ended, 'unexpected CAPT traffic')
        answer = b'\0\0'
        if cmd == 0xA1A1:
            if self.args.bad_reply:
                cmd = 0xFFFF
            elif self.args.mac_id:
                answer = bytes(52)
        elif cmd == 0xA2A0:
            check(not self.started, 'duplicate JOB_BEGIN')
            self.started = True
            answer += struct.pack('<H', self.JOB)
        elif cmd == 0xA0A8:
            self.xstatus += 1
            answer = bytearray(52)
            if self.empty:
                answer[0], answer[8] = 2, 4  # paper missing while processing
            elif self.blinked:
                self.ejected = self.fired
            count = len(self.pages)
            struct.pack_into('<4H', answer, 14, self.counter(count), self.counter(self.fired),
                             self.counter(self.ejected), self.counter(self.ejected))
            struct.pack_into('<H', answer, 34, self.counter(count))
            if self.args.short_status:
                answer = answer[:39]
        elif cmd == 0xE1A1:
            check(self.started and len(payload) >= 20, 'bad JOB_SETUP')
            check(u16(payload, 18) == self.JOB,
                  f'wrong JOB_SETUP ID {u16(payload, 18):04x}, expected {self.JOB:04x}')
            page, flag = u16(payload, 4), payload[16]
            self.setup.append((flag, page))
            if flag == 6 and self.args.paper and page == self.counter(1):
                self.empty = True
        elif cmd == 0xE1A2:
            if self.empty:
                self.blinked = True
                self.empty = False
        elif cmd == 0xD0A9:
            check(self.started and self.page is None, 'duplicate page setup')
            params = {}
            while payload:
                code, size = struct.unpack_from('<HH', payload)
                check(4 <= size <= len(payload) and code not in params, 'bad parameter block')
                params[code] = payload[4:size]
                payload = payload[size:]
            check(list(params) == [0xD0A0, 0xD0A4, 0xD0A1, 0xD0A2] and
                  len(params[0xD0A0]) == 40 and
                  params[0xD0A4] == bytes.fromhex('01 04 01 01 00 f9 00 00'),
                  'bad page setup or Hi-SCoA parameters')
            self.page = (params[0xD0A0], [])
            return
        elif cmd == 0xC0A0:
            check(self.page is not None and payload, 'unexpected print data')
            self.page[1].append(payload)
            return
        elif cmd == 0xC0A4:
            check(self.page and self.page[1] and not payload, 'bad end of page')
            self.pages.append(self.page)
            self.page = None
            return
        elif cmd == 0xE0A7:
            self.fired += 1
            check(u16(payload) == self.counter(self.fired) and self.fired == len(self.pages),
                  'wrong FIRE page')
            if not self.args.paper or self.fired != 1:
                self.ejected = self.fired
        elif cmd == 0xE0A9:
            check(self.started and u16(payload) == self.JOB, 'wrong JOB_END ID')
            self.ended = True
        elif cmd not in (0xA3A2, 0xE0A0):
            raise ValueError(f'unexpected CAPT command {cmd:04x}')
        packet = struct.pack('<HH', cmd, 4 + len(answer)) + answer
        if self.args.fragments:
            # The 56-byte status length (0x38) can be mistaken for BCD at byte 38.
            check(not self.chunks, 'new request before reply completed')
            now = time.monotonic()
            start = 0
            for end in (2, 6, 38, len(packet)):
                if start < end <= len(packet):
                    self.chunks.append((now + 0.003 * (1 + len(self.chunks)), packet[start:end]))
                    start = end
        else:
            self.back.sendall(packet)

    def verify(self, code, log, raster):
        n = self.args.pages
        check(not self.pending and not self.requests, 'incomplete packets')
        if self.args.wrong_device or self.args.wrong_serial or self.args.bad_raster or self.args.truncated_raster:
            check(code > 0 and not self.packets and 'ERROR:' in log,
                  'wrong device or malformed input should not start a job')
            reason = 'wrong serial' if self.args.wrong_serial else 'wrong device' if self.args.wrong_device else 'malformed raster'
            print(f'PASS {reason} rejected before first CAPT command')
            return
        if self.args.short_status:
            check(code > 0 and self.xstatus == 1 and not self.started and 'ERROR:' in log,
                  'truncated status should stop printing')
            print('PASS short status rejected before JOB_BEGIN')
            return
        if self.args.bad_reply:
            check(code > 0 and self.packets == 1 and not self.started and 'ERROR:' in log,
                  'malformed printer response should stop printing')
            print('PASS invalid CAPT response rejected before JOB_BEGIN')
            return
        check(code == 0 and 'ERROR:' not in log and 'WARNING:' not in log, 'filter error')
        check(self.ended and self.ejected == self.fired == len(self.pages) == n,
              'wrong number of completed pages')
        expected = [(1, 0)] + [(flag, self.counter(i)) for i in range(1, n+1)
                               for flag in (2, 6)] + [(4, self.counter(n))]
        check(self.setup == expected and self.xstatus >= n, 'bad CAPT setup sequence')
        progress = re.findall(r'^PAGE: (\d+) 1$', log, re.M)
        check(progress == list(map(str, range(1, n+1))), 'incorrect CUPS page progress')
        if self.args.paper:
            check(self.blinked and 'STATE: +media-empty' in log and
                  log.rfind('STATE: -media-empty') > log.rfind('STATE: +media-empty'),
                  'paper shortage not reported or not cleared')
        if not self.args.protocol_only:
            verify_pixels(raster, self.pages)
        bands = [b for _, data in self.pages for b in data]
        print(f'PASS pages={n} packets={self.packets} status={self.xstatus} bands={len(bands)} '
              f'compressed={sum(map(len, bands))} pixels={"skipped" if self.args.protocol_only else "match"} '
              f'paper_recovery={self.blinked}')

# Only the child maps descriptors. No real CUPS backend, printer URI, or spool file.
LAUNCH = """
import os, sys
back, side = map(int, sys.argv[1:3])
os.dup2(back, 3)
os.dup2(side, 4)
os.execv(sys.argv[3], sys.argv[3:])
"""

def run(args):
    data = args.raster.read_bytes()
    if args.bad_raster:
        check(data[:4] in (b'3SaR', b'RaS3'), 'expected v3 raster')
        data = data[:280] + bytes(8) + data[288:]  # invalid x/y resolution
    elif args.truncated_raster:
        data = data[:2500]  # incomplete first band
    raster = data + data[4:] * (args.repeat-1)
    env = dict(os.environ, PPD=str(args.ppd.resolve()), PRINTER='test_LBP2900',
               DEVICE_URI='usb://Canon/LBP2900?serial=SIMULATED')
    test_meter = getattr(args, 'meter_dir', None)
    if test_meter:
        import pwd
        env.update(PRINTER='LBP2900B_USB', CPM_TEST_ROOT=str(test_meter.resolve()))
        test_user = pwd.getpwuid(os.getuid()).pw_name
    else:
        test_user = 'test'
    check(args.ppd.is_file(), 'PPD missing')
    back, back_child = socket.socketpair()
    side, side_child = socket.socketpair()
    log = bytearray()
    with back, side, back_child, side_child, selectors.DefaultSelector() as mux:
        printer = Printer(back, args)
        fds = (back_child.fileno(), side_child.fileno())
        cmd = [sys.executable, '-c', LAUNCH, *map(str, fds), str(args.filter.resolve()),
               '1', test_user, 'offline', '1', '']
        with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, pass_fds=fds, env=env) as proc:
            back_child.close()
            side_child.close()
            for f in (proc.stdout, proc.stderr, side):
                mux.register(f, selectors.EVENT_READ)
            os.set_blocking(proc.stdin.fileno(), False)
            mux.register(proc.stdin, selectors.EVENT_WRITE)
            sent = 0
            deadline = time.monotonic() + 30
            try:
                while mux.get_map():
                    check(time.monotonic() < deadline, 'filter timed out')
                    printer.flush_chunk()
                    for key, _ in mux.select(0.001 if printer.chunks else 0.5):
                        f = key.fileobj
                        if f == proc.stdin:
                            try:
                                sent += os.write(key.fd, raster[sent:sent+4096])
                            except BlockingIOError:
                                continue
                            except BrokenPipeError:
                                sent = len(raster)
                            if sent == len(raster):
                                mux.unregister(f)
                                f.close()
                            continue
                        chunk = os.read(key.fd, 65536)
                        if not chunk:
                            mux.unregister(f)
                        elif f == proc.stderr:
                            log.extend(chunk)
                        elif f == side:
                            printer.side(side, chunk)
                        else:
                            printer.stdout(chunk)
                code = proc.wait(timeout=2)
                printer.verify(code, log.decode(errors='replace'), raster)
                if test_meter:
                    path = test_meter/str(os.getuid())/'1.cpm'
                    if code == 0:
                        fields = path.read_text().split()
                        source = data[1800:]
                        ones = [bin(n).count('1') for n in range(256)]
                        dots = sum(map(ones.__getitem__,source))*args.repeat
                        check(fields[:2] == ['CPM1','1'], 'wrong meter identity')
                        check(list(map(int,fields[4:])) ==
                              [args.repeat,dots,4958*7017*args.repeat,0], 'meter count differs from raster')
                        print('PASS simulated job, exact dot count, no document data')
                    else:
                        check(not path.exists(), 'failed job wrote a meter record')
            except BaseException:
                if proc.poll() is None:
                    proc.kill()
                print(log[-1600:].decode(errors='replace'), file=sys.stderr)
                raise

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('filter', type=Path)
    parser.add_argument('raster', type=Path)
    parser.add_argument('ppd', type=Path)
    parser.add_argument('pages', type=int, nargs='?', default=1)
    parser.add_argument('--meter-dir',type=Path,help='only with the CPM_TEST_METER build')
    parser.add_argument('--repeat', type=int, default=1)
    parser.add_argument('--counter', type=int, default=23)
    parser.add_argument('--model', default='LBP2900')
    parser.add_argument('--protocol-only', action='store_true', help='skip v3 raster comparison')
    parser.add_argument('--paper', action='store_true')
    parser.add_argument('--fragments', action='store_true')
    faults = parser.add_mutually_exclusive_group()
    faults.add_argument('--mac-id', action='store_true')
    faults.add_argument('--wrong-serial', action='store_true')
    faults.add_argument('--bad-reply', action='store_true')
    faults.add_argument('--short-status', action='store_true')
    faults.add_argument('--wrong-device', action='store_true')
    faults.add_argument('--bad-raster', action='store_true')
    faults.add_argument('--truncated-raster', action='store_true')
    run(parser.parse_args())
