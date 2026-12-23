#!/usr/bin/env bash
#
# easy-install.sh - Brings ccd2 to a runnable state on a Linux computer from a
#   site package: podman and the tools it needs, site settings, PATH, Claude
#   Code's status line, images (docs/linux.md, docs/adr/0017). For a site in a
#   company network also the CA certificates of its proxy, Claude Code and files
#   of the kits for use without network.
#   Every step skips what is done, so it can be run again at any time, e.g.
#   after a failed step or with a newer ccd2.
#
# Asks what the computer can do, never which distribution it is: any podman >=
# 4.3 will do, and where apt offers one, a missing podman is installed.
#
# Holds what is about Linux; the steps and all else are in
# lib/easy-install-common.sh, which also says what must be defined here.
#
# Follows the conventions of ccd (see the notes at its top), bash 3.2 included.
#
# The file can be sourced: main only runs when executed.
#

# shellcheck source-path=SCRIPTDIR source-path=SCRIPTDIR/..
# shellcheck source=../easy-install-common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../easy-install-common.sh"

# For easy-install-common.sh
# shellcheck disable=SC2034
{
    readonly EASY_SCRIPT=lib/linux/easy-install.sh
    readonly EASY_DOC=docs/linux.md
    readonly EASY_COMPUTER="this computer"
    # Never change these two: they find the block of an earlier run
    readonly PATH_BEGIN='# >>> ccd2 PATH (lib/linux/easy-install.sh) >>>'
    readonly PATH_END='# <<< ccd2 PATH <<<'
}

# Where the system keeps its settings. Not readonly: tests point them at fixtures
ETC_DIR=/etc
SYSCTL_DIR=/proc/sys
# How many subordinate IDs a user needs, and the first one to give out, as
# useradd does it
readonly SUBID_COUNT=65536
readonly SUBID_MIN=100000
# nftables features init-firewall.sh (firewall kit) uses
readonly NFT_TEST_RULES='table inet ccd2_test {
    set s4 { type ipv4_addr; flags interval; auto-merge; elements = { 192.0.2.0/24 } }
    set s6 { type ipv6_addr; flags interval; auto-merge; elements = { 2001:db8::/32 } }
    chain output {
        type filter hook output priority filter; policy drop;
        oifname "lo" accept
        ct state established,related accept
        ip daddr @s4 tcp dport 443 accept
        ip6 daddr @s6 tcp dport 443 accept
        reject with icmpx admin-prohibited
    }
}'
readonly NFT_MODULES="nf_tables nft_ct nft_reject_inet"

# Set by the firewall check: "" (not needed), ok, failed
easy_firewall=""

platform_usage() {
    cat <<USAGE
Usage: bash $EASY_SCRIPT [<site package>] [options]

Sets up ccd2 on Linux: podman, site settings, PATH, images. Installs missing
packages with apt (Debian, Ubuntu and relatives); elsewhere install podman 4.3
or newer first. Finished steps are skipped: run it again at any time.

<site package>            <NAME>/ next to lib/, or an example of site.examples/
                          (default: home)

Options:
  --force                 Replace a different site/ (its contents are deleted)
  --no-build              Do not build the images (the first ccd start does)
  -h, --help              Show this help

See $EASY_DOC.
USAGE
}

# No options of its own
platform_option() {
    :
}

# ---------------------------------------------------------------------------
# Host
# ---------------------------------------------------------------------------

