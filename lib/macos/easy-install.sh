#!/usr/bin/env bash
#
# easy-install.sh - Brings ccd2 to a runnable state on a Mac from a site package:
#   site settings, PATH, Claude Code's status line, podman and its machine,
#   images (docs/macos.md, docs/adr/0016). For a site in a company network also
#   the CA certificates of its proxy, Claude Code and files of the kits for use
#   without network. The macOS counterpart of
#   lib/windows/easy-install.ps1: same site packages, same rules for site/.
#   Every step skips what is done, so it can be run again at any time, e.g.
#   after a failed step or with a newer ccd2.
#
# Holds what is about macOS; the steps and all else are in
# lib/easy-install-common.sh, which also says what must be defined here.
#
# Must run on bash 3.2 (macOS): no namerefs, mapfile, ${x,,}, assoc. arrays;
# empty arrays/"$@" are expanded as ${a[@]+"${a[@]}"} / ${1+"$@"} under set -u.
#
# The file can be sourced: main only runs when executed.
#

# shellcheck source-path=SCRIPTDIR source-path=SCRIPTDIR/..
# shellcheck source=../easy-install-common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../easy-install-common.sh"

# For easy-install-common.sh
# shellcheck disable=SC2034
{
    readonly EASY_SCRIPT=lib/macos/easy-install.sh
    readonly EASY_DOC=docs/macos.md
    readonly EASY_COMPUTER="this Mac"
    # Never change these two: they find the block of an earlier run
    readonly PATH_BEGIN='# >>> ccd2 PATH (lib/macos/easy-install.sh) >>>'
    readonly PATH_END='# <<< ccd2 PATH <<<'
}

readonly PODMAN_REPO=podman-container-tools/podman
readonly PODMAN_PKG=podman-installer-macos-arm64.pkg
# Where the .pkg puts podman (on PATH through /etc/paths.d in new terminals only)
readonly PODMAN_PKG_BIN=/opt/podman/bin
# Memory of a new podman machine in MiB, unless a profile's memory= asks for more
readonly MACHINE_MEMORY_MIB=4096

# The block this script maintains in the shell's startup file

# Options of this script
easy_keep_in_backup=false
easy_podman_version=""

platform_usage() {
    cat <<USAGE
Usage: bash lib/macos/easy-install.sh [<site package>] [options]

Sets up ccd2 on a Mac with Apple silicon: site settings, PATH, podman and its
machine, images. Finished steps are skipped: run it again at any time.

<site package>            <NAME>/ next to lib/, or an example of site.examples/
                          (default: home)

Options:
  --force                 Replace a different site/ (its contents are deleted)
  --no-build              Do not build the images (the first ccd start does)
  --keep-in-backup        Do not exclude the new podman machine and the caches
                          from Time Machine
  --podman-version X.Y.Z  Install this podman instead of the newest (only if
                          podman is not installed yet)
  -h, --help              Show this help

See docs/macos.md.
USAGE
}

