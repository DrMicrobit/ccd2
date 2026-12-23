#!/bin/bash
# Easy install of ccd2 with the site package home (lib/linux/easy-install.sh, docs/linux.md).
# Run it in a terminal as your normal user, not with sudo: bash <this file>
exec bash "$(dirname "$0")/lib/linux/easy-install.sh" home ${1+"$@"}