# Dies unless this is Linux and a normal user, and ccd2 is in a directory that stays
platform_check_host() {
    if [[ "$(uname -s)" != Linux ]]; then
        die "$EASY_SCRIPT is for Linux" "macOS: see docs/macos.md; Windows: see docs/windows.md."
    fi
    if [[ "$(id -u)" == 0 ]]; then
        die "do not run this as root (sudo)" \
            "podman's images and containers belong to the user who starts it. The script asks for" \
            "your password itself if packages must be installed."
    fi
    case "$INSTALLED_DIR/" in
        /tmp/* | /var/tmp/*)
            die "ccd2 is in a temporary folder ($INSTALLED_DIR)" "Move it to a folder of its own, e.g. ~/tools/ccd2." ;;
    esac
}

# Nothing: unpacked files are usable as they are
platform_prepare_files() {
    :
}

platform_sha256() {
    sha256sum ${1+"$@"}
}

platform_startup_file() {
    case "$(basename "${SHELL:-/bin/bash}")" in
        zsh) printf '%s\n' "${ZDOTDIR:-$HOME}/.zshrc" ;;
        # Not .profile: only a new login reads that
        bash) printf '%s\n' "$HOME/.bashrc" ;;
    esac
}

# ---------------------------------------------------------------------------
# Packages
# ---------------------------------------------------------------------------

# Print the podman version apt would install, e.g. 5.4.2+ds1-2, or nothing
apt_podman_version() {
    LC_ALL=C apt-cache policy podman 2>/dev/null \
        | sed -n -E 's/^ *Candidate: *([0-9]+:)?([0-9].*)$/\2/p' | head -n 1
}

# Dies if apt offers podman, but none that is new enough. Returns 1 if it offers
# none at all
check_apt_podman() {
    local version
    version="$(apt_podman_version)" || version=""
    if [[ -z "$version" ]]; then
        return 1
    fi
    if [[ ! "$version" =~ ^([0-9]+)\.([0-9]+) ]] || ! is_podman_recent "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; then
        die "this release of your distribution only has podman $version, ccd needs $PODMAN_MIN_MAJOR.$PODMAN_MIN_MINOR or newer" \
            "Debian has it since version 12, Ubuntu since 24.04: upgrade the system, then start the easy" \
            "install again. Nothing was changed."
    fi
}

# Print how an administrator installs packages $1
print_admin_commands() {
    printf '%s\n' \
        "  sudo apt-get update && sudo apt-get install --install-recommends $1" \
        "or, where only root may do that (Debian, if root got a password at the installation):" \
        "  su - -c 'apt-get update && apt-get install --install-recommends $1'"
}

# Installs packages $1 (space-separated) with apt and sudo; returns 1 after a
# warning
apt_install() {
    local packages="$1"
    echo "Installing for all users of this computer: $packages (sudo may ask for your password)"
    if ! command -v sudo >/dev/null 2>&1 || ! sudo -v; then
        warn "you cannot install packages with sudo. Have this done by an administrator:"
        print_admin_commands "$packages" >&2
        return 1
    fi
    # Fails if any source of the user is broken, also one that is not needed here
    if ! sudo apt-get update; then
        warn "apt-get update failed, going on with the package lists that are there"
    fi
    if [[ " $packages " == *" podman "* ]] && ! check_apt_podman; then
        warn "apt offers no podman" "On Ubuntu it is in 'universe': sudo add-apt-repository universe"
        return 1
    fi
    # --install-recommends: podman only recommends what it needs without root
    # (uidmap, passt or slirp4netns), and a system can have that switched off
    # shellcheck disable=SC2086  # package names, split on purpose
    if ! sudo apt-get install -y --install-recommends $packages; then
        warn "apt-get could not install: $packages"
        if [[ "$site_company" == true ]]; then
            echo "  In a company network apt may need a proxy or an internal mirror: ask your administrator." >&2
        fi
        return 1
    fi
    hash -r
}

# Installs what is missing. Only podman and its tools (and for a company network
# curl and openssl) are a must; without jq there is just no status line
platform_packages() {
    local need="" want settings="$HOME/.claude/settings.json" tool
    step "Packages"
    command -v podman >/dev/null 2>&1 || need="podman"
    # Maps the user's subordinate IDs, without which there is no rootless podman
    command -v newuidmap >/dev/null 2>&1 || need="$need uidmap"
    if [[ "$site_company" == true ]]; then
        for tool in curl openssl; do
            command -v "$tool" >/dev/null 2>&1 || need="$need $tool"
        done
    fi
    need="$(trim "$need")"
    want="$need"
    # Only to add the status line to settings that are there already
    if [[ -s "$settings" ]] && ! command -v jq >/dev/null 2>&1; then
        want="$(trim "$need jq")"
    fi
    if [[ -z "$want" ]]; then
        echo "Everything needed is installed."
        return 0
    fi
    if ! command -v apt-get >/dev/null 2>&1; then
        if [[ -n "$need" ]]; then
            die "missing: $need" \
                "The easy install can only install packages with apt. Install them with the package manager" \
                "of your distribution (podman $PODMAN_MIN_MAJOR.$PODMAN_MIN_MINOR or newer; uidmap stands for the commands newuidmap and" \
                "newgidmap, in Fedora's shadow-utils), then start the easy install again."
        fi
        echo "jq is not installed: no status line can be added to $settings."
        return 0
    fi
    # Before asking for a password
    if [[ " $need " == *" podman "* ]]; then
        check_apt_podman || true
    fi
    if ! apt_install "$want" && [[ -n "$need" ]]; then
        die "missing: $need" "Install that, then start the easy install again."
    fi
}

# ---------------------------------------------------------------------------
# podman
# ---------------------------------------------------------------------------

platform_proxy_note() {
    printf '%s\n' \
        "podman downloads images through that proxy and passes the variables on to containers and" \
        "image builds. If it wants a sign-on, downloads fail there (407): then remove them."
}

# Print why the system may refuse the user namespaces of rootless podman
print_userns_hints() {
    local value
    value="$(cat "$SYSCTL_DIR/user/max_user_namespaces" 2>/dev/null || true)"
    if [[ "$value" == 0 ]]; then
        echo "This system allows no user namespaces (sysctl user.max_user_namespaces=0): ask your administrator."
    fi
    # Only kernels of Debian and its relatives have it
    value="$(cat "$SYSCTL_DIR/kernel/unprivileged_userns_clone" 2>/dev/null || true)"
    if [[ "$value" == 0 ]]; then
        echo "This system allows user namespaces only to root (sysctl kernel.unprivileged_userns_clone=0):"
        echo "ask your administrator."
    fi
    value="$(cat "$SYSCTL_DIR/kernel/apparmor_restrict_unprivileged_userns" 2>/dev/null || true)"
    if [[ "$value" == 1 ]]; then
        echo "AppArmor restricts user namespaces here (Ubuntu). The podman of the distribution should be"
        echo "allowed to use them, one from another source may not be. Yours: $(command -v podman)"
    fi
}

# Print the first subordinate ID above all that are given out
free_subid() {
    { cat "$ETC_DIR/subuid" "$ETC_DIR/subgid" 2>/dev/null || true; } \
        | awk -F: -v min="$SUBID_MIN" '
            BEGIN { free = min }
            $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $2 + $3 > free { free = $2 + $3 }
            END { printf "%d\n", free }'
}

# Dies unless podman can map a range of IDs. Asks podman, not /etc/subuid: the
# IDs can also come from a directory (sssd)
check_subids() {
    local map hint hints=() user first range how
    if ! map="$(podman unshare cat /proc/self/uid_map)"; then
        while IFS= read -r hint; do
            hints+=("$hint")
        done < <(print_userns_hints)
        die "podman cannot run without root on this system, see the message above" \
            ${hints[@]+"${hints[@]}"} "Then start the easy install again."
    fi
    if (( $(printf '%s\n' "$map" | wc -l) > 1 )); then
        return 0
    fi
    user="$(id -un)"
    first="$(free_subid)"
    range="$first-$((first + SUBID_COUNT - 1))"
    if [[ $'\n'"$(cut -d: -f1 "$ETC_DIR/passwd")"$'\n' == *$'\n'"$user"$'\n'* ]]; then
        how="  sudo usermod --add-subuids $range --add-subgids $range $user"
    else
        # usermod only knows users of /etc/passwd
        how="  printf '%s\n' '$user:$first:$SUBID_COUNT' | sudo tee -a /etc/subuid /etc/subgid"
    fi
    die "user $user has no subordinate IDs (/etc/subuid, /etc/subgid), which podman needs without root" \
        "That is usual for accounts from a company directory (Active Directory, LDAP). An administrator" \
        "can add them; the range is free on this computer:" \
        "$how" \
        "Then run this as $user, and start the easy install again:" \
        "  podman system migrate"
}

platform_test_hints() {
    local dir fs
    print_userns_hints
    dir="$(podman info --format '{{.Store.GraphRoot}}' 2>/dev/null)" || dir=""
    fs="$(stat -f -c %T "${dir:-$HOME}" 2>/dev/null)" || fs=""
    case "$fs" in
        nfs* | cifs | smb* | fuseblk | afs)
            echo "podman keeps its images in ${dir:-$HOME}, on a file system of the type $fs, where they"
            echo "do not work without root. Put them on a local disk: graphroot= in ~/.config/containers/storage.conf." ;;
    esac
    if [[ "$site_company" == true ]]; then
        echo "Certificate errors: this computer must trust the company's proxy, see \"Company Networks\" in $EASY_DOC."
        if [[ -n "$(proxy_variables)" ]]; then
            echo "Error 407: remove the proxy variables ($(proxy_variables | sed 's/ $//'))."
        fi
    fi
    echo "Is this computer online?"
}

platform_podman() {
    local rootless p chain
    step "podman"
    check_podman_version
    check_subids
    rootless="$(podman info --format '{{.Host.Security.Rootless}}')" \
        || die "podman does not work, see the message above" "Fix that, then start the easy install again."
    if [[ "$rootless" != true ]]; then
        die "podman does not run rootless, which ccd needs" \
            "Does it use the podman of root or of another computer (CONTAINER_HOST, podman system connection list)?"
    fi
    for p in $site_profiles; do
        chain="$(profile_chain "$p")"
        reset_conf
        load_profile_chain "$chain"
        check_memory "$p"
    done
    test_podman
}

# Checks that this kernel can do what the firewall kit needs: a container without
# root cannot load missing kernel modules. Only warns, but ccd starts no
# container with a firewall then.
platform_after_build() {
    local fw p chain image="" out
    fw="$(conf_value "$site_lines" firewall)"
    if [[ -z "$fw" || "$fw" == off ]]; then
        return 0
    fi
    for p in $site_profiles; do
        chain="$(profile_chain "$p")"
        expand_steps "$chain"
        if steps_have_kit firewall; then
            image="$(profile_image "$p")"
            break
        fi
    done
    if [[ -z "$image" ]]; then
        return 0
    fi
    step "Firewall"
    if out="$(printf '%s\n' "$NFT_TEST_RULES" | podman run --rm -i --network none --user 0 \
        --cap-add NET_ADMIN --security-opt label=disable --entrypoint /usr/sbin/nft "$image" -f - 2>&1)"; then
        easy_firewall=ok
        echo "The firewall of the containers works on this kernel."
        return 0
    fi
    easy_firewall=failed
    warn "the firewall of the containers does not work on this kernel" "$out"
    print_firewall_help >&2
}

print_firewall_help() {
    printf '%s\n' \
        "The kernel may lack modules, which only an administrator can load. Now and at every start:" \
        "  printf '%s\\n' $NFT_MODULES | sudo tee /etc/modules-load.d/ccd2.conf" \
        "  sudo systemctl restart systemd-modules-load" \
        "Then start the easy install again. Until it works, ccd only starts containers without" \
        "firewall (--firewall off), which can reach the whole internet."
}

# ---------------------------------------------------------------------------
# Claude Code's status line
# ---------------------------------------------------------------------------

platform_add_statusline() {
    # shellcheck disable=SC2016  # $c is jq's
    jq -r -s --arg c "$2" '
        if length != 1 or (.[0] | type) != "object" then error("not a JSON object")
        elif .[0] | has("statusLine") then "present"
        else .[0] + {statusLine: {type: "command", command: $c}} end' "$1"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

platform_summary() {
    local fw
    fw="$(conf_value "$site_lines" firewall)"
    if [[ "$easy_build" == false && -n "$fw" && "$fw" != off ]]; then
        echo "Not checked without the images (--no-build): whether the firewall works on this kernel."
    fi
    if [[ "$easy_firewall" == failed ]]; then
        echo "The firewall does not work yet, see the warning above: ccd will not start a container with it."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    easy_main ${1+"$@"}
    exit
fi
