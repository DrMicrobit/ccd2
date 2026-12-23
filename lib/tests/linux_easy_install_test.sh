#!/usr/bin/env bash
#
# Tests for lib/linux/easy-install.sh. Plain bash, runs on Linux: runs a copy of
# ccd2 in a throwaway home directory, with stubs first in PATH for podman and
# everything that touches the system. What the easy installs share (site
# packages, site/, PATH, CA certificates) is tested in macos_easy_install_test.sh.
#
# Run: bash lib/tests/linux_easy_install_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x lib/linux/easy-install.sh lib/tests/linux_easy_install_test.sh
# TEST_BASH=<absolute path of another bash> runs the script with that one, e.g.
# /usr/local/bin/bash-3.2 (profile scriptdev).
#

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$(cd "$TESTS_DIR/../.." && pwd)"
TEST_BASH="${TEST_BASH-$(command -v bash)}"
# No fallback to another bash: such a run would prove nothing
if [[ "$TEST_BASH" != /* || -d "$TEST_BASH" || ! -x "$TEST_BASH" ]]; then
    echo "TEST_BASH: '$TEST_BASH' is not the absolute path of a bash" >&2
    exit 2
fi

# Not below /tmp: the script refuses ccd2 there
TMP="$(mktemp -d "$HOME/.ccd2-test.XXXXXX")" || exit 2
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT

passed=0
failed=0

pass() { passed=$((passed + 1)); }
fail() {
    failed=$((failed + 1))
    printf 'FAIL: %s\n' "$1"
    shift
    if [[ $# -gt 0 ]]; then
        printf '      %s\n' "$@"
    fi
}

# assert_eq <description> <expected> <actual>
assert_eq() {
    if [[ "$2" == "$3" ]]; then
        pass
    else
        fail "$1" "expected: '$2'" "actual:   '$3'"
    fi
}

# assert_contains <description> <needle> <haystack>
assert_contains() {
    if [[ "$3" == *"$2"* ]]; then
        pass
    else
        fail "$1" "missing: '$2'" "in:      '$3'"
    fi
}

# assert_not_contains <description> <needle> <haystack>
assert_not_contains() {
    if [[ "$3" != *"$2"* ]]; then
        pass
    else
        fail "$1" "unwanted: '$2'" "in:       '$3'"
    fi
}

# ---------------------------------------------------------------------------
# Stubs. They log their calls to $S/log and keep their state as files in $S.
# ---------------------------------------------------------------------------

STUBS="$TMP/stubs"
TOOLS="$TMP/tools"
READY="$TMP/ready"
mkdir -p "$STUBS" "$TOOLS" "$READY"
# The system's tools, but none that a test wants to be missing
for f in /bin/* /usr/bin/*; do
    case "${f##*/}" in
        podman | ccd | newuidmap | sudo | apt-get | apt-cache | jq | curl | openssl) ;;
        *) printf '%s\0' "$f" ;;
    esac
done | xargs -0 ln -sf -t "$TOOLS"

# stub <file>: writes a stub from stdin
stub() {
    { printf '#!%s\n' "$(command -v bash)"; cat; } > "$1"
    chmod 755 "$1"
}
stub "$STUBS/uname" <<'STUB'
if [[ "${1:-}" == -m ]]; then echo x86_64; else cat "$S/os"; fi
STUB
stub "$STUBS/id" <<'STUB'
if [[ "$*" == -u ]]; then cat "$S/uid"; else cat "$S/user"; fi
STUB
stub "$STUBS/stat" <<'STUB'
if [[ "$1" == -f ]]; then cat "$S/fstype"; else exec /usr/bin/stat "$@"; fi
STUB

# What `with` and the stub of apt-get copy to $B, the bin/ of a test
stub "$READY/sudo" <<'STUB'
echo "sudo $*" >> "$S/log"
[[ ! -e "$S/no-sudo" ]] || { echo "tester is not in the sudoers file." >&2; exit 1; }
[[ "$1" == -v ]] || "$@"
STUB
stub "$READY/apt-cache" <<'STUB'
[[ "$LC_ALL $*" == "C policy podman" ]] || exit 1
[[ -s "$S/candidate" ]] || exit 0
printf 'podman:\n  Installed: (none)\n  Candidate: %s\n  Version table:\n' "$(cat "$S/candidate")"
STUB
stub "$READY/apt-get" <<'STUB'
case "$1" in
    update)
        [[ ! -e "$S/after-update" ]] || cp "$S/after-update" "$S/candidate"
        [[ ! -e "$S/update-fails" ]] || exit 100 ;;
    install)
        [[ ! -e "$S/install-fails" ]] || exit 100
        shift
        for p in "$@"; do
            case "$p" in
                -*) ;;
                uidmap) cp "$S/ready/newuidmap" "$B/" ;;
                *) cp -P "$S/ready/$p" "$B/" ;;
            esac
        done ;;
