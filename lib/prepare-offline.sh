#!/usr/bin/env bash
#
# prepare-offline.sh - Fills ccd's cache on a macOS or Linux host with what
#   containers and image builds need in a company network: the CA certificates
#   of a TLS-inspecting proxy, and what they cannot download themselves
#   (docs/adr/0012, docs/adr/0013). The counterpart of
#   lib/windows/prepare-offline.ps1: same cache layout, same rules for trust.
#   Run it again to update; verified files already there are kept.
#
# Sources bin/ccd for its config, profile and cache functions, and follows its
# conventions (see the notes at its top).
#
# Must run on bash 3.2 (macOS): no namerefs, mapfile, ${x,,}, assoc. arrays;
# empty arrays/"$@" are expanded as ${a[@]+"${a[@]}"} / ${1+"$@"} under set -u.
#
# The file can be sourced (lib/easy-install-common.sh, the tests): main only
# runs when executed.
#

# shellcheck source-path=SCRIPTDIR
# shellcheck source=../bin/ccd
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../bin/ccd"

# Where macOS keeps CA certificates: Apple's, and those an administrator or a
# device management added
MACOS_KEYCHAINS="/System/Library/Keychains/SystemRootCertificates.keychain /Library/Keychains/System.keychain"
# The system CAs of a Linux host, the first that exists (Debian, Fedora, SUSE,
# Alpine). Not readonly: tests point it at fixtures
LINUX_CA_BUNDLES="/etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem /etc/ssl/cert.pem"
# Claude Code's npm packages: @anthropic-ai/claude-code-linux-<x64|arm64>
readonly NPM_REGISTRY=https://registry.npmjs.org
# Claude Code versions to keep in the cache
readonly CLAUDE_KEEP=2
readonly CLAUDE_VERSION_RE='^[0-9]+\.[0-9]+\.[0-9]+$'

prepare_usage() {
    cat <<USAGE
Usage: bash lib/prepare-offline.sh [options]

Fills ccd's cache (--cache, else CCD2_CACHE, else ~/.cache/ccd2) on macOS and
Linux with what containers and image builds need in a company network. Run it
again to update.

  ca/<host>-<n>.crt, ca/extra-ca.pem
      The CA certificates of the TLS chain that --ca-host presents, saved only
      if this computer trusts that chain. The host must be one the proxy
      inspects: any other only adds public CAs. extra-ca.pem holds all ca/*.crt
      (also ones you add); containers and image builds trust them besides the
      system ones.
  claude-code/claude-code-linux-<arch>-<version>.tgz
      The newest Claude Code release, checksum verified; the newest $CLAUDE_KEEP are
      kept. Every container start installs it for all projects, if it is newer.
  kits/<kit>/<file>
      The pinned downloads of the profiles' kits that list them (downloads.conf),
      checksum verified. The kit's build uses them instead of downloading.
  images/*.tar    (only with --save-images)
      The base images of the profiles, for computers that cannot pull them.
It also pulls those base images (podman pull), unless --no-pull.

Downloads go directly first, then through the proxy with the sign-on of this
computer (Kerberos).

Options:
  --profiles "<name> ..."  Profiles to prepare (default: profiles= of
                    site/site.conf, else $DEFAULT_PROFILE)
  --cache <dir>     Root of the caches
  --ca-host <host>  Host to read the CA chain from (default: ca-host= of
                    site/site.conf)
  --proxy <url>     Proxy for the downloads (default: proxy= of site/site.conf)
  --claude-version <X.Y.Z>  This Claude Code instead of the newest
  --arch x64|arm64  Architecture of Claude Code and the kits' files, to prepare for
                    another computer (default: podman's; base images always are)
  --save-images     Also save the base images to images/, for computers of the
                    same architecture
  --import <dir>    Only copy a cache prepared on another computer (also on
                    Windows) into this one, and load its images/*.tar
  --no-ca, --no-claude, --no-kits, --no-pull  Skip that part
  -h, --help        Show this help
USAGE
}

warn() {
    echo "Warning: $1" >&2
    shift
    if [[ $# -gt 0 ]]; then
        printf '  %s\n' "$@" >&2
    fi
}

# Download URL $1 to file $2 ("-" = stdout) within $3 seconds: directly, else
# through the proxy $4 ("" = none) with the sign-on of this computer (Kerberos).
# Only https, also after redirects
download() {
    local url="$1" out="$2" seconds="$3" proxy="$4"
    if curl -fsSL --proto '=https' -m "$seconds" -o "$out" "$url"; then
        return 0
    fi
    [[ -n "$proxy" ]] || return 1
    echo "  not reachable directly, trying the proxy $proxy ..." >&2
    if curl -fsSL --proto '=https' -m "$seconds" -x "$proxy" --proxy-negotiate -U : -o "$out" "$url"; then
        return 0
    fi
    echo "  (If the proxy wants a sign-on, this needs a Kerberos ticket: klist shows them.)" >&2
    return 1
}

# Print the absolute cache root, created if needed: $1 = --cache ("" = not set),
# else CCD2_CACHE, else the default
prepare_cache_dir() {
    local cache="${1:-${CCD2_CACHE:-$(default_cache_root)}}"
    [[ -n "$cache" ]] || die "no cache directory: use --cache <dir> or set CCD2_CACHE"
    mkdir -p "$cache" || die "cannot create cache directory '$cache'"
    abs_dir "$cache" || die "cannot access cache directory '$cache'"
}

# ---------------------------------------------------------------------------
# CA certificates
# ---------------------------------------------------------------------------

# Split the PEM certificates on stdin into the files $1/$2<n>.pem (n = 01, 02,
# ...), without the text around them
split_pem() {
    awk -v base="$1/$2" '
        /-----BEGIN CERTIFICATE-----/ { file = sprintf("%s%02d.pem", base, ++n) }
        file { sub(/\r$/, ""); print > file }
        /-----END CERTIFICATE-----/ { close(file); file = "" }'
}

# Print the subject / issuer of certificate file $1, in a form to compare
cert_name() {
    openssl x509 -noout "-$2" -nameopt RFC2253 -in "$1" 2>/dev/null | sed "s/^$2= *//"
}

