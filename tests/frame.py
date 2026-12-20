#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Test one-dot frames, a blank page and a safe 100% reference, without USB."""
from pathlib import Path
from types import SimpleNamespace
import struct
import sys
import simulate

# Synthetic inclusive page bounds, no real document is included.
frames = [(462,126,4853,6906), (452,117,4842,6860), None,
          (0,0,4957,7016), (350,330,4160,6000)]
def make_frame(box):
    w, h, stride = 4958, 7017, 620
    background = bytes(stride*h)
    if not box:
        return background
    left, top, right, bottom = box
    n = right-left+1
    shift = stride*8-1-right
    horizontal = (((1<<n)-1)<<shift).to_bytes(stride,'big')
    vertical = (((1<<(n-1))|1)<<shift).to_bytes(stride,'big')
    return bytes(top*stride) + horizontal + vertical*(bottom-top-1) + horizontal + bytes((h-1-bottom)*stride)

def check_frames(raw,pages):
    for i, ((params,bands),source) in enumerate(zip(pages,frames)):
        assert struct.unpack_from('<6H',params,22)==(14,14,592,6780,4722,6780)
        decoded = b''.join(simulate.decode_band(b,592,592*70) for b in bands)
        assert len(decoded)==6780*592
        if not source:
            assert not any(decoded)
            continue
        rows=[int.from_bytes(decoded[k:k+592],'big') for k in range(0,len(decoded),592)]
        indexes=[i for i,x in enumerate(rows) if x]
        top,bottom=indexes[0],indexes[-1]
        left=4736-rows[top].bit_length()
        right=4736-(rows[top]&-rows[top]).bit_length()
        assert min(top,6779-bottom,left,4721-right)>=32
        assert rows[top]==rows[bottom]==((1<<(right-left+1))-1)<<(4735-right)
        assert all(r==(1<<(4735-left))|(1<<(4735-right)) for r in rows[top+1:bottom])
        if i in (0,1):
            assert right-left+1==round(.99*(source[2]-source[0]+1))
            assert bottom-top+1==round(.99*(source[3]-source[1]+1))
        if i==4:
            assert (left,top,right,bottom)==tuple(x-118 for x in source)
    print('PASS 5 pages: continuous borders, blank page, unchanged scale for safe content')

def main():
    exe, sample, ppd, out = map(Path, sys.argv[1:])
    head = sample.read_bytes()[:1800]
    assert head[:4] == b'3SaR' and struct.unpack_from('<II',head,376)==(4958,7017)
    with out.open('xb') as f:
        f.write(head[:4])
        for frame in frames:
            f.write(head[4:])
            f.write(make_frame(frame))
    simulate.verify_pixels=check_frames
    opts=SimpleNamespace(filter=exe,raster=out,ppd=ppd,pages=len(frames),repeat=1,
        counter=0,model='LBP2900',protocol_only=False,paper=False,mac_id=True,
        fragments=False,bad_reply=False,wrong_device=False,wrong_serial=False,
        bad_raster=False,truncated_raster=False,short_status=False)
    simulate.run(opts)
if __name__=='__main__':
    main()
