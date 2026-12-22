#!/bin/sh
# Run a command in the SWALI toolchain container, with the repository mounted
# at /work and USB passed through for the ICD3. Without arguments, opens a
# shell.
#
#   container/run.sh make -C prj/beijing
#   container/run.sh swali-flash prj/beijing/dist/default/production/beijing.production.hex
#   container/run.sh mplab_ide
set -e

IMAGE=${SWALI_IMAGE:-swali-xc8}
repo=$(cd "$(dirname "$0")/.." && pwd)

# Persistent home for the container user: IDE settings, Java and IPE state.
home=${XDG_DATA_HOME:-$HOME/.local/share}/swali-container/home
mkdir -p "$home"

if ! podman image exists "$IMAGE"; then
    podman build -t "$IMAGE" "$repo/container"
fi

[ $# -eq 0 ] && set -- bash

tty=
[ -t 0 ] && tty=-t

# X11 display for the MPLAB X IDE (works through XWayland as well).
x11=
if [ -n "$DISPLAY" ] && [ -d /tmp/.X11-unix ]; then
    x11="-e DISPLAY=$DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix:ro"
    if [ -n "$XAUTHORITY" ] && [ -f "$XAUTHORITY" ]; then
        x11="$x11 -v $XAUTHORITY:/tmp/.Xauthority:ro -e XAUTHORITY=/tmp/.Xauthority"
    fi
fi

# /dev/bus/usb is bind-mounted rather than passed with --device: the ICD3
# re-enumerates when it loads new firmware, so its device node changes.
exec podman run --rm -i $tty \
    --userns=keep-id --group-add keep-groups \
    --security-opt label=disable \
    -v /dev/bus/usb:/dev/bus/usb \
    -v "$repo":/work \
    -v "$home":/tmp/home \
    -w /work -e HOME=/tmp/home \
    --passwd-entry "$(id -un):*:$(id -u):$(id -g)::/tmp/home:/bin/sh" \
    $x11 \
    "$IMAGE" "$@"