esac
STUB
stub "$READY/newuidmap" < /dev/null
ln -s "$(command -v jq)" "$READY/jq"
ln -s "$(command -v openssl)" "$READY/openssl"
stub "$READY/curl" <<'STUB'
echo "curl $*" >> "$S/log"
case "$*" in
    *llm.corp.invalid*) [[ ! -e "$S/no-gateway" ]] || exit 6; printf 401 ;;
    *) exit 6 ;;
esac
STUB
stub "$READY/podman" <<'STUB'
echo "podman $*" >> "$S/log"
case "$1 ${2:-}" in
    "--version "*) echo "podman version $(cat "$S/version")" ;;
    "unshare cat")
        [[ ! -e "$S/no-userns" ]] || { echo "cannot re-exec process" >&2; exit 125; }
        echo "         0       1000          1"
        [[ -e "$S/no-subids" ]] || echo "         1     100000      65536" ;;
    "info "*)
        case "$*" in
            *Rootless*) cat "$S/rootless" ;;
            *Arch*) echo amd64 ;;
            *MemTotal*) echo 8589934592 ;;
            *GraphRoot*) echo "$HOME/.local/share/containers/storage" ;;
        esac ;;
    "run "*)
        case "$*" in
            *"/usr/sbin/nft "*)
                cat > "$S/rules"
                [[ ! -e "$S/no-nft" ]] || { echo "Error: Could not process rule: Operation not supported" >&2; exit 1; } ;;
            *) [[ ! -e "$S/run-fails" ]] || exit 125 ;;
        esac ;;
    "image exists") [[ ! -e "$S/no-images" ]] ;;
    "image inspect") echo 'node|/workspace' ;;
esac
STUB

# with <command>...: installs these
with() {
    local t
    for t in "$@"; do cp -P "$READY/$t" "$B/"; done
}

# fresh <command>...: a new home with ccd2 in ~/tools/ccd2, on a computer with only
# these commands of the ones in $READY
n=0
fresh() {
    n=$((n + 1))
    H="$TMP/home$n"
    S="$TMP/state$n"
    B="$TMP/bin$n"
    C="$H/tools/ccd2"
    mkdir -p "$C/lib" "$S/etc" "$S/sys/user" "$S/sys/kernel" "$B"
    cp -R "$SRC_DIR/bin" "$SRC_DIR/site.examples" "$SRC_DIR/homelinux_easyinstall.sh" "$C/"
    cp -R "$SRC_DIR"/lib/{claude,contract,cores,kits,profiles,linux,easy-install-common.sh,prepare-offline.sh} "$C/lib/"
    printf '0.0.1\n' > "$C/lib/VERSION"
    sed -e "s|^ETC_DIR=.*|ETC_DIR=$S/etc|" -e "s|^SYSCTL_DIR=.*|SYSCTL_DIR=$S/sys|" \
        "$SRC_DIR/lib/linux/easy-install.sh" > "$C/lib/linux/easy-install.sh"
    ln -s "$READY" "$S/ready"
    echo Linux > "$S/os"
    echo 1000 > "$S/uid"
    echo tester > "$S/user"
    echo ext2/ext3 > "$S/fstype"
    echo 5.4.2 > "$S/version"
    echo true > "$S/rootless"
    echo 5.4.2+ds1-2 > "$S/candidate"
    printf '%s\n' root:x:0:0:: tester:x:1000:1000:: > "$S/etc/passwd"
    : > "$S/log"
    with "$@"
}
# A new Debian, where the user may use sudo
new_debian() { fresh sudo apt-get apt-cache; }
# Everything is installed, and there is no way to install more
all_there() { fresh podman newuidmap jq curl openssl; }

