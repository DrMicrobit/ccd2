#!/usr/bin/env bash
#
# ccd2-entrypoint.sh - Drop node's capabilities, set up extra CA certificates
# if mounted, run the kits' start hooks, then exec the container command.
#
# Start hooks, e.g. the .venv chown of uvpython, are run as node
# in sorted order (glob order is sorted). A failing hook only warns, so it never
# blocks the shell.

set -uo pipefail

HOOKS_DIR=/etc/ccd2/entrypoint.d

# Capabilities: podman gives a non-root user the capabilities the launcher adds
# (--cap-add, e.g. NET_ADMIN for the firewall) as ambient capabilities, so node
# could change the firewall rules itself, without sudo. Lower them first (no
# privilege needed) and run this script again: node's hooks and command then
# hold none. The bounding set keeps them, so root reached through sudo (the
# firewall kit's init-firewall.sh) still has them.
cap_eff=0
while read -r key value; do
    if [[ $key == CapEff: ]]; then cap_eff=$value; fi
done </proc/self/status
if [[ $EUID -ne 0 && ! $cap_eff =~ ^0+$ ]]; then
    if command -v setpriv >/dev/null; then
        exec setpriv --inh-caps=-all --ambient-caps=-all -- "$0" "$@"
    fi
    echo "Warning: setpriv not found, node keeps its capabilities (it can change firewall rules)" >&2
fi

# Extra CA certificates, mounted by the launcher, which then points SSL_CERT_FILE
# & co. at the bundle in /etc/ccd2/ca. Written before the hooks: some download.
if [[ -e /etc/ccd2/extra-ca.pem ]]; then
    /usr/local/bin/ccd2-ca-bundle /etc/ccd2/extra-ca.pem /etc/ccd2/ca \
        || echo "Warning: extra CA certificates not set up, TLS through the proxy will fail" >&2
fi

for hook in "$HOOKS_DIR"/*.sh; do
    if [[ -f "$hook" ]]; then
        if ! bash "$hook"; then
            # A kit can declare one setup security-critical by ending it in
            # .required.sh. In particular, the firewall must never let the
            # agent start when loading its requested rules failed.
            if [[ $hook == *.required.sh ]]; then
                echo "ERROR: required start hook $hook failed; not starting the command" >&2
                exit 1
            fi
            echo "Warning: start hook $hook failed" >&2
        fi
    fi
done

exec "$@"
