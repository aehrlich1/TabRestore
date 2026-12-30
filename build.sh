#!/bin/sh
# Local rebuild using Apple's Command Line Tools. Does not launch anything.
set -eu
cd "$(dirname "$0")"
target="./build/TabRestore.app"
mkdir -p "$target/Contents/MacOS"
cp Info.plist "$target/Contents/Info.plist"
mkdir -p "$target/Contents/Resources"
cp TabRestore.icns "$target/Contents/Resources/TabRestore.icns"
/usr/bin/xcrun swiftc -target "$(uname -m)-apple-macosx13.0" TabRestore.swift -o "$target/Contents/MacOS/TabRestore"
/usr/bin/codesign --force --sign - "$target"
/usr/bin/codesign --verify --strict "$target"
"$target/Contents/MacOS/TabRestore" --test
printf 'Built %s/%s\n' "$PWD" "$target"