# easy [args]: runs the script; prints its output and rc=<status>
easy() {
    local rc=0 out
    out="$(env -i HOME="$H" S="$S" B="$B" SHELL="${LOGIN_SHELL-/bin/bash}" TERM=dumb \
        PATH="$B:$STUBS:$TOOLS" ${EXTRA_ENV:+"$EXTRA_ENV"} \
        "$TEST_BASH" "$C/lib/linux/easy-install.sh" ${1+"$@"} < /dev/null 2>&1)" || rc=$?
    printf '%s\nrc=%s\n' "$out" "$rc"
}
log() { cat "$S/log"; }
exists() { if [[ -e "$1" ]]; then echo yes; else echo no; fi; }
home_files() {
    (cd "$H" && find . -type f ! -name '*.log' ! -name .easy-install -exec sha256sum {} + | LC_ALL=C sort)
}

# --- first run on a new computer ------------------------------------------
new_debian
out="$(easy)"
log="$(log)"
assert_contains "new: exit 0" "rc=0" "$out"
assert_contains "new: package lists first" "sudo apt-get update
sudo apt-get install -y --install-recommends podman uidmap" "$log"
assert_contains "new: podman" "podman version 5.4.2 ($B/podman)" "$out"
assert_contains "new: test container" "--userns=keep-id:uid=1000,gid=1000 --security-opt label=disable docker.io/library/debian" "$log"
assert_contains "new: default profile" "Profile claude-minimal:" "$out"
assert_contains "new: what starts" "Claude Code starts in the container." "$out"
assert_contains "new: firewall checked" "The firewall of the containers works on this kernel." "$out"
assert_contains "new: firewall check in the built image, without network" \
    "podman run --rm -i --network none --user 0 --cap-add NET_ADMIN --security-opt label=disable --entrypoint /usr/sbin/nft localhost/ccd2-profile-claude-minimal:latest -f -" "$log"
assert_contains "new: rules given to nft" "table inet ccd2_test {" "$(cat "$S/rules")"
assert_eq "new: ~/.claude" "drwx------" "$(find "$H/.claude" -maxdepth 0 -exec ls -ld {} + | cut -c1-10)"
assert_eq "new: site.conf copied" "" "$(diff "$C/site.examples/home/site.conf" "$C/site/site.conf")"
assert_contains "new: site record" "Written by lib/linux/easy-install.sh" "$(cat "$C/site/.easy-install")"
assert_contains "new: PATH in .bashrc" "# >>> ccd2 PATH (lib/linux/easy-install.sh) >>>" "$(cat "$H/.bashrc")"
# shellcheck disable=SC2016  # expanded by the inner bash
assert_eq "new: the PATH line works" "$C/bin/ccd" "$(HOME="$H" bash -c 'source "$HOME/.bashrc"; command -v ccd')"
assert_contains "new: status line without jq, as there are no settings" "Added the status line" "$out"
assert_eq "new: status line entry" "bash ~/.claude/statusline.sh" "$(jq -r .statusLine.command "$H/.claude/settings.json")"
assert_not_contains "new: nothing about a Mac" "Mac" "$out"
assert_contains "new: log written" "== Done" "$(cat "$H/.local/state/ccd2/easy-install.log")"

# Again: nothing to install or change
with jq
: > "$S/log"
before="$(home_files)"
out="$(easy)"
assert_contains "again: exit 0" "rc=0" "$out"
assert_contains "again: nothing to install" "Everything needed is installed." "$out"
assert_not_contains "again: no sudo" "sudo" "$(log)"
assert_eq "again: no file changed" "$before" "$(home_files)"

# The starter
all_there
out="$(cd / && env -i HOME="$H" S="$S" B="$B" SHELL=/bin/bash PATH="$B:$STUBS:$TOOLS" \
    bash "$C/homelinux_easyinstall.sh" --no-build 2>&1; echo "rc=$?")"
assert_contains "starter: runs the site home" "Site package : home" "$out"
assert_contains "starter: passes options on" "(not built: --no-build)" "$out"
assert_contains "starter: exit 0" "rc=0" "$out"
assert_contains "--no-build: firewall not checked, said so" "Not checked without the images" "$out"
assert_not_contains "--no-build: no firewall check" "nft" "$(log)"

