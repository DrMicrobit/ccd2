#!/bin/bash
# Start hook of the uvpython kit (venv feature), run by the
# entrypoint as node for any container command: podman creates the named
# .venv volume root-owned, so hand it to node via the sudo helper.
# CCD2_PROJECT_DIR (/workspace/<dir>) is set by ccd.
if [[ -n ${CCD2_PROJECT_DIR:-} && -d $CCD2_PROJECT_DIR/.venv && ! -w $CCD2_PROJECT_DIR/.venv ]]; then
    sudo /usr/local/bin/ccd2-chown-venv
fi