# Print the PEM certificates of this computer's trust store
system_cas() {
    local f
    if [[ "$(uname -s)" == Darwin ]]; then
        for f in $MACOS_KEYCHAINS; do
            security find-certificate -a -p "$f" 2>/dev/null || true
        done
        # The user's own keychains
        security find-certificate -a -p 2>/dev/null || true
    else
        for f in $LINUX_CA_BUNDLES; do
            if [[ -f "$f" ]]; then
                cat "$f"
                return 0
            fi
        done
    fi
}

# True (0) if this computer trusts the certificate files $3... (leaf first) for
# the host name $2; prints the reason if not. $1 = a directory for temporary files
is_trusted_chain() {
    local tmp="$1" host="$2" leaf="$3" f args=()
    shift 3
    if [[ "$(uname -s)" == Darwin ]]; then
        args=(-c "$leaf")
        for f in ${1+"$@"}; do
            args+=(-c "$f")
        done
        # -L: only what is here, no download of missing certificates
        security verify-cert "${args[@]}" -p ssl -n "$host" -L 2>&1
    else
        # Only the system's CAs count: SSL_CERT_FILE could name others
        : > "$tmp/untrusted.pem"
        system_cas > "$tmp/system.pem"
        if [[ $# -gt 0 ]]; then
            cat "$@" > "$tmp/untrusted.pem"
            args=(-untrusted "$tmp/untrusted.pem")
        fi
        openssl verify -no-CApath -CAfile "$tmp/system.pem" ${args[@]+"${args[@]}"} \
            -purpose sslserver -verify_hostname "$host" "$leaf" 2>&1
    fi
}

# Add the certificates missing at the end of the chain in $1/chain<n>.pem, up to
# the self-signed root, from this computer's trust store: servers usually leave
# the root out. An issuer is matched by name and by signature.
complete_chain() {
    local tmp="$1" last issuer f n
    system_cas | split_pem "$tmp" sys
    for f in "$tmp"/sys*.pem; do
        [[ -f "$f" ]] || return 0
        printf '%s\t%s\n' "$f" "$(cert_name "$f" subject)"
    done > "$tmp/subjects"
    while :; do
        n="$(find "$tmp" -name 'chain*.pem' | wc -l)"
        last="$tmp/chain$(printf '%02d' $((n)))".pem
        issuer="$(cert_name "$last" issuer)"
        if [[ "$issuer" == "$(cert_name "$last" subject)" ]] || (( n >= 10 )); then
            return 0
        fi
        while IFS=$'\t' read -r f _; do
            if openssl verify -partial_chain -no-CApath -CAfile "$f" "$last" >/dev/null 2>&1 \
                || openssl verify -CAfile "$f" "$last" >/dev/null 2>&1; then
                cp "$f" "$tmp/chain$(printf '%02d' $((n + 1))).pem"
                continue 2
            fi
        done < <(awk -F '\t' -v s="$issuer" '$2 == s' "$tmp/subjects")
        return 0
    done
}

# Save the CA certificates of the TLS chain host $1[:port] presents as
# $2/<host>-<n>.crt, replacing those of an earlier run. Only if this computer
# trusts the chain for that name: containers trust what is saved, so a chain
# from another network (a man-in-the-middle) must not be. Else warns, keeps the
# old files and returns 1. $3 = an empty temporary directory, which the caller
# removes; an error that ends the script removes it here
save_ca_chain() {
    local target="$1" dir="$2" tmp="$3" host port=443 why f n=0 prefix
    host="${target%:*}"
    if [[ "$target" == *:* ]]; then
        port="${target##*:}"
    fi
    if [[ ! "$host" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ || ! "$port" =~ ^[0-9]+$ ]]; then
        rm -rf "$tmp"
        die "ca-host expects <host> or <host>:<port>, got '$target'"
    fi
    echo "CA certificates: reading the TLS chain of $target ..."
    s_client "$host" "$port" 2>/dev/null | split_pem "$tmp" chain
    if [[ ! -f "$tmp/chain01.pem" ]]; then
        warn "CA certificates of $target not saved: no TLS connection to it" \
            "Is this computer on the company network or VPN? The existing files in $dir are kept."
        return 1
    fi
    if ! why="$(is_trusted_chain "$tmp" "$host" "$tmp"/chain*.pem)"; then
        warn "CA certificates of $target not saved: this computer does not trust its TLS chain" \
            "$why" \
            "Presented by: $(cert_name "$tmp/chain01.pem" issuer)" \
            "Run this on the network of the TLS-inspecting proxy, with the proxy's CA in the trust store of" \
            "this computer. The existing files in $dir are kept."
        return 1
    fi
    complete_chain "$tmp"
    prefix="$(printf '%s' "$host" | tr -c 'A-Za-z0-9.-' '_')"
    rm -f "$dir/$prefix"-[0-9]*.crt
    for f in "$tmp"/chain*.pem; do
        # Not the server's own certificate
        [[ "$f" != "$tmp/chain01.pem" ]] || continue
        n=$((n + 1))
        if ! cp "$f" "$dir/$prefix-$n.crt"; then
            rm -rf "$tmp"
            die "cannot write '$dir/$prefix-$n.crt'"
        fi
        echo "  $prefix-$n.crt: $(cert_name "$f" subject)"
    done
    if [[ $n -eq 0 ]]; then
        warn "$target presents no CA certificate, and its issuer is not in the trust store"
        return 1
    fi
    echo "  trusted by this computer; last one: $(openssl x509 -noout -fingerprint -sha256 -in "$f")"
}

# The output of openssl s_client for host $1, port $2. Gives up after 20 s: macOS
# has no timeout command
s_client() {
    local pid watch rc=0
    openssl s_client -connect "$1:$2" -servername "$1" -showcerts < /dev/null &
    pid=$!
    # Not holding the pipe of the caller open
    (sleep 20; kill "$pid") > /dev/null 2>&1 &
    watch=$!
    wait "$pid" || rc=$?
    kill "$watch" 2>/dev/null || true
    return "$rc"
}

# Rebuild ca/extra-ca.pem in $1 from all *.crt there. One made by hand (there
# are no *.crt) is left alone.
update_ca_bundle() {
    local dir="$1" pem f n=0
    pem="$dir/$(basename "$EXTRA_CA_FILE")"
    for f in "$dir"/*.crt; do
        [[ -f "$f" ]] || continue
        if ! grep -q -e '-----BEGIN CERTIFICATE-----' "$f"; then
            warn "$f is no PEM certificate, left out"
            continue
        fi
        n=$((n + 1))
        tr -d '\r' < "$f"
        # A file without a newline at its end
        echo
    done > "$pem.new" || die "cannot write '$pem.new'"
    if [[ $n -eq 0 ]]; then
        rm -f "$pem.new"
        return 0
    fi
    mv -f "$pem.new" "$pem" || die "cannot write '$pem'"
    echo "  $EXTRA_CA_FILE: $n certificate file(s)"
}

# The CA step: certificates of host $2 ("" = only rebuild the bundle) into
# ca/ of cache root $1. Returns 1 after a warning
prepare_ca() {
    local dir tmp rc=0
    dir="$1/$(dirname "$EXTRA_CA_FILE")"
    if [[ -z "$2" ]]; then
        echo "CA certificates: no --ca-host (or ca-host= in site/site.conf)"
        if [[ -d "$dir" ]]; then
            update_ca_bundle "$dir"
        fi
        return 0
    fi
    mkdir -p "$dir" || die "cannot create '$dir'"
    if [[ -f "$1/$EXTRA_CA_FILE" && -z "$(find "$dir" -name '*.crt')" ]]; then
        warn "$1/$EXTRA_CA_FILE was not made by this script (no .crt files beside it): kept as it is" \
            "To replace it by the certificates of $2, remove it and run this again."
        return 0
    fi
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/ccd2-ca.XXXXXX")" || die "cannot create a temporary directory"
    save_ca_chain "$2" "$dir" "$tmp" || rc=1
    rm -rf "$tmp"
    update_ca_bundle "$dir"
    return "$rc"
}

# ---------------------------------------------------------------------------
# Downloads
# ---------------------------------------------------------------------------

file_sha256() {
    openssl dgst -sha256 -r "$1" | cut -d' ' -f1
}

# In the form of npm's integrity
file_sha512() {
    printf 'sha512-%s\n' "$(openssl dgst -sha512 -binary "$1" | openssl base64 -A)"
}

# Print the architecture of the containers, x64 or arm64: podman's (on a Mac its
# machine's), else this computer's
container_arch() {
    local arch
    arch="$(podman info --format '{{.Host.Arch}}' 2>/dev/null)" || arch=""
    if [[ -z "$arch" ]]; then
        arch="$(uname -m)"
        # uname says x86_64 in a terminal that runs under Rosetta
        if [[ "$(uname -s)" == Darwin && "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]]; then
            arch=arm64
        fi
    fi
    case "$arch" in
        amd64 | x86_64) echo x64 ;;
        arm64 | aarch64) echo arm64 ;;
        *) die "Claude Code is not available for the architecture '$arch'" ;;
    esac
}

# Download Claude Code $2 (a version, or latest) for architecture $3 into
# claude-code/ of cache root $1, through proxy $4 if needed. Returns 1 after a
# warning.
prepare_claude() {
    local dir="$1/$CLAUDE_CACHE" want="$2" arch="$3" proxy="$4" pkg meta version tarball integrity tgz old
    pkg="claude-code-linux-$arch"
    mkdir -p "$dir" || die "cannot create '$dir'"
    echo "Claude Code: looking up $want for $arch ..."
    if ! meta="$(download "$NPM_REGISTRY/@anthropic-ai/$pkg/$want" - 60 "$proxy")"; then
        warn "cannot reach the npm registry ($NPM_REGISTRY); Claude Code not updated"
        return 1
    fi
    # No JSON parser on every Mac: the first of each key, which are of dist
    tarball="$(printf '%s\n' "$meta" | grep -oE '"tarball": *"https://[^"]+"' | head -n 1 | cut -d'"' -f4)" || true
    integrity="$(printf '%s\n' "$meta" | grep -oE '"integrity": *"sha512-[A-Za-z0-9+/=]+"' | head -n 1 | cut -d'"' -f4)" || true
    version="${tarball##*/"$pkg"-}"
    version="${version%.tgz}"
    if [[ -z "$integrity" || ! "$version" =~ $CLAUDE_VERSION_RE ]]; then
        warn "cannot read the answer of the npm registry; Claude Code not updated"
        return 1
    fi
    tgz="$dir/$pkg-$version.tgz"
    if [[ -f "$tgz" && "$(file_sha512 "$tgz")" == "$integrity" ]]; then
        echo "  already there and verified: ${tgz##*/}"
    else
        echo "  downloading $version ..."
        # Renamed when complete: the start hook only sees whole files
        if ! download "$tarball" "$tgz.part" 1800 "$proxy"; then
            rm -f "${tgz:?}.part"
            warn "the download of Claude Code $version failed"
            return 1
        fi
        if [[ "$(file_sha512 "$tgz.part")" != "$integrity" ]]; then
            rm -f "${tgz:?}.part"
            warn "the checksum of the downloaded Claude Code $version is wrong, file removed; try again"
            return 1
        fi
        mv -f "$tgz.part" "$tgz" || die "cannot write '$tgz'"
        echo "  downloaded and verified: ${tgz##*/}"
    fi
    # Old versions of this architecture
    for old in "$dir/$pkg"-*.tgz; do
        old="${old##*/"$pkg"-}"
        printf '%s\n' "${old%.tgz}"
    done | grep -E "$CLAUDE_VERSION_RE" | sort -t. -k1,1nr -k2,2nr -k3,3nr | tail -n "+$((CLAUDE_KEEP + 1))" \
        | while IFS= read -r old; do
            rm -f "${dir:?}/${pkg:?}-${old:?}.tgz"
            echo "  removed old $pkg-$old.tgz"
        done
}

# Print the kits of profiles $1 that list downloads (downloads.conf), each once
kits_with_downloads() {
    local p chain i kits=" "
    for p in $1; do
        chain="$(profile_chain "$p")" || exit 1
        expand_steps "$chain"
        for ((i = 0; i < ${#step_kinds[@]}; i++)); do
            if [[ "${step_kinds[$i]}" == kit && "$kits" != *" ${step_names[$i]} "* \
                && -f "$KITS_DIR/${step_names[$i]}/downloads.conf" ]]; then
                kits="$kits${step_names[$i]} "
            fi
        done
    done
    trim "$kits"
}

# Download the pinned files of the kits of profiles $2 for architecture $3 (x64,
# arm64) into kits/<kit>/ of cache root $1, through proxy $4 if needed. Returns 1
# after a warning
prepare_kits() {
    local cache="$1" arch="$3" proxy="$4" kits kit conf lines line name farch file sha url extra dir listed f rc=0
    if [[ "$arch" == x64 ]]; then
        arch=amd64   # dpkg's name
    fi
    kits="$(kits_with_downloads "$2")" || exit 1
    if [[ -z "$kits" ]]; then
        echo "Kits: none of the profiles ($2) has files to download in advance."
        return 0
    fi
    for kit in $kits; do
        conf="$KITS_DIR/$kit/downloads.conf"
        dir="$cache/$KIT_CACHE/$kit"
        mkdir -p "$dir" || die "cannot create '$dir'"
        echo "Kit $kit:"
        lines="$(conf_read "$conf" download)" || exit 1
        listed="/"
        while IFS= read -r line; do
            read -r name farch file sha url extra <<< "${line#download=}"
            if [[ -z "$url" || -n "$extra" || "$file" == */* || ! "$sha" =~ ^[0-9a-f]{64}$ ]]; then
                die "$conf: expected download=<name> <arch> <file> <sha256> <url>, got '$line'"
            fi
            listed="$listed$file/"
            if [[ "$farch" != all && "$farch" != "$arch" ]]; then
                continue
            fi
            if [[ -f "$dir/$file" && "$(file_sha256 "$dir/$file")" == "$sha" ]]; then
                echo "  already there and verified: $file"
            elif ! download "$url" "$dir/$file.part" 1800 "$proxy"; then
                rm -f "${dir:?}/${file:?}.part"
                warn "the download of $name failed ($url)"
                rc=1
            elif [[ "$(file_sha256 "$dir/$file.part")" != "$sha" ]]; then
                rm -f "${dir:?}/${file:?}.part"
                warn "$file: the checksum is not that of $conf, file removed"
                rc=1
            else
                mv -f "$dir/$file.part" "$dir/$file" || die "cannot write '$dir/$file'"
                echo "  downloaded and verified: $file"
            fi
        done <<< "$lines"
        # Files the kit no longer lists (older versions)
        for f in "$dir"/*; do
            if [[ -f "$f" && "$listed" != *"/${f##*/}/"* ]]; then
                rm -f "${f:?}"
                echo "  removed old ${f##*/}"
            fi
        done
    done
    return "$rc"
}

# Pull the base images of profiles $2 ($3 = true) and save them to images/ of
# cache root $1 ($4 = true). Returns 1 after a warning
prepare_images() {
    local dir="$1/images" pull="$3" save="$4" p chain root lines image images=" " tar rc=0
    for p in $2; do
        chain="$(profile_chain "$p")" || exit 1
        # The first of the chain has the core
        read -r root _ <<< "$chain"
        lines="$(conf_of profile "$root")" || exit 1
        lines="$(conf_of core "$(conf_value "$lines" core)")" || exit 1
        image="$(conf_value "$lines" from)"
        if [[ "$images" != *" $image "* ]]; then
            images="$images$image "
        fi
    done
    require_podman true
    for image in $images; do
        if [[ "$pull" == true ]]; then
            echo "Base image: podman pull $image"
            if ! podman pull "$image"; then
                warn "podman pull $image failed"
                rc=1
                continue
            fi
        fi
        if [[ "$save" == true ]]; then
            mkdir -p "$dir" || die "cannot create '$dir'"
            tar="$(printf '%s' "$image" | tr -c 'A-Za-z0-9._-' '_').tar"
            echo "  podman save -> images/$tar"
            # podman does not overwrite an archive
            rm -f "${dir:?}/${tar:?}"
            if ! podman save -o "$dir/$tar" "$image"; then
                rm -f "${dir:?}/${tar:?}"
                warn "podman save $image failed"
                rc=1
            fi
        fi
    done
    return "$rc"
}

# Copy the prepared cache $2 of another computer into cache root $1 and load its
# images. Returns 1 after a warning
prepare_import() {
    local cache="$1" src sub f ca_dir out image arch want rc=0
    src="$(abs_dir "$2")" || die "'$2' is not a directory"
    [[ "$src" != "$cache" ]] || die "'$2' is this computer's cache itself"
    echo "Importing from $src ..."
    ca_dir="$(dirname "$EXTRA_CA_FILE")"
    for f in "$src/$CLAUDE_CACHE"/*.tgz "$src/$KIT_CACHE"/*/* "$src/$ca_dir"/*.crt; do
        [[ -f "$f" ]] || continue
        sub="${f#"$src"/}"
        mkdir -p "$cache/$(dirname "$sub")" || die "cannot create '$cache/$(dirname "$sub")'"
        # Renamed when complete, as a download
        if ! cp "$f" "$cache/$sub.part" || ! mv -f "$cache/$sub.part" "$cache/$sub"; then
            die "cannot write '$cache/$sub'"
        fi
        echo "  $sub"
    done
    if [[ -f "$src/$EXTRA_CA_FILE" && -z "$(find "$src/$ca_dir" -name '*.crt')" ]]; then
        # Made by hand there: only if there are no certificates here
        if [[ -e "$cache/$EXTRA_CA_FILE" ]]; then
            warn "$cache/$EXTRA_CA_FILE exists, the one of $src was not copied"
            rc=1
        else
            mkdir -p "$cache/$ca_dir" || die "cannot create '$cache/$ca_dir'"
            cp "$src/$EXTRA_CA_FILE" "$cache/$EXTRA_CA_FILE" || die "cannot write '$cache/$EXTRA_CA_FILE'"
            echo "  $EXTRA_CA_FILE"
        fi
    elif [[ -d "$cache/$ca_dir" ]]; then
        update_ca_bundle "$cache/$ca_dir"
    fi
    for f in "$src"/images/*.tar; do
        [[ -f "$f" ]] || continue
        require_podman true
        echo "  podman load ${f##*/}"
        if ! out="$(podman load -i "$f")"; then
            warn "podman load of ${f##*/} failed"
            rc=1
            continue
        fi
        # "Loaded image: <name>". One of another architecture takes the place of
        # the right one, and every build on top of it fails or is emulated
        image="${out##*: }"
        arch="$(podman image inspect --format '{{.Architecture}}' "$image" 2>/dev/null)" || arch=""
        want="$(podman info --format '{{.Host.Arch}}' 2>/dev/null)" || want=""
        if [[ -n "$arch" && -n "$want" && "$arch" != "$want" ]]; then
            warn "$image is for $arch, but podman runs on $want; get the right one:" \
                "podman rmi $image && podman pull $image"
            rc=1
        fi
    done
    return "$rc"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

parse_prepare_args() {
    prep_cache=""
    prep_ca_host=""
    prep_profiles=""
    prep_proxy=""
    prep_claude_version=latest
    prep_arch=""
    prep_import=""
    prep_ca=true
    prep_claude=true
    prep_kits=true
    prep_pull=true
    prep_save=false
    prep_help=false
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --cache)
                require_arg "--cache" "$#"
                prep_cache="$2"
                shift
                ;;
            --ca-host)
                require_arg "--ca-host" "$#" "a host name"
                prep_ca_host="$2"
                shift
                ;;
            --profiles)
                require_arg "--profiles" "$#" "profile names"
                prep_profiles="$2"
                shift
                ;;
            --proxy)
                require_arg "--proxy" "$#" "a URL"
                prep_proxy="$2"
                shift
                ;;
            --claude-version)
                if [[ ! "${2:-}" =~ $CLAUDE_VERSION_RE ]]; then
                    die "--claude-version expects X.Y.Z, got '${2:-}'"
                fi
                prep_claude_version="$2"
                shift
                ;;
            --arch)
                if [[ "${2:-}" != x64 && "${2:-}" != arm64 ]]; then
                    die "--arch expects x64 or arm64, got '${2:-}'"
                fi
                prep_arch="$2"
                shift
                ;;
            --import)
                require_arg "--import" "$#"
                prep_import="$2"
                shift
                ;;
            --save-images) prep_save=true ;;
            --no-ca) prep_ca=false ;;
            --no-claude) prep_claude=false ;;
            --no-kits) prep_kits=false ;;
            --no-pull) prep_pull=false ;;
            -h | --help) prep_help=true ;;
            *) die "unknown option '$1'" "See: bash lib/prepare-offline.sh --help" ;;
        esac
        shift
    done
}

