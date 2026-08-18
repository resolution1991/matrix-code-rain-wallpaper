#!/bin/sh
# Runs the package unit tests.
#
# Under a full Xcode toolchain `swift test` just works. Under the standalone
# Command Line Tools the Swift Testing framework (and its companion dylib) live
# outside the default search paths, so we add them explicitly when present.
set -e

FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
USR_LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib

if [ -d "$FRAMEWORKS/Testing.framework" ] && [ -f "$USR_LIB/lib_TestingInterop.dylib" ]; then
    exec swift test \
        -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
        -Xlinker -F -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$USR_LIB"
fi

exec swift test