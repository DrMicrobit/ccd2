#!/usr/bin/env bash
#
# ccd2-with-ca - Run a build command that downloads over HTTPS, trusting the
# extra CA certificates (e.g. those of a TLS-inspecting proxy) the launcher
# mounted into the build, if any.
#
# When the cache root holds ca/extra-ca.pem, the launchers mount its ca/
# directory read-only into kit and profile builds at /opt/ccd2/cache/ca. This
# writes a bundle (the image's system certificates plus the extra ones, by
# ccd2-ca-bundle) into a temporary directory, points the same variables at it
# as the launchers do at run time (SSL_CERT_FILE, CURL_CA_BUNDLE, GIT_SSL_CAINFO,
# REQUESTS_CA_BUNDLE, WGETRC, NODE_EXTRA_CA_CERTS), runs the command and removes
# the directory again: the certificates never end up in an image layer. Without
# the mount it just runs the command.
#
# Usage in a Dockerfile:  RUN ccd2-with-ca curl -fsSLO https://...
#                         RUN ccd2-with-ca sh -c 'curl ... && ...'
# Exit status: the command's; 1 if the bundle cannot be written.
# CCD2_BUILD_CA_DIR replaces /opt/ccd2/cache/ca (tests).

set -uo pipefail

if [[ $# -lt 1 ]]; then
    echo "Usage: ccd2-with-ca <command> [<args>...]" >&2
    exit 2
fi

extra="${CCD2_BUILD_CA_DIR:-/opt/ccd2/cache/ca}/extra-ca.pem"
if [[ ! -e "$extra" ]]; then
    exec "$@"
fi

dir="$(mktemp -d "${TMPDIR:-/tmp}/ccd2-ca.XXXXXX")" || exit 1
trap 'rm -rf "$dir"' EXIT
# Next to this script (/usr/local/bin, see the contract's Dockerfile)
"$(dirname "$0")/ccd2-ca-bundle" "$extra" "$dir" || exit 1

export NODE_EXTRA_CA_CERTS="$extra"
export SSL_CERT_FILE="$dir/bundle.pem"
export CURL_CA_BUNDLE="$dir/bundle.pem"
export GIT_SSL_CAINFO="$dir/bundle.pem"
export REQUESTS_CA_BUNDLE="$dir/bundle.pem"
export WGETRC="$dir/wgetrc"
"$@"
