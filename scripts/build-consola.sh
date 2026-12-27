#!/bin/bash
# Builds a standalone "Moonlight Consola.app" for this Mac, signed ad hoc.
# Usage: scripts/build-consola.sh [output folder]
set -e
SOURCE_ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$SOURCE_ROOT/../moonlight-consola-build}
APP="Moonlight Consola.app"

[ -d "$SOURCE_ROOT/libs/mac" ] || (cd "$SOURCE_ROOT" && python3 setup-deps.py)
mkdir -p "$OUT/release" "$OUT/dist"
cd "$OUT/release"
qmake6 "$SOURCE_ROOT/moonlight-qt.pro"
make -j"$(sysctl -n hw.logicalcpu)" release

rm -rf "$OUT/dist/$APP"
cp -R "app/$APP" "$OUT/dist/"
macdeployqt6 "$OUT/dist/$APP" -qmldir="$SOURCE_ROOT/app/gui" -appstore-compliant
codesign --force --deep --sign - "$OUT/dist/$APP"
codesign --verify --deep --strict "$OUT/dist/$APP"
echo "Listo: $OUT/dist/$APP"
