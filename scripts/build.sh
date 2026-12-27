#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/InternetSpeed.app"
mkdir -p "$APP/Contents/MacOS" "$BUILD/architectures"

for arch in arm64 x86_64; do
  swiftc -parse-as-library -target "$arch-apple-macosx13.0" -O \
    -whole-module-optimization -framework AppKit -framework SwiftUI -framework Combine \
    "$ROOT/Sources/InternetSpeed.swift" -o "$BUILD/architectures/InternetSpeed-$arch"
done

lipo -create "$BUILD/architectures/InternetSpeed-arm64" \
  "$BUILD/architectures/InternetSpeed-x86_64" -output "$APP/Contents/MacOS/InternetSpeed"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
printf 'Built %s\n' "$APP"
