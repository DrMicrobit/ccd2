#!/bin/bash
# Easy install of ccd2 with the site package home (lib/macos/easy-install.sh, docs/macos.md).
# Run it in Terminal as your normal user, not with sudo: bash <this file>
bash "$(dirname "$0")/lib/macos/easy-install.sh" home ${1+"$@"}
rc=$?
if [[ -t 0 ]]; then
    read -r -p "Press Return to close. "
fi
exit "$rc"
