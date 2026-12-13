#!/bin/bash
# Runs the Swift Testing suites with Command Line Tools only (no Xcode).
# Plain `swift test` fails with "no such module 'Testing'" here; these flags point
# the compiler and linker at the CLT copy of Testing.framework and its interop dylib.
set -euo pipefail
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
cd "$(dirname "$0")/.."
exec swift test -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" \
  -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
