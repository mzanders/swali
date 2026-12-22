#!/bin/sh
# Program a hex file into a PIC18F2580 with an MPLAB ICD 3.
#
# usage: swali-flash <file.hex> [extra ipecmd options]
#
# Useful extra options:
#   -W5.0   power the target from the ICD3 at 5.0 V
#   -Y      verify after programming
set -e

if [ $# -lt 1 ] || [ ! -f "$1" ]; then
    echo "usage: $(basename "$0") <file.hex> [extra ipecmd options]" >&2
    exit 1
fi

hex=$(realpath "$1")
shift

# ipecmd writes its log files to the current directory.
cd "$HOME"
exec ipecmd.sh -TPICD3 -P18F2580 -F"$hex" -M -OL "$@"
