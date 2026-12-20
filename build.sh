#!/bin/sh
# Build the arm64 driver and an independent macOS package. No installation.
set -eu
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
out=$(mktemp -d "${TMPDIR:-/private/tmp}/LBP2900B-build.XXXXXXXX")
chmod 755 "$out"
root="$out/payload"
mkdir -p "$root"
xcrun clang -arch arm64 -mmacosx-version-min=14.0 -D_DARWIN_C_SOURCE -std=gnu99 -O2 -Wall -Wextra -Werror -fstack-protector-strong src/*.c -lcups -o "$root/rastertocapt"
codesign --verify --strict "$root/rastertocapt"
[ "$(lipo -archs "$root/rastertocapt")" = arm64 ]
install -m 0644 LBP29B.PPD COPYING AUTHORS "$root/"
cupstestppd -W filters -q "$root/LBP29B.PPD"
for s in scripts/preinstall scripts/postinstall; do sh -n "$s"; done
pkgbuild --root "$root" --install-location /Library/Printers/LBP2900BNative/1.0.2 --identifier local.lbp2900b.usb.arm64.v102 --version 1.0.2 --ownership recommended --scripts scripts "$out/LBP2900B-USB-1.0.2-arm64.pkg"
echo "$out"