# --- options and host -----------------------------------------------------
all_there
assert_contains "--help" "Usage: bash lib/linux/easy-install.sh" "$(easy --help)"
for o in --keep-in-backup --podman-version --bogus; do
    assert_contains "$o: refused" "unknown option '$o'" "$(easy "$o" 1.2.3)"
done
assert_contains "unknown option: help named" "bash lib/linux/easy-install.sh --help" "$(easy --bogus)"
echo Darwin > "$S/os"
assert_contains "macOS: refused" "is for Linux" "$(easy)"
echo Linux > "$S/os"
echo 0 > "$S/uid"
assert_contains "root: refused" "do not run this as root" "$(easy)"
assert_eq "refused: nothing changed" "no no" "$(exists "$C/site") $(exists "$H/.claude")"

# --- packages -------------------------------------------------------------
# too_old <description> <output>: refused, before anything was changed
too_old() {
    assert_contains "$1: refused" "only has podman 3.4.4+ds1-1ubuntu1, ccd needs 4.3 or newer" "$2"
    assert_contains "$1: exit 1" "rc=1" "$2"
    assert_not_contains "$1: nothing installed" "apt-get install" "$(log)"
    assert_eq "$1: no site/" "no" "$(exists "$C/site")"
}
new_debian
echo 3.4.4+ds1-1ubuntu1 > "$S/candidate"
too_old "Ubuntu 22.04" "$(easy)"
assert_not_contains "Ubuntu 22.04: no password asked" "sudo" "$(log)"
new_debian
: > "$S/candidate"
echo 3.4.4+ds1-1ubuntu1 > "$S/after-update"
too_old "Ubuntu 22.04, no package lists yet" "$(easy)"

new_debian
echo 1:4.3.1+ds1-8 > "$S/candidate"
echo 4.3.1 > "$S/version"
assert_contains "Debian 12, with an epoch: fine" "rc=0" "$(easy --no-build)"

new_debian
echo '(none)' > "$S/candidate"
out="$(easy)"
assert_contains "no podman in apt: refused" "apt offers no podman" "$out"
assert_contains "no podman in apt: exit 1" "rc=1" "$out"

new_debian
touch "$S/no-sudo"
out="$(easy)"
assert_contains "no sudo rights: command for sudo" "sudo apt-get update && sudo apt-get install --install-recommends podman uidmap" "$out"
assert_contains "no sudo rights: command for root" "su - -c 'apt-get update && apt-get install --install-recommends podman uidmap'" "$out"
assert_contains "no sudo rights: exit 1" "rc=1" "$out"
fresh apt-get apt-cache
assert_contains "no sudo at all: command for root" "su - -c '" "$(easy)"

new_debian
touch "$S/update-fails"
out="$(easy --no-build)"
assert_contains "apt-get update fails: warned" "Warning: apt-get update failed" "$out"
assert_contains "apt-get update fails: goes on" "rc=0" "$out"
new_debian
touch "$S/install-fails"
out="$(easy)"
assert_contains "apt-get install fails: warned" "could not install: podman uidmap" "$out"
assert_contains "apt-get install fails: exit 1" "rc=1" "$out"

# Without apt
fresh sudo
out="$(easy)"
assert_contains "no apt: says what is missing" "missing: podman uidmap" "$out"
assert_contains "no apt: exit 1" "rc=1" "$out"
all_there
assert_contains "no apt, podman there: fine" "rc=0" "$(easy)"

# podman installed
new_debian
with podman
out="$(easy --no-build)"
assert_contains "podman without uidmap: only that" "install -y --install-recommends uidmap" "$(log)"
assert_contains "podman without uidmap: exit 0" "rc=0" "$out"
all_there
echo 3.4.4 > "$S/version"
out="$(easy)"
assert_contains "old podman installed: refused" "podman version 3.4.4 is too old, 4.3 or newer" "$out"
assert_contains "old podman installed: exit 1" "rc=1" "$out"