prepare_main() {
    local site_lines cache profiles proxy p rc=0
    parse_prepare_args ${1+"$@"}
    if [[ "$prep_help" == true ]]; then
        prepare_usage
        return 0
    fi
    check_platform
    command -v openssl >/dev/null 2>&1 || die "openssl not found (needed for certificates and checksums)"
    site_lines="$(read_site)"
    proxy="${prep_proxy:-$(conf_value "$site_lines" proxy)}"
    profiles="${prep_profiles:-$(conf_list "$site_lines" profiles)}"
    profiles="${profiles:-$DEFAULT_PROFILE}"
    for p in $profiles; do
        require_profile "$p"
    done
    cache="$(prepare_cache_dir "$prep_cache")"
    echo "Cache: $cache"
    if [[ -n "$prep_import" ]]; then
        prepare_import "$cache" "$prep_import" || rc=1
    else
        if [[ "$prep_ca" == true ]]; then
            prepare_ca "$cache" "${prep_ca_host:-$(conf_value "$site_lines" ca-host)}" || rc=1
        fi
        if [[ -z "$prep_arch" && "$prep_claude$prep_kits" != falsefalse ]]; then
            prep_arch="$(container_arch)"
        fi
        if [[ "$prep_claude" == true ]]; then
            prepare_claude "$cache" "$prep_claude_version" "$prep_arch" "$proxy" || rc=1
        fi
        if [[ "$prep_kits" == true ]]; then
            prepare_kits "$cache" "$profiles" "$prep_arch" "$proxy" || rc=1
        fi
        if [[ "$prep_pull$prep_save" != falsefalse ]]; then
            prepare_images "$cache" "$profiles" "$prep_pull" "$prep_save" || rc=1
        fi
    fi
    if [[ $rc -ne 0 ]]; then
        echo "Done, with warnings (see above)."
    else
        echo "Done."
    fi
    return "$rc"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    prepare_main ${1+"$@"}
    exit
fi
