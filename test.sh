#!/bin/sh
# Offline only. Does not submit a print job or open the USB device.
set -eu
cd "$(dirname "$0")"
base=${1:-}
[ -x "$base/rastertocapt" ] && [ -f "$base/LBP29B.PPD" ] || { echo "Usage: $0 path/to/payload"; exit 1; }
d=$(mktemp -d "${TMPDIR:-/private/tmp}/LBP2900B-test.XXXXXXXX")
f="$base/rastertocapt"
ppd="$base/LBP29B.PPD"
codesign --verify --strict "$f"
cupstestppd -q -W filters "$ppd"
for page in A4 A5 Letter; do
    /usr/sbin/cupsfilter -p "$ppd" -o PageSize="$page" -m application/vnd.cups-raster tests/A4.pdf > "$d/$page.raster" 2> "$d/$page.log"
    python3 tests/simulate.py "$f" "$d/$page.raster" "$ppd"
done
/usr/sbin/cupsfilter -p "$ppd" -o PageSize=A4 -o MediaType=Heavy -o captTonerSave=True -m application/vnd.cups-raster tests/A4.pdf > "$d/eco.raster" 2> "$d/eco.log"
python3 tests/simulate.py "$f" "$d/eco.raster" "$ppd" --model LBP2900B --fragments
python3 tests/simulate.py "$f" "$d/A4.raster" "$ppd" 2 --repeat 2 --paper --counter 65535 --fragments
python3 tests/simulate.py "$f" "$d/A4.raster" "$ppd" --mac-id --fragments
for fault in wrong-serial bad-raster truncated-raster bad-reply short-status wrong-device; do
    python3 tests/simulate.py "$f" "$d/A4.raster" "$ppd" "--$fault"
done
python3 -B tests/frame.py "$f" "$d/A4.raster" "$ppd" "$d/frames.raster"
echo "13 tests passed. Files in $d"