# --- podman ---------------------------------------------------------------
all_there
touch "$S/no-subids"
assert_contains "no subordinate IDs, no files: the usual first one" "--add-subuids 100000-165535" "$(easy)"
printf '%s\n' root:100000:65536 other:231072:65536 > "$S/etc/subuid"
printf '%s\n' other:165536:65536 > "$S/etc/subgid"
out="$(easy)"
assert_contains "no subordinate IDs: command, free range" "sudo usermod --add-subuids 296608-362143 --add-subgids 296608-362143 tester" "$out"
assert_contains "no subordinate IDs: podman must read them again" "podman system migrate" "$out"
assert_contains "no subordinate IDs: exit 1" "rc=1" "$out"
assert_not_contains "no subordinate IDs: podman not changed" "migrate" "$(log)"
printf '%s\n' 'CORP\jane' > "$S/user"
out="$(easy)"
assert_contains "directory user: lines for the files" \
    "printf '%s\\n' 'CORP\\jane:296608:65536' | sudo tee -a /etc/subuid /etc/subgid" "$out"
assert_not_contains "directory user: not usermod" "usermod" "$out"

all_there
touch "$S/no-userns"
echo 1 > "$S/sys/kernel/apparmor_restrict_unprivileged_userns"
out="$(easy)"
assert_contains "no user namespaces: podman's message" "cannot re-exec process" "$out"
assert_contains "no user namespaces: AppArmor named" "AppArmor restricts user namespaces" "$out"
assert_contains "no user namespaces: exit 1" "rc=1" "$out"
echo 0 > "$S/sys/kernel/apparmor_restrict_unprivileged_userns"
echo 0 > "$S/sys/kernel/unprivileged_userns_clone"
echo 0 > "$S/sys/user/max_user_namespaces"
out="$(easy)"
assert_not_contains "no user namespaces: AppArmor off" "AppArmor" "$out"
assert_contains "no user namespaces: Debian's sysctl" "kernel.unprivileged_userns_clone=0" "$out"
assert_contains "no user namespaces: sysctl" "user.max_user_namespaces=0" "$out"

all_there
echo false > "$S/rootless"
assert_contains "not rootless: refused" "does not run rootless" "$(easy)"
echo true > "$S/rootless"
touch "$S/run-fails"
out="$(easy)"
assert_contains "test fails: exit 1" "rc=1" "$out"
assert_contains "test fails: hint" "Is this computer online?" "$out"
assert_not_contains "test fails: local disk is fine" "file system of the type" "$out"
echo nfs4 > "$S/fstype"
assert_contains "test fails: network file system" "file system of the type nfs4" "$(easy)"

# --- firewall -------------------------------------------------------------
all_there
touch "$S/no-nft"
out="$(easy)"
assert_contains "no nftables: warned" "the firewall of the containers does not work on this kernel" "$out"
assert_contains "no nftables: nft's message" "Operation not supported" "$out"
assert_contains "no nftables: modules" "printf '%s\\n' nf_tables nft_ct nft_reject_inet | sudo tee /etc/modules-load.d/ccd2.conf" "$out"
assert_contains "no nftables: said at the end" "The firewall does not work yet" "$out"
assert_contains "no nftables: finishes" "rc=0" "$out"

# package <name> <site.conf line>...: a site package next to lib/
package() {
    local name="$1"
    shift
    mkdir -p "$C/$name/site/firewall"
    printf '%s\n' "$@" > "$C/$name/site/site.conf"
    printf '%s\n' 'allow=github.com' > "$C/$name/site/firewall/corp.conf"
}
all_there
package OPEN firewall=off
out="$(easy OPEN)"
assert_contains "no firewall selected: exit 0" "rc=0" "$out"
assert_not_contains "no firewall selected: not checked" "nft" "$(log)"
package OPEN firewall=corp 'profiles=minimal python'
easy OPEN > /dev/null
assert_contains "firewall: the first profile with the kit" "nft localhost/ccd2-profile-python:latest" "$(log)"

# --- PATH -----------------------------------------------------------------
all_there
touch "$H/.profile"
LOGIN_SHELL=/usr/bin/zsh easy --no-build > /dev/null
assert_eq "zsh: only .zshrc" "yes no" "$(exists "$H/.zshrc") $(exists "$H/.bashrc")"
LOGIN_SHELL='' easy --no-build > /dev/null
assert_eq "no SHELL: .bashrc, not .profile" "yes|" "$(exists "$H/.bashrc")|$(cat "$H/.profile")"
assert_contains "other shell: warned" "neither zsh nor bash" "$(LOGIN_SHELL=/usr/bin/fish easy --no-build)"

