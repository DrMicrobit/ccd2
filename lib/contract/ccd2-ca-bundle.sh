#!/usr/bin/env bash
#
# ccd2-ca-bundle - Trust extra CA certificates (e.g. those of a TLS-inspecting
# proxy) without root: write <out-dir>/bundle.pem, the image's system CA
# certificates plus <extra-pem>, and <out-dir>/wgetrc, the user's ~/.wgetrc plus
# a ca_certificate line for the bundle.
#
# The entrypoint runs it as node at every start when the launcher mounted extra
# CA certificates; the launcher then points SSL_CERT_FILE, CURL_CA_BUNDLE,
# GIT_SSL_CAINFO, REQUESTS_CA_BUNDLE and WGETRC at these files. The system store
# itself is left alone: updating it needs root, and the images have no sudo.
#
# The bundle is always written, so those variables never point at a missing
# file: without a PEM certificate in <extra-pem> it holds the system
# certificates only, with a warning. Exit status 1 only if it cannot write.
#
# Usage: ccd2-ca-bundle <extra-pem> <out-dir> [<system-bundle>]

set -uo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: ccd2-ca-bundle <extra-pem> <out-dir> [<system-bundle>]" >&2
    exit 2
fi
extra="$1"
out="$2"
system="${3:-/etc/ssl/certs/ca-certificates.crt}"
bundle="$out/bundle.pem"

# write_file <file>: write stdin next to <file>, then rename it, so a reader
# never sees half a file; status 1 on failure (it runs in a pipeline's subshell,
# so the callers exit)
write_file() {
    local tmp
    tmp="$(dirname "$1")/.$(basename "$1").$$"
    if ! { cat > "$tmp" && mv -f "$tmp" "$1"; }; then
        rm -f "$tmp"
        echo "Error: cannot write $1" >&2
        exit 1
    fi
}

{
    # Missing in images without ca-certificates (debian:*-slim)
    if [[ -r "$system" ]]; then
        cat "$system"
        echo
    fi
    if grep -q -e '-----BEGIN CERTIFICATE-----' "$extra" 2>/dev/null; then
        cat "$extra"
        echo
    else
        echo "Warning: no PEM certificate in $extra, trusting the system CA certificates only" >&2
    fi
} | write_file "$bundle" || exit 1

# WGETRC replaces ~/.wgetrc, so its settings are carried over (read at start)
{
    if [[ -n "${HOME:-}" && -f "$HOME/.wgetrc" ]]; then
        cat "$HOME/.wgetrc"
        echo
    fi
    printf 'ca_certificate = %s\n' "$bundle"
} | write_file "$out/wgetrc" || exit 1