platform_option() {
    case "$1" in
        --keep-in-backup)
            easy_keep_in_backup=true
            easy_shift=1
            ;;
        --podman-version)
            if [[ ! "${2:-}" =~ ^v?([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
                die "--podman-version expects X.Y.Z, got '${2:-}'"
            fi
            easy_podman_version="${BASH_REMATCH[1]}"
            easy_shift=2
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Host
# ---------------------------------------------------------------------------

# Dies unless this is a Mac with Apple silicon and a normal user, and ccd2 is in
# a directory podman can read
platform_check_host() {
    local dir="$INSTALLED_DIR" home
    if [[ "$(uname -s)" != Darwin ]]; then
        die "easy-install.sh is for macOS" "Linux: see docs/linux.md; Windows: see docs/windows.md."
    fi
    # Not uname -m: it says x86_64 in a terminal that runs under Rosetta
    if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" != 1 ]]; then
        die "this Mac has an Intel processor" \
            "podman 6 and the easy install support Apple silicon only."
    fi
    if [[ "$(id -u)" == 0 ]]; then
        die "do not run this as root (sudo)" \
            "The podman machine belongs to the user who creates it. The script asks for your" \
            "password itself if podman must be installed."
    fi
    case "$dir/" in
        /tmp/* | /private/tmp/* | /var/folders/* | /private/var/folders/*)
            die "ccd2 is in a temporary folder ($dir)" "Move it to a folder of its own, e.g. ~/tools/ccd2." ;;
    esac
    home="$(abs_dir "$HOME")" || die "cannot access your home directory '$HOME'"
    case "$dir/" in
        "$home/Library/Mobile Documents/"* | "$home/Library/CloudStorage/"*)
            die "ccd2 is in a cloud folder ($dir)" \
                "podman cannot read files that are only in the cloud. Move it, e.g. to ~/tools/ccd2." ;;
        "$home/Desktop/"* | "$home/Documents/"*)
            warn "ccd2 is in $dir" \
                "iCloud may sync this folder and keep files only in the cloud, where podman cannot" \
                "read them. A folder like ~/tools/ccd2 is safer." ;;
        "$home/"*) ;;
        *)
            die "ccd2 is not below your home directory ($dir)" \
                "The podman machine sees only some folders of the Mac. Move it, e.g. to ~/tools/ccd2." ;;
    esac
}

# Nothing: a Mac has what the steps need, and podman comes later
platform_packages() {
    :
}

# Removes the mark of downloaded files, which makes macOS block scripts
platform_prepare_files() {
    xattr -dr com.apple.quarantine "$INSTALLED_DIR" 2>/dev/null || true
}

platform_sha256() {
    shasum -a 256 ${1+"$@"}
}

# Print the startup file of the user's login shell, nothing for an unknown shell
platform_startup_file() {
    local f
    case "$(basename "${SHELL:-/bin/zsh}")" in
        zsh) printf '%s\n' "${ZDOTDIR:-$HOME}/.zshrc" ;;
        bash)
            # bash reads only the first of these: never create one that hides another
            for f in .bash_profile .bash_login .profile; do
                if [[ -f "$HOME/$f" ]]; then
                    printf '%s\n' "$HOME/$f"
                    return
                fi
            done
            printf '%s\n' "$HOME/.bash_profile"
            ;;
    esac
}

# ---------------------------------------------------------------------------
# podman
# ---------------------------------------------------------------------------

platform_proxy_note() {
    printf '%s\n' \
        "podman passes them into its machine. A proxy that wants a sign-on then refuses every" \
        "download there (407): if the test of podman fails, remove them."
}

# True (0) if podman can import the Mac's CA certificates into its machine (6.0
# or newer)
can_import_ca() {
    [[ "$(podman machine init --help 2>/dev/null || true)" == *--import-native-ca* ]]
}

# Print the highest podman version whose release has the .pkg for Apple silicon.
# Not GitHub's "latest" or the first in the list: older series still get
# releases. Pre-releases (v6.2.0-rc1) do not match.
newest_podman() {
    local json versions
    json="$(download "https://api.github.com/repos/$PODMAN_REPO/releases?per_page=100" - 60 "$site_proxy")" \
        || return 1
    versions="$(printf '%s\n' "$json" \
        | grep -oE "/releases/download/v[0-9]+\.[0-9]+\.[0-9]+/$PODMAN_PKG\"" \
        | sed -E 's|^/releases/download/v([0-9.]+)/.*$|\1|' \
        | sort -t. -k1,1n -k2,2n -k3,3n)" || return 1
    printf '%s\n' "$versions" | tail -n 1
}

# Downloads, checks and installs the podman .pkg of version $1 ("" = newest)
install_podman() {
    local version="$1" tmp url want got sig manual
    manual="Install $PODMAN_PKG yourself from https://github.com/$PODMAN_REPO/releases, then start the easy install again."
    if [[ -z "$version" ]]; then
        version="$(newest_podman)" || version=""
        [[ -n "$version" ]] || die "cannot find out the newest podman version (GitHub)" "$manual"
    fi
    url="https://github.com/$PODMAN_REPO/releases/download/v$version"
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/ccd2-podman.XXXXXX")" || die "cannot create a temporary directory"
    # shellcheck disable=SC2064  # expand tmp now
    trap "rm -rf $(printf '%q' "$tmp")" EXIT
    echo "Downloading podman $version ..."
    if ! download "$url/$PODMAN_PKG" "$tmp/$PODMAN_PKG" 1800 "$site_proxy" \
        || ! download "$url/shasums" "$tmp/shasums" 60 "$site_proxy"; then
        die "cannot download podman $version from $url" "$manual"
    fi
    want="$(awk -v f="$PODMAN_PKG" '$2 == f || $2 == "*" f {print $1}' "$tmp/shasums")"
    got="$(shasum -a 256 "$tmp/$PODMAN_PKG" | cut -d' ' -f1)"
    if [[ -z "$want" || "$got" != "$want" ]]; then
        die "the checksum of the downloaded podman $version is wrong; it was not installed" \
            "expected: ${want:-none in shasums}" "actual:   $got"
    fi
    if ! sig="$(pkgutil --check-signature "$tmp/$PODMAN_PKG" 2>&1)" || [[ "$sig" != *"Developer ID Installer:"* ]]; then
        die "the podman $version package has no valid signature; it was not installed" "$sig"
    fi
    echo "Checksum and signature are ok:$(printf '%s\n' "$sig" | sed -n 's/^.*\(Developer ID Installer:.*\)$/ \1/p' | head -n 1)"
    echo "Installing podman for all users of this Mac: macOS asks for your password (administrator)."
    if ! sudo installer -pkg "$tmp/$PODMAN_PKG" -target /; then
        die "podman $version was not installed" \
            "Without administrator rights, ask whoever manages this Mac. If podman $version needs a" \
            "newer macOS, choose an older one with --podman-version X.Y.Z." "$manual"
    fi
    rm -rf "$tmp"
    trap - EXIT
}

# Makes sure podman >= 4.3 is there; an installed one is kept
ensure_podman() {
    if ! command -v podman >/dev/null 2>&1 && [[ -x "$PODMAN_PKG_BIN/podman" ]]; then
        PATH="$PODMAN_PKG_BIN:$PATH"
    fi
    if command -v podman >/dev/null 2>&1; then
        if [[ -n "$1" ]]; then
            echo "podman is installed: --podman-version is not used."
        fi
    else
        install_podman "$1"
        if [[ -x "$PODMAN_PKG_BIN/podman" ]]; then
            PATH="$PODMAN_PKG_BIN:$PATH"
        fi
        hash -r
        command -v podman >/dev/null 2>&1 \
            || die "podman was installed but is not on PATH" "Open a new terminal and start the easy install again."
    fi
    check_podman_version
}

# Print where podman keeps its machines: VM disks (with all images, containers
# and volumes in them) and the machine images it downloaded
machine_data_dir() {
    printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/containers/podman/machine"
}

# Print the directories to leave out of backups: the machines, and ccd's default
# cache unless CCD2_CACHE puts it elsewhere
backup_dirs() {
    machine_data_dir
    if [[ -z "${CCD2_CACHE:-}" ]]; then
        default_cache_root
    fi
}

# True (0) if Time Machine leaves out directory $1
is_excluded() {
    [[ "$(tmutil isexcluded "$1" 2>/dev/null || true)" == *"[Excluded]"* ]]
}

# Excludes backup_dirs from Time Machine; a failure only warns
exclude_from_backup() {
    local dir
    while IFS= read -r dir; do
        if ! mkdir -p "$dir"; then
            warn "cannot create $dir"
        elif is_excluded "$dir"; then
            echo "Not in Time Machine backups already: $dir"
        elif tmutil addexclusion "$dir"; then
            echo "Excluded from Time Machine backups: $dir"
        else
            warn "cannot exclude $dir from Time Machine; try it yourself:" "tmutil addexclusion $(printf '%q' "$dir")"
        fi
    done < <(backup_dirs)
}

# For a machine the easy install did not create: only say how
suggest_exclusion() {
    local dir missing=()
    while IFS= read -r dir; do
        if [[ -d "$dir" ]] && ! is_excluded "$dir"; then
            missing+=("$dir")
        fi
    done < <(backup_dirs)
    if [[ ${#missing[@]} -eq 0 ]]; then
        return
    fi
    echo "Time Machine backs up these directories, which can be many GB. To leave them out:"
    for dir in "${missing[@]}"; do
        echo "  tmutil addexclusion $(printf '%q' "$dir")"
    done
    echo "The podman volumes (/persistent, shell history) are then not backed up either."
}

# Creates the podman machine if there is none ($1 = profiles, $2 = true keeps it
# in backups), and starts it. An existing one is never changed.
ensure_machine() {
    local profiles="$1" keep="$2" machines p chain memory="$MACHINE_MEMORY_MIB" rootless import=()
    machines="$(podman machine list -q)" || die "cannot list the podman machines (podman machine list)"
    if [[ -n "$machines" ]] || podman info >/dev/null 2>&1; then
        echo "There is a podman machine already; its settings are kept."
        if [[ "$keep" == false ]]; then
            suggest_exclusion
        fi
        if [[ "$site_company" == true ]] && can_import_ca; then
            echo "If it cannot download images because of the company's TLS inspection, let it import this"
            echo "Mac's CA certificates (this stops all running containers):"
            echo "  podman machine stop; podman machine set --import-native-ca; podman machine start"
        fi
    else
        for p in $profiles; do
            chain="$(profile_chain "$p")"
            reset_conf
            load_profile_chain "$chain"
            if (( ${cfg_memory_mib:-0} > memory )); then
                memory="$cfg_memory_mib"
            fi
        done
        # Before the disk exists, so that no backup catches it
        if [[ "$keep" == false ]]; then
            exclude_from_backup
        fi
        # The machine downloads the images: behind TLS inspection it must trust
        # what this Mac trusts
        if [[ "$site_company" == true ]]; then
            if can_import_ca; then
                import=(--import-native-ca)
            else
                warn "this podman cannot import the Mac's CA certificates into its machine (6.0 or newer can)" \
                    "Behind a TLS-inspecting proxy the machine may fail to download images."
            fi
        fi
        echo "Creating the podman machine with $(format_gib "$memory") of memory (downloads its image once) ..."
        podman machine init --memory "$memory" ${import[@]+"${import[@]}"} || die "podman machine init failed" \
            "Fix the cause shown above, then start the easy install again."
    fi
    require_podman true
    rootless="$(podman info --format '{{.Host.Security.Rootless}}')" || rootless=""
    if [[ "$rootless" == false ]]; then
        die "the podman machine is rootful, ccd needs a rootless one" \
            "Switch it (this stops all running containers):" \
            "  podman machine stop && podman machine set --rootful=false && podman machine start"
    fi
    for p in $profiles; do
        chain="$(profile_chain "$p")"
        reset_conf
        load_profile_chain "$chain"
        check_memory "$p"
    done
}

platform_test_hints() {
    if [[ "$site_company" == true ]]; then
        echo "Certificate errors: the machine must trust the company's proxy, see \"Company Networks\" in docs/macos.md."
        if [[ -n "$(proxy_variables)" ]]; then
            echo "Error 407: remove the proxy variables ($(proxy_variables | sed 's/ $//')), then restart the machine."
        fi
    fi
    echo "Is this Mac online? After the VPN was switched or the Mac slept, restart the machine"
    echo "(this stops all running containers): podman machine stop && podman machine start"
}

platform_podman() {
    step "podman"
    ensure_podman "$easy_podman_version"

    step "podman machine"
    ensure_machine "$site_profiles" "$easy_keep_in_backup"
    test_podman
}

# Nothing: podman's machine image is the same on every Mac
platform_after_build() {
    :
}

# ---------------------------------------------------------------------------
# Claude Code's status line
# ---------------------------------------------------------------------------

# JavaScript for osascript: prints the settings file (its argument) with the
# statusLine entry added, or "present" if it has one. Fails if the file is not a
# JSON object. It reads the file itself: settings can hold tokens, which must
# not show up as an argument in the process list.
# shellcheck disable=SC2016  # $ is JavaScript's bridge to macOS
readonly STATUSLINE_JS='
function run(argv) {
    const text = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null);
    const settings = JSON.parse(ObjC.unwrap(text));
    if (settings === null || typeof settings !== "object" || Array.isArray(settings)) {
        throw new Error("not a JSON object");
    }
    if ("statusLine" in settings) {
        return "present";
    }
    settings.statusLine = { type: "command", command: argv[1] };
    return JSON.stringify(settings, null, 2);
}'

platform_add_statusline() {
    osascript -l JavaScript -e "$STATUSLINE_JS" "$1" "$2"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

platform_summary() {
    if is_excluded "$(machine_data_dir)"; then
        echo "Backups: the podman machine is excluded from Time Machine, so /persistent and the shell"
        echo "history are not backed up. Your projects and ~/.claude are. See docs/macos.md."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    easy_main ${1+"$@"}
    exit
fi
