#!/bin/bash
# Start hook of the playwright kit, run by the entrypoint as node for any
# container command: say when the browser the project's Playwright needs is not
# in the shared volume yet, and how to install it on the host (ccd fetch). The
# browsers cannot be downloaded through the firewall. Only informs: a missing
# browser never stops the command or makes the entrypoint warn.
/usr/local/bin/ccd2-playwright-check --quiet || true
