#!/bin/zsh
# Usage: ./test.sh [modes|stream|display]   ("display" briefly adds a monitor)
cd "${0:A:h}"; mkdir -p build
clang -c -fobjc-arc -mmacosx-version-min=13.0 Sources/VirtualDisplay.m -o build/VirtualDisplay-test.o || exit 1
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header Sources/VirtualDisplay.h \
  $(ls Sources/*.swift | grep -v /main.swift) tools/selftest/main.swift build/VirtualDisplay-test.o -o build/selftest || exit 1
r=0
for t in "modes" "stream" "display 2560 1600 60 retina" "display 2560 1600 120" "display 2560 1600 120 retina" "display 1920 1200 120" "display 1920 1200 120 retina" "display 2400 1080 90"; do
  [[ -z $1 || $t == $1* ]] && { build/selftest ${=t} || r=1 }
done; exit $r
