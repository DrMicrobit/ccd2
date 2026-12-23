#!/bin/sh
# Build-time installer of the powershell kit, run once as root by its
# Dockerfile: PowerShell 7 (pwsh) and the modules Pester and PSScriptAnalyzer.
#
# Every file is pinned in downloads.conf (name, arch, file, sha256, URL). A file
# is taken from the host's offline cache if the launcher mounted it at
# CACHE_DIR (<cache>/kits/powershell there, filled by prepare-offline on the
# host), else downloaded; either way its
# sha256 is checked. So the kit builds without network where the cache was
# prepared, and like any other kit elsewhere.
set -eu

KIT_DIR=$(cd "$(dirname "$0")" && pwd)
CACHE_DIR=/opt/ccd2/cache/kits/powershell
ARCH=$(dpkg --print-architecture)
WORK=$(mktemp -d)
PWSH_DIR=/opt/microsoft/powershell/7
# The AllUsers module path of pwsh on Linux
MODULES_DIR=/usr/local/share/powershell/Modules

die() {
    echo "powershell kit: $*" >&2
    exit 1
}

# First of the packages $@ that apt knows
pick() {
    for c in "$@"; do
        if apt-cache show "$c" > /dev/null 2>&1; then
            echo "$c"
            return 0
        fi
    done
    die "none of the packages $* found"
}

# What pwsh, unzip and a download need, only what the image lacks: on
# the node:* images that is nothing, so this needs no network there. libc,
# libstdc++, libgcc and zlib are in every Debian image.
install_deps() {
    need=""
    command -v curl > /dev/null || need="$need curl"
    command -v unzip > /dev/null || need="$need unzip"
    [ -f /etc/ssl/certs/ca-certificates.crt ] || need="$need ca-certificates"
    ldconfig -p | grep -q 'libgssapi_krb5\.so\.2' || need="$need libgssapi-krb5-2"
    ldconfig -p | grep -q 'libssl\.so\.3' || need="$need ssl"
    ldconfig -p | grep -q 'libicuuc\.so\.' || need="$need icu"
    [ -n "$need" ] || return 0
    apt-get update
    pkgs=""
    for p in $need; do
        case "$p" in
            ssl) p=$(pick libssl3t64 libssl3) ;;
            # The ICU package name carries its version (libicu72, libicu76, ...)
            icu) p=$(apt-cache pkgnames libicu | grep -E '^libicu[0-9]+$' | sort -V | tail -n 1)
                [ -n "$p" ] || die "no libicu package found" ;;
        esac
        pkgs="$pkgs $p"
    done
    # shellcheck disable=SC2086 # a list of package names
    apt-get install -y --no-install-recommends $pkgs
    apt-get clean
    rm -rf /var/lib/apt/lists/*
}

# The download= entry of name $1 for this architecture: "<file> <sha256> <url>"
entry() {
    sed -n 's/^download=[[:space:]]*//p' "$KIT_DIR/downloads.conf" |
        awk -v n="$1" -v a="$ARCH" '$1 == n && ($2 == a || $2 == "all") { print $3, $4, $5; exit }'
}

# Print the path of the checked file of name $1: from the cache, else downloaded
fetch() {
    e=$(entry "$1")
    [ -n "$e" ] || die "downloads.conf has no download=$1 for $ARCH"
    # shellcheck disable=SC2086 # split into file, sha256, URL
    set -- $e
    file=$1 sha=$2 url=$3
    if [ -f "$CACHE_DIR/$file" ]; then
        path="$CACHE_DIR/$file"
        src="the offline cache"
    else
        path="$WORK/$file"
        src=$url
        curl -fsSL --retry 2 -o "$path" "$url" ||
            die "$file is not in the offline cache and its download failed ($url)." \
                "Run prepare-offline for the profile on the host (docs/windows.md, docs/macos.md), then build again."
    fi
    echo "$sha  $path" | sha256sum -c --quiet - > /dev/null 2>&1 ||
        die "$file from $src does not match its sha256 in downloads.conf"
    echo "powershell kit: $file from $src" >&2
    printf '%s\n' "$path"
}

install_pwsh() {
    mkdir -p "$PWSH_DIR"
    tar -xzf "$1" --no-same-owner -C "$PWSH_DIR"
    chmod 0755 "$PWSH_DIR/pwsh"
    ln -sfn "$PWSH_DIR/pwsh" /usr/local/bin/pwsh
}

# Module $1 from NuGet package $2 (a zip) into $MODULES_DIR/$1
install_module() {
    dir="$MODULES_DIR/$1"
    rm -rf "$dir"
    mkdir -p "$dir"
    unzip -q "$2" -d "$dir"
    # NuGet packaging, not part of the module
    rm -rf "$dir/_rels" "$dir/package" "$dir/[Content_Types].xml" "$dir"/*.nuspec
    chmod -R a+rX "$dir"
}

install_deps
# Assignments, so set -e stops at a failed fetch (an argument would not)
pwsh_tgz=$(fetch pwsh)
pester=$(fetch Pester)
analyzer=$(fetch PSScriptAnalyzer)
install_pwsh "$pwsh_tgz"
install_module Pester "$pester"
install_module PSScriptAnalyzer "$analyzer"
rm -rf "$WORK"

# shellcheck disable=SC2016 # PowerShell code, not shell
pwsh -NoLogo -NoProfile -NonInteractive -Command \
    'Import-Module Pester, PSScriptAnalyzer -ErrorAction Stop; "pwsh {0}, Pester {1}, PSScriptAnalyzer {2}" -f $PSVersionTable.PSVersion, (Get-Module Pester).Version, (Get-Module PSScriptAnalyzer).Version'
# What the check run left in root's home
rm -rf /root/.cache/powershell /root/.local/share/powershell
