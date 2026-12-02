#!/bin/bash
# Build the Apple IIe version and run it in LinApple (set LINAPPLE in tools.cfg). Plays from the program file, not a disk.
set -e
cd "$(dirname "$0")"
[ ! -f tools.cfg ] || . ./tools.cfg
LINAPPLE=${LINAPPLE:-linapple}
make -s apple2
cp hal/apple/ii/linapple.conf build/apple2/linapple.conf
exec "$LINAPPLE" -c "$PWD/build/apple2/linapple.conf" -P "$PWD/build/apple2/droid.apl"
