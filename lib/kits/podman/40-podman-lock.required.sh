#!/bin/bash
# Required start hook of the podman kit, run as node before the container
# command. Two containers that write to the same podman storage can damage it:
# each has its own /tmp and /dev/shm, where podman keeps its locks and state. So
# the first container of a project locks the volume and a second one is refused.
#
# The background process inherits file descriptor 9 and with it the lock. It ends
# with the container, however that ends, so no stale lock is left behind.

dir="$HOME/.local/share/containers"
if ! { exec 9>"$dir/.ccd2-lock"; } 2>/dev/null; then
    echo "podman kit: cannot write to $dir" >&2
    exit 1
fi
if ! flock -n 9; then
    echo "podman kit: another container of this project is running and uses its podman storage." >&2
    echo "Only one at a time can: end the other session first." >&2
    exit 1
fi
setsid sleep infinity </dev/null >/dev/null 2>&1 &
