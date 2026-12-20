#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
cfg=${CONFIGURATION:-debug}
name=CanonPrint
app="$PWD/dist/Canon Print Manager.app"
if [[ "$cfg" == release ]]; then app="$PWD/dist/release/Canon Print Manager.app"; fi
bundle="$app/Contents"
if [[ "$mode" != --build ]]; then
    pkill -f "^$app/Contents/MacOS/CanonPrint( |$)" >/dev/null 2>&1 || true
fi
swift build -c "$cfg" --product "$name"
dir=$(swift build -c "$cfg" --show-bin-path)
mkdir -p "$bundle/MacOS" "$bundle/Resources/ru.lproj"
cp "$dir/$name" "$bundle/MacOS/$name"
if [[ "$cfg" == release ]]; then
    /usr/bin/strip -S "$bundle/MacOS/$name"
fi
cp Assets/{TestSheet.pdf,Printer.png,AppIcon.icns} COPYING "$bundle/Resources/"
cp Assets/Info.plist "$bundle/Info.plist"
codesign --force --sign - --identifier ru.astralix.CanonPrintManager "$app"
codesign --verify --strict "$app"
case "$mode" in
    --build) echo "$app";;
    run) /usr/bin/open -n "$app";;
    --verify) /usr/bin/open -n "$app"; sleep 1; pgrep -x "$name";;
    --screens) mkdir -p "$2"; /usr/bin/open -W -n "$app" --args --snapshots "$2";;
    --debug) lldb -- "$bundle/MacOS/$name";;
    --logs|--telemetry) /usr/bin/open -n "$app"; /usr/bin/log stream --info --style compact --predicate 'process == "CanonPrint"';;
    *) echo "Use run, --build, --verify, --screens DIR, --debug, --logs or --telemetry"; exit 2;;
esac