# --- status line ----------------------------------------------------------
SETTINGS='{"model": "opus", "env": {"TOKEN": "gehe\u00efm \u2713 é"}, "big": [1, 2]}'
settings() {
    mkdir "$H/.claude"
    printf '%s' "$1" > "$H/.claude/settings.json"
}
fresh sudo apt-get apt-cache podman newuidmap
settings "$SETTINGS"
out="$(easy --no-build)"
assert_contains "settings, no jq: installed" "install -y --install-recommends jq" "$(log)"
assert_contains "settings: added" "Added the status line" "$out"
assert_eq "settings: entry" "command bash ~/.claude/statusline.sh" \
    "$(jq -r '.statusLine | "\(.type) \(.command)"' "$H/.claude/settings.json")"
assert_eq "settings: others kept" "$(jq -S . <<< "$SETTINGS")" "$(jq -S 'del(.statusLine)' "$H/.claude/settings.json")"
assert_eq "settings: backup" "$SETTINGS" "$(cat "$H/.claude"/settings.json.bak-*)"

for tools in "apt-get apt-cache" "sudo"; do
    # shellcheck disable=SC2086  # split on purpose
    fresh podman newuidmap $tools
    settings "$SETTINGS"
    out="$(easy --no-build)"
    assert_contains "no jq, only $tools: goes on" "rc=0" "$out"
    assert_contains "no jq, only $tools: warned" "Warning: no status line added" "$out"
    assert_eq "no jq, only $tools: unchanged" "$SETTINGS" "$(cat "$H/.claude/settings.json")"
done

own='{"statusLine": {"type": "command", "command": "mine"}}'
all_there
settings "$own"
assert_contains "own entry: kept" "has a status line" "$(easy --no-build)"
assert_eq "own entry: unchanged" "$own" "$(cat "$H/.claude/settings.json")"

for s in '{"a": 1,}' '[1]' 'null' '{} {}'; do
    all_there
    settings "$s"
    out="$(easy --no-build)"
    assert_contains "settings '$s': warned" "Warning: no status line added" "$out"
    assert_contains "settings '$s': goes on" "rc=0" "$out"
    assert_eq "settings '$s': unchanged, no script" "$s" \
        "$(cat "$H/.claude/settings.json")$(find "$H/.claude" -name statusline.sh)"
done
all_there
settings $' \n'
easy --no-build > /dev/null
assert_eq "blank settings: entry" "bash ~/.claude/statusline.sh" "$(jq -r .statusLine.command "$H/.claude/settings.json")"

# --- company network ------------------------------------------------------
company() { package ACME firewall=corp env=ANTHROPIC_BASE_URL=https://llm.corp.invalid; }
new_debian
company
out="$(easy ACME --no-build)"
assert_contains "company: also curl and openssl" "install -y --install-recommends podman uidmap curl openssl" "$(log)"
assert_contains "company: exit 0" "rc=0" "$out"
assert_contains "company: gateway checked" "The LLM gateway https://llm.corp.invalid answers." "$out"
assert_eq "company: no login" "true" "$(jq .hasCompletedOnboarding "$H/.claude/.claude.json")"
assert_contains "company: page named" "\"Company Networks\" in docs/linux.md" "$out"
assert_not_contains "company: no podman machine" "machine" "$(log)"
assert_not_contains "company: nothing about a Mac" "Mac" "$out"
touch "$S/no-gateway" "$S/run-fails"
out="$(EXTRA_ENV=HTTPS_PROXY=http://p:1 easy ACME --no-build)"
assert_contains "company: gateway does not answer" "Connect this computer to the company network" "$out"
assert_contains "company: proxy variable, warned" "Warning: set in this terminal: HTTPS_PROXY" "$out"
assert_contains "company: what podman does with it" "  podman downloads images through that proxy and passes the variables on to containers and
  image builds." "$out"
assert_contains "company, test fails: certificate hint" "this computer must trust the company's proxy" "$out"
assert_contains "company, test fails: proxy hint" "remove the proxy variables (HTTPS_PROXY)" "$out"
new_debian
company
touch "$S/install-fails"
assert_contains "company, apt fails: hint" "apt may need a proxy or an internal mirror" "$(easy ACME)"

echo "bash tested: $("$TEST_BASH" --version | head -n 1)"
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
