#!/usr/bin/env bash
#
# Tests for lib/macos/easy-install.sh. Plain bash, runs on Linux and macOS: runs
# a copy of ccd2 in a throwaway home directory, with stubs first in PATH for
# podman and everything that is macOS only or touches the system.
#
# Run: bash lib/tests/macos_easy_install_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x lib/macos/easy-install.sh lib/tests/macos_easy_install_test.sh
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
TMP="$(mktemp -d "$HOME/.ccd2-test.XXXXXX")"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT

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
        fail "$1" "unexpected: '$2'" "in:         '$3'"
    fi
}

# ---------------------------------------------------------------------------
# Stubs. They log their calls to $S/log and keep their state as files in $S.
# ---------------------------------------------------------------------------

STUBS="$TMP/stubs"
TOOLS="$TMP/tools"
mkdir -p "$STUBS" "$TOOLS"
# The system's tools, but never its podman
for d in /bin /usr/bin; do
    ln -sf "$d"/* "$TOOLS/" 2>/dev/null
done
rm -f "$TOOLS/podman" "$TOOLS/ccd"

# stub <name>: writes a stub from stdin
stub() {
    { printf '#!%s\n' "$(command -v bash)"; cat; } > "$STUBS/$1"
    chmod 755 "$STUBS/$1"
}
stub uname <<'STUB'
if [[ "${1:-}" == -m ]]; then echo x86_64; else cat "$S/os"; fi
STUB
stub sysctl <<'STUB'
cat "$S/arm64"
STUB
stub id <<'STUB'
if [[ "$*" == -u ]]; then cat "$S/uid"; else echo tester; fi
STUB
stub xattr <<'STUB'
echo "xattr $*" >> "$S/log"
STUB
stub tmutil <<'STUB'
echo "tmutil $*" >> "$S/log"
case "$1" in
    isexcluded) if grep -q -x -F "$2" "$S/excluded"; then echo "[Excluded]    $2"; else echo "[Included]    $2"; fi ;;
    addexclusion) [[ ! -e "$S/tmutil-fails" ]] || exit 1; [[ -d "$2" ]] || exit 1; echo "$2" >> "$S/excluded" ;;
esac
STUB
stub curl <<'STUB'
echo "curl $*" >> "$S/log"
out=""; url=""; proxy=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -x) proxy="$2"; shift ;;
        https://*) url="$1" ;;
    esac
    shift
done
[[ ! -e "$S/offline" ]] || exit 6
# Reachable only through the proxy
[[ ! -e "$S/proxy-only" || -n "$proxy" ]] || exit 6
case "$url" in
    *registry.npmjs.org*/latest) cat "$S/npm.json" 2>/dev/null || exit 22 ;;
    *registry.npmjs.org*.tgz) echo claude > "$out" ;;
    *llm.corp.invalid*) [[ ! -e "$S/no-gateway" ]] || exit 6; printf 401 ;;
    *api.github.com*) cat "$S/releases.json" ;;
    *.pkg) echo "$url" > "$out" ;;
    */shasums) cp "$S/shasums" "$out" 2>/dev/null \
        || printf '%s  other.zip\n%s  podman-installer-macos-arm64.pkg\n' 00 \
            "$(shasum -a 256 "$(dirname "$out")/podman-installer-macos-arm64.pkg" | cut -d' ' -f1)" > "$out" ;;
esac
STUB
stub pkgutil <<'STUB'
[[ ! -e "$S/unsigned" ]] || { echo "Status: no signature"; exit 1; }
printf '%s\n' "Status: signed" "    1. Developer ID Installer: Test (ABC)"
STUB
stub sudo <<'STUB'
echo "sudo $*" >> "$S/log"
"$@"
STUB
stub installer <<'STUB'
[[ ! -e "$S/no-admin" ]] || exit 1
cp "$S/podman" "$(dirname "$0")/podman"
STUB
# On a Mac the real one; elsewhere node with a stand-in for the call into macOS
if [[ -x /usr/bin/osascript ]]; then
    stub osascript <<'STUB'
[[ ! -e "$S/osascript-fails" ]] || exit 1
exec /usr/bin/osascript "$@"
STUB
else
    stub osascript <<STUB
[[ ! -e "\$S/osascript-fails" ]] || exit 1
[[ "\$1 \$2 \$3" == "-l JavaScript -e" ]] || exit 1
shift 3
exec "$(command -v node)" -e '
const ObjC = { unwrap: s => s };
const \$ = { NSUTF8StringEncoding: 4, NSString: { stringWithContentsOfFileEncodingError:
    file => require("fs").readFileSync(file, "utf8") } };
const [js, ...args] = process.argv.slice(1);
console.log(new Function("\$", "ObjC", js + "\nreturn run;")(\$, ObjC)(args));
' -- "\$@"
STUB
fi
PODMAN_STUB="$TMP/podman"
stub podman <<'STUB'
echo "podman $*" >> "$S/log"
case "$1 ${2:-}" in
    "--version "*) echo "podman version $(cat "$S/version")" ;;
    "info "*)
        [[ "$(cat "$S/machine")" == running ]] || exit 125
        case "$*" in
            *Rootless*) cat "$S/rootless" ;;
            *Arch*) echo arm64 ;;
            *MemTotal*) echo 8589934592 ;;
        esac ;;
    "machine list") [[ "$(cat "$S/machine")" == none ]] || echo 'podman-machine-default*' ;;
    "machine init")
        if [[ "${3:-}" == --help ]]; then
            echo "  --memory uint"
            [[ -e "$S/no-import-ca" ]] || echo "  --import-native-ca"
            exit
        fi
        echo stopped > "$S/machine" ;;
    "machine start") echo running > "$S/machine" ;;
    "machine inspect") echo "podman-machine-default $(cat "$S/machine")" ;;
    "run "*) [[ ! -e "$S/run-fails" ]] || exit 125 ;;
    "image exists") [[ ! -e "$S/no-images" ]] ;;
    "image inspect") echo 'node|/workspace' ;;
esac
STUB
mv "$STUBS/podman" "$PODMAN_STUB"

# The trust store of the Mac: $S/system.pem; without it nothing is trusted
stub security <<'STUB'
case "$1" in
    find-certificate) cat "$S/system.pem" 2>/dev/null ;;
    verify-cert) [[ -s "$S/system.pem" ]] || { echo "not trusted"; exit 1; } ;;
esac
STUB

# reset: a new home with ccd2 in ~/tools/ccd2, no podman, nothing set up
n=0
reset() {
    n=$((n + 1))
    H="$TMP/home$n"
    S="$TMP/state$n"
    C="$H/tools/ccd2"
    mkdir -p "$C/lib" "$S"
    cp -R "$SRC_DIR/bin" "$SRC_DIR/site.examples" "$SRC_DIR/homemac_easyinstall.command" "$C/"
    cp -R "$SRC_DIR"/lib/{claude,contract,cores,kits,profiles,macos,easy-install-common.sh,prepare-offline.sh} "$C/lib/"
    printf '0.0.1\n' > "$C/lib/VERSION"
    echo Darwin > "$S/os"
    echo 1 > "$S/arm64"
    echo 501 > "$S/uid"
    echo none > "$S/machine"
    echo true > "$S/rootless"
    echo 6.2.1 > "$S/version"
    : > "$S/excluded"
    : > "$S/log"
    cp "$PODMAN_STUB" "$S/podman"
    rm -f "$STUBS/podman"
    # As GitHub lists them: by date, so 5.8.11 comes before 6.2.0. 6.10.0 has no
    # package for Apple silicon, 6.3.0 is a pre-release
    local b=https://github.com/podman-container-tools/podman/releases/download
    printf '      "browser_download_url": "%s"\n' \
        "$b/v5.8.11/podman-installer-macos-arm64.pkg" "$b/v6.3.0-rc1/podman-installer-macos-arm64.pkg" \
        "$b/v6.10.0/podman-installer-macos-amd64.pkg" "$b/v6.2.0/podman-installer-macos-arm64.pkg" \
        "$b/v6.0.9/podman-installer-macos-arm64.pkg" > "$S/releases.json"
}
with_podman() { cp "$PODMAN_STUB" "$STUBS/podman"; }

# easy [args]: runs the script; prints its output and rc=<status>
easy() {
    local rc=0 out
    out="$(env -i HOME="$H" S="$S" SHELL="${LOGIN_SHELL:-/bin/zsh}" TERM=dumb \
        PATH="${EXTRA_PATH:+$EXTRA_PATH:}$STUBS:$TOOLS" ${EXTRA_ENV:+"$EXTRA_ENV"} \
        "$TEST_BASH" "${SCRIPT:-$C/lib/macos/easy-install.sh}" ${1+"$@"} < /dev/null 2>&1)" || rc=$?
    printf '%s\nrc=%s\n' "$out" "$rc"
}
machine_dir() { printf '%s\n' "$H/.local/share/containers/podman/machine"; }

# --- first run on a new Mac -----------------------------------------------
reset
out="$(easy)"
log="$(cat "$S/log")"
assert_contains "new Mac: exit 0" "rc=0" "$out"
assert_contains "new Mac: highest version, not the first listed" "Downloading podman 6.2.0 ..." "$out"
assert_contains "new Mac: installed with sudo" "sudo installer -pkg" "$log"
assert_contains "new Mac: signer shown" "ok: Developer ID Installer: Test (ABC)" "$out"
assert_contains "new Mac: machine memory" "podman machine init --memory 4096" "$log"
assert_contains "new Mac: machine started" "podman machine start" "$log"
assert_contains "new Mac: test container" "--userns=keep-id:uid=1000,gid=1000 --security-opt label=disable docker.io/library/debian" "$log"
assert_contains "new Mac: default profile" "Profile claude-minimal:" "$out"
assert_contains "new Mac: what starts" "Claude Code starts in the container." "$out"
assert_contains "new Mac: quarantine removed" "xattr -dr com.apple.quarantine $C" "$log"
assert_eq "new Mac: excluded from Time Machine" "$(machine_dir) $H/.cache/ccd2" "$(tr '\n' ' ' < "$S/excluded" | sed 's/ $//')"
assert_eq "new Mac: excluded before the machine is created" "podman machine init --memory 4096" \
    "$(grep -E '^(tmutil addexclusion|podman machine init)' "$S/log" | tail -n 1)"
assert_contains "new Mac: says what is not backed up" "/persistent and the shell" "$out"
assert_eq "new Mac: ~/.claude" "yes" "$([[ -d "$H/.claude" ]] && echo yes)"
assert_eq "new Mac: site.conf copied" "" "$(diff "$C/site.examples/home/site.conf" "$C/site/site.conf")"
assert_contains "new Mac: site record" "package=home" "$(cat "$C/site/.easy-install")"
assert_contains "new Mac: site record version" "version=0.0.1" "$(cat "$C/site/.easy-install")"
assert_contains "new Mac: PATH" "export PATH=$C/bin:\"\$PATH\"" "$(cat "$H/.zshrc")"
assert_contains "new Mac: log written" "== Done" "$(cat "$H/.local/state/ccd2/easy-install.log")"
assert_not_contains "home site: no gateway note" "LLM gateway" "$out"
assert_not_contains "home site: no company step" "Company network" "$out"
assert_not_contains "home site: no CA import" "import-native-ca" "$log"
assert_eq "home site: login not skipped, no cache of certificates" "" \
    "$(find "$H/.claude" -name .claude.json; find "$H/.cache" -name ca -o -name claude-code)"

# Again: nothing changes
rc_before="$(cat "$H/.zshrc")"
: > "$S/log"
out="$(easy)"
log="$(cat "$S/log")"
assert_contains "again: exit 0" "rc=0" "$out"
assert_contains "again: site" "site is up to date" "$out"
assert_contains "again: PATH" "on the PATH of new terminals already" "$out"
assert_eq "again: .zshrc unchanged" "$rc_before" "$(cat "$H/.zshrc")"
assert_not_contains "again: no install" "installer" "$log"
assert_not_contains "again: no new machine" "machine init" "$log"
assert_not_contains "again: machine not restarted" "machine start" "$log"
assert_not_contains "again: no new exclusion" "addexclusion" "$log$out"

# The starter runs the script from anywhere and passes arguments on
out="$(cd / && SCRIPT="$C/homemac_easyinstall.command" easy --no-build)"
assert_contains "starter: exit 0" "rc=0" "$out"
assert_contains "starter: arguments" "(not built: --no-build)" "$out"

# --- host checks ----------------------------------------------------------
reset
echo Linux > "$S/os"
assert_contains "Linux: refused" "is for macOS" "$(easy)"
echo Darwin > "$S/os"
echo 0 > "$S/arm64"
out="$(easy)"
assert_contains "Intel: refused" "Intel processor" "$out"
assert_contains "Intel: exit 1" "rc=1" "$out"
echo 1 > "$S/arm64"
echo 0 > "$S/uid"
assert_contains "root: refused" "do not run this as root" "$(easy)"
echo 501 > "$S/uid"
assert_eq "refused: nothing changed" "" "$(cat "$S/log")$(find "$H" -maxdepth 1 -name '.*' -type f)"
mkdir -p "$H/Library/Mobile Documents" "$H/Documents" "$TMP/elsewhere"
cp -R "$C" "$H/Library/Mobile Documents/ccd2"
cp -R "$C" "$H/Documents/ccd2"
cp -R "$C" "$TMP/elsewhere/ccd2"
assert_contains "iCloud: refused" "in a cloud folder" \
    "$(SCRIPT="$H/Library/Mobile Documents/ccd2/lib/macos/easy-install.sh" easy)"
assert_contains "outside home: refused" "not below your home directory" \
    "$(SCRIPT="$TMP/elsewhere/ccd2/lib/macos/easy-install.sh" easy)"
with_podman
assert_contains "Documents: warned" "iCloud may sync this folder" \
    "$(SCRIPT="$H/Documents/ccd2/lib/macos/easy-install.sh" easy --no-build)"

# --- arguments ------------------------------------------------------------
assert_contains "--help" "Usage: bash lib/macos/easy-install.sh" "$(easy --help)"
assert_contains "unknown option" "unknown option '--bogus'" "$(easy --bogus)"
assert_contains "two packages" "only one site package" "$(easy home other)"
assert_contains "bad --podman-version" "expects X.Y.Z, got '6'" "$(easy --podman-version 6)"
assert_contains "--podman-version without value" "expects X.Y.Z, got ''" "$(easy --podman-version)"

# --- podman ---------------------------------------------------------------
reset
out="$(easy --podman-version v6.0.9 --no-build)"
assert_contains "--podman-version: used" "Downloading podman 6.0.9" "$out"
assert_not_contains "--podman-version: no list" "api.github.com" "$(cat "$S/log")"
assert_not_contains "--no-build: no image" "Profile claude-minimal:" "$out"

reset
echo '00  podman-installer-macos-arm64.pkg' > "$S/shasums"
out="$(easy)"
assert_contains "wrong checksum: refused" "checksum of the downloaded podman 6.2.0 is wrong" "$out"
assert_contains "wrong checksum: exit 1" "rc=1" "$out"
assert_not_contains "wrong checksum: not installed" "sudo" "$(cat "$S/log")"
echo '00  other.pkg' > "$S/shasums"
assert_contains "no checksum: refused" "none in shasums" "$(easy)"
rm "$S/shasums"
touch "$S/unsigned"
assert_contains "no signature: refused" "no valid signature" "$(easy)"
assert_not_contains "no signature: not installed" "sudo" "$(cat "$S/log")"
rm "$S/unsigned"
touch "$S/no-admin"
assert_contains "installer fails: hint" "Without administrator rights" "$(easy)"
rm "$S/no-admin"
touch "$S/offline"
assert_contains "offline: manual way" "Install podman-installer-macos-arm64.pkg yourself" "$(easy)"
rm "$S/offline"
assert_contains "after the failures: finishes" "rc=0" "$(easy)"

reset
with_podman
echo 4.2.9 > "$S/version"
assert_contains "podman 4.2: too old" "4.3 or newer is needed" "$(easy)"
echo 4.3.0 > "$S/version"
out="$(easy --no-build --podman-version 6.2.0)"
assert_contains "podman 4.3: kept" "rc=0" "$out"
assert_contains "podman 4.3: --podman-version not used" "--podman-version is not used" "$out"

# --- machine and backups --------------------------------------------------
reset
with_podman
echo stopped > "$S/machine"
mkdir -p "$(machine_dir)"
out="$(easy --no-build)"
log="$(cat "$S/log")"
assert_contains "existing machine: started" "podman machine start" "$log"
assert_not_contains "existing machine: not created" "machine init" "$log"
assert_not_contains "existing machine: not changed" "machine set" "$log"
assert_not_contains "existing machine: backup not changed" "tmutil addexclusion" "$log"
assert_contains "existing machine: command shown" "  tmutil addexclusion $(machine_dir)" "$out"
assert_not_contains "existing machine: --keep-in-backup, no hint" "addexclusion" "$(easy --no-build --keep-in-backup)"
echo false > "$S/rootless"
assert_contains "rootful machine: refused" "machine set --rootful=false" "$(easy --no-build)"
echo true > "$S/rootless"
touch "$S/run-fails"
assert_contains "test container fails" "cannot download or run a container" "$(easy --no-build)"

reset
with_podman
out="$(easy --no-build --keep-in-backup)"
assert_not_contains "--keep-in-backup: nothing excluded" "addexclusion" "$(cat "$S/log")"
assert_not_contains "--keep-in-backup: no backup note" "Backups:" "$out"

reset
with_podman
touch "$S/tmutil-fails"
out="$(easy --no-build)"
assert_contains "tmutil fails: warned" "cannot exclude $(machine_dir)" "$out"
assert_contains "tmutil fails: finishes" "rc=0" "$out"
assert_not_contains "tmutil fails: no false backup note" "is excluded from Time Machine" "$out"

# --- site packages --------------------------------------------------------
# package <name>: a filled-in site package next to lib/
package() {
    mkdir -p "$C/$1/site/firewall"
    printf '%s\n' '# e.g. https://llm.example.com' 'firewall=corp' 'profiles=claude-minimal web' \
        'env=ANTHROPIC_BASE_URL=https://llm.corp.invalid' > "$C/$1/site/site.conf"
    printf '%s\n' 'allow=github.com' 'allow-gateway=yes' > "$C/$1/site/firewall/corp.conf"
}
reset
with_podman
sed 's/^memory=.*/memory=6g/' "$C/lib/kits/web/kit.conf" > "$TMP/kit.conf" && cp "$TMP/kit.conf" "$C/lib/kits/web/kit.conf"
package ACME
out="$(easy ACME)"
assert_contains "package: exit 0" "rc=0" "$out"
assert_contains "package: first profile built" "Profile claude-minimal:" "$out"
assert_contains "package: second profile built" "Profile web:" "$out"
assert_contains "package: machine memory of the profiles" "machine init --memory 6144" "$(cat "$S/log")"
assert_contains "package: next steps, no --profile needed" "  ccd init ~/projects/myapp" "$out"
assert_contains "package: other profiles" "Other profiles (Python, web, ...): ccd profiles" "$out"

# Updates of site/. What Finder adds is no change
touch "$C/site/.DS_Store"
printf 'allow=pypi.org\n' >> "$C/ACME/site/firewall/corp.conf"
out="$(easy ACME --no-build)"
assert_contains "changed package, untouched site/: updated" "rc=0" "$out"
assert_contains "changed package: new content" "pypi.org" "$(cat "$C/site/firewall/corp.conf")"
printf '# mine\n' >> "$C/site/site.conf"
out="$(easy ACME --no-build)"
assert_contains "changed site/: refused" "was changed since the easy install copied it" "$out"
assert_contains "changed site/: exit 1" "rc=1" "$out"
assert_contains "changed site/: kept" "# mine" "$(cat "$C/site/site.conf")"
out="$(easy ACME --no-build --force)"
assert_contains "--force: exit 0" "rc=0" "$out"
assert_not_contains "--force: replaced" "# mine" "$(cat "$C/site/site.conf")"
assert_contains "other package: refused" "is a copy of the package 'ACME'" "$(easy home --no-build)"
rm "$C/site/.easy-install"
assert_contains "no record: refused" "was not copied there by the easy install" "$(easy home --no-build)"

# Refused packages; site/ is not touched
reset
with_podman
assert_contains "template: refused" "is a template" "$(easy company)"
assert_contains "missing: known ones listed" "Site packages: company home" "$(easy Nope)"
assert_contains "reserved name" "is a directory of ccd2 itself" "$(easy LIB)"
assert_contains "bad name" "got '../x'" "$(easy ../x)"
package home
assert_contains "ambiguous: refused" "is ambiguous" "$(easy home)"
rm -r "${C:?}/home"
package ACME
printf 'env=X=https://a.example.com\n' >> "$C/ACME/site/site.conf"
assert_contains "placeholder: line shown" "site.conf:5:env=X" "$(easy ACME)"
package ACME
printf 'bogus=1\n' >> "$C/ACME/site/site.conf"
out="$(easy ACME)"
assert_contains "unknown key: refused" "unknown key 'bogus'" "$out"
assert_contains "unknown key: exit 1" "rc=1" "$out"
package ACME
printf 'firewall=nope\n' >> "$C/ACME/site/site.conf"
assert_contains "unknown firewall profile" "firewall=nope names no profile" "$(easy ACME)"
package ACME
printf 'profiles=nope\n' >> "$C/ACME/site/site.conf"
assert_contains "unknown profile" "unknown profile 'nope'" "$(easy ACME)"
package ACME
printf 'firewall=corp\n' > "$C/ACME/site/site.conf"
assert_contains "gateway without URL" "no env=ANTHROPIC_BASE_URL" "$(easy ACME)"
printf 'firewall=corp\r\n' > "$C/ACME/site/site.conf"
assert_contains "CR: refused" "Windows line endings" "$(easy ACME)"
package ACME
rm "$C/ACME/site/firewall/corp.conf"
assert_contains "no firewall profiles" "has no firewall profiles" "$(easy ACME)"
assert_eq "refused: no site/" "no" "$([[ -e "$C/site" ]] && echo yes || echo no)"
printf "# x\r\n" >> "$C/lib/kits/git/kit.conf"
assert_contains "image file with CR: refused" "Windows line endings" "$(easy home --no-build)"

# --- company network ------------------------------------------------------
reset
package ACME
out="$(easy ACME --no-build)"
assert_contains "company: exit 0" "rc=0" "$out"
assert_contains "company: gateway checked" "The LLM gateway https://llm.corp.invalid answers." "$out"
assert_contains "company: the new machine imports the Mac's CAs" "machine init --memory 4096 --import-native-ca" "$(cat "$S/log")"
assert_eq "company: no login" "true" "$(jq .hasCompletedOnboarding "$H/.claude/.claude.json")"
assert_contains "company: token note" "ANTHROPIC_AUTH_TOKEN holds it" "$out"
echo '{"mine": 1}' > "$H/.claude/.claude.json"
: > "$S/log"
printf 'token-env=MY_TOKEN\n' >> "$C/ACME/site/site.conf"
out="$(easy ACME --no-build)"
assert_eq "company, again: .claude.json kept" '{"mine": 1}' "$(cat "$H/.claude/.claude.json")"
assert_contains "company, again: token-env= named" "MY_TOKEN holds it" "$out"
assert_not_contains "company, existing machine: not changed" "machine set" "$(cat "$S/log")"
assert_contains "company, existing machine: command shown" "podman machine set --import-native-ca" "$out"
touch "$S/no-gateway"
out="$(easy ACME --no-build)"
assert_contains "company: gateway does not answer, warned" "https://llm.corp.invalid does not answer" "$out"
assert_contains "company: gateway does not answer, goes on" "rc=0" "$out"
out="$(EXTRA_ENV=HTTPS_PROXY=http://p:1 easy ACME --no-build)"
assert_contains "company: proxy variable, warned" "set in this terminal: HTTPS_PROXY" "$out"
touch "$S/run-fails"
out="$(EXTRA_ENV=HTTPS_PROXY=http://p:1 easy ACME --no-build)"
assert_contains "company, test fails: certificate hint" "Certificate errors: the machine must trust" "$out"
assert_contains "company, test fails: proxy hint" "remove the proxy variables (HTTPS_PROXY)" "$out"

# podman before 6.0
reset
with_podman
touch "$S/no-import-ca"
package ACME
out="$(easy ACME --no-build)"
assert_contains "company, old podman: warned" "cannot import the Mac's CA certificates" "$out"
assert_not_contains "company, old podman: no such option" "--import-native-ca" "$(cat "$S/log")"
assert_not_contains "company, old podman, existing machine: no such command" "import-native-ca" "$(easy ACME --no-build)"

# podman through the proxy only
reset
package ACME
printf 'proxy=http://proxy.corp.invalid:8080\n' >> "$C/ACME/site/site.conf"
touch "$S/proxy-only"
out="$(easy ACME --no-build)"
assert_contains "company, proxy: podman installed" "Checksum and signature are ok" "$out"
assert_contains "company, proxy: with sign-on" "-x http://proxy.corp.invalid:8080 --proxy-negotiate -U : -o" "$(cat "$S/log")"

# CA certificates, from a real TLS server
PKI="$TMP/pki"
mkdir "$PKI"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$PKI/key" -out "$PKI/root.pem" -subj "/CN=Proxy Root" -days 30 2>/dev/null
openssl req -new -newkey rsa:2048 -nodes -keyout "$PKI/leaf.key" -out "$PKI/csr" -subj "/CN=localhost" 2>/dev/null
openssl x509 -req -in "$PKI/csr" -CA "$PKI/root.pem" -CAkey "$PKI/key" -set_serial 1 -days 30 -out "$PKI/leaf.pem" 2>/dev/null
for ((i = 0; i < 20; i++)); do
    port=$((20000 + RANDOM % 20000))
    openssl s_server -accept "$port" -cert "$PKI/leaf.pem" -key "$PKI/leaf.key" -quiet < /dev/null > /dev/null 2>&1 &
    server=$!
    sleep 0.3
    ! kill -0 "$server" 2>/dev/null || break
done
trap 'kill "$server" 2>/dev/null; rm -rf "$TMP"' EXIT
reset
with_podman
package ACME
printf 'ca-host=localhost:%s\n' "$port" >> "$C/ACME/site/site.conf"
out="$(easy ACME --no-build)"
assert_contains "company, CA not trusted: warned" "this computer does not trust its TLS chain" "$out"
assert_contains "company, CA not trusted: goes on" "rc=0" "$out"
assert_contains "company, no npm registry: said at the end" "Not everything could be downloaded in advance" "$out"
assert_contains "company, CA not trusted: said at the end" "certificates of localhost:$port were not saved" "$out"
cp "$PKI/root.pem" "$S/system.pem"
pkg=claude-code-linux-arm64
printf '{"dist":{"tarball":"https://registry.npmjs.org/@anthropic-ai/%s/-/%s-2.1.9.tgz","integrity":"sha512-%s"}}' \
    "$pkg" "$pkg" "$(echo claude | openssl dgst -sha512 -binary | openssl base64 -A)" > "$S/npm.json"
out="$(easy ACME --no-build)"
assert_contains "company, CA: exit 0" "rc=0" "$out"
assert_eq "company, CA: saved" "$(openssl x509 -in "$PKI/root.pem")" "$(sed '/^$/d' "$H/.cache/ccd2/ca/extra-ca.pem")"
assert_not_contains "company, CA: no warning" "were not saved" "$out"
assert_eq "company: Claude Code downloaded" "claude" "$(cat "$H/.cache/ccd2/claude-code/$pkg-2.1.9.tgz")"
assert_not_contains "company: no failed download" "Not everything" "$out"
assert_contains "company, CA: used by the builds" ":/opt/ccd2/cache/ca:ro" "$(touch "$S/no-images"; easy ACME > /dev/null; cat "$S/log")"

# --- PATH -----------------------------------------------------------------
reset
with_podman
printf 'alias a=b\n' > "$H/dotfile"
ln -s dotfile "$H/.zshrc"
easy --no-build > /dev/null
mv "$C" "$H/new place"
C="$H/new place"
assert_contains "moved: exit 0" "rc=0" "$(easy --no-build)"
assert_contains "moved: other lines kept" "alias a=b" "$(cat "$H/.zshrc")"
assert_eq "moved: one block" "1" "$(grep -c '^export PATH=' "$H/.zshrc")"
assert_eq "moved: symlink kept" "yes" "$([[ -L "$H/.zshrc" ]] && echo yes)"
# shellcheck disable=SC2016  # expanded by the inner bash
assert_eq "moved: the line works, with a space in the path" "$C/bin/ccd" \
    "$(HOME="$H" bash -c 'source "$HOME/.zshrc"; command -v ccd')"
sed '$d' "$H/.zshrc" > "$TMP/zshrc" && cat "$TMP/zshrc" > "$H/.zshrc"
printf 'alias c=d\n' >> "$H/.zshrc"
assert_contains "incomplete block: refused" "incomplete ccd2 PATH block" "$(easy --no-build)"
assert_contains "incomplete block: file kept" "alias c=d" "$(cat "$H/.zshrc")"

reset
with_podman
assert_contains "ccd on PATH: nothing to do" "on your PATH already" "$(EXTRA_PATH="$C/bin" easy --no-build)"
assert_eq "ccd on PATH: no .zshrc" "no" "$([[ -e "$H/.zshrc" ]] && echo yes || echo no)"
touch "$H/.profile"
LOGIN_SHELL=/bin/bash easy --no-build > /dev/null
assert_contains "bash: existing .profile used" "ccd2/bin" "$(cat "$H/.profile")"
assert_eq "bash: no .bash_profile hides it" "no" "$([[ -e "$H/.bash_profile" ]] && echo yes || echo no)"
assert_contains "other shell: warned" "neither zsh nor bash" "$(LOGIN_SHELL=/usr/bin/fish easy --no-build)"

# --- status line ----------------------------------------------------------
ENTRY='"command": "bash ~/.claude/statusline.sh"'
SETTINGS='{"model": "opus", "env": {"TOKEN": "gehe\u00efm \u2713 é"}, "big": [1, 2]}'
backups() { find "$H/.claude" -name 'settings.json.bak-*'; }
# with_claude [<settings.json>]: a new home with podman and a ~/.claude
with_claude() {
    reset
    with_podman
    mkdir "$H/.claude"
    if [[ $# -gt 0 ]]; then
        printf '%s' "$1" > "$H/.claude/settings.json"
    fi
}
entry_command() { jq -r '.statusLine | "\(.type) \(.command)"' "$H/.claude/settings.json"; }

reset
with_podman
out="$(easy --no-build)"
assert_contains "status line, new Mac: added" "Added the status line to $H/.claude/settings.json" "$out"
assert_eq "status line, new Mac: entry" "command bash ~/.claude/statusline.sh" "$(entry_command)"
assert_eq "status line, new Mac: script" "" "$(diff "$SRC_DIR/lib/claude/statusline.sh" "$H/.claude/statusline.sh")"
assert_eq "status line, new Mac: the entry's command runs" "Opus" \
    "$(echo '{"model":{"display_name":"Opus"}}' | HOME="$H" bash -c "$(jq -r .statusLine.command "$H/.claude/settings.json")" \
        | sed $'s/\033\\[[0-9;]*m//g' | cut -d' ' -f1)"
before="$(cat "$H/.claude/settings.json")"
assert_contains "status line, again: nothing to do" "settings.json has a status line" "$(easy --no-build)"
assert_eq "status line, again: unchanged" "$before" "$(cat "$H/.claude/settings.json")$(backups)"

with_claude "$SETTINGS"
chmod 600 "$H/.claude/settings.json"
mv "$H/.claude/settings.json" "$H/dotfile"
ln -s ../dotfile "$H/.claude/settings.json"
assert_contains "status line, other settings: added" "Added the status line" "$(easy --no-build)"
assert_eq "status line, other settings: entry" "command bash ~/.claude/statusline.sh" "$(entry_command)"
assert_eq "status line, other settings: kept" "$(jq -S . <<< "$SETTINGS")" "$(jq -S 'del(.statusLine)' "$H/dotfile")"
assert_eq "status line, other settings: symlink kept" "yes" "$([[ -L "$H/.claude/settings.json" ]] && echo yes)"
assert_eq "status line, other settings: mode kept" "-rw-------" "$(find "$H/dotfile" -exec ls -l {} + | cut -c1-10)"
assert_eq "status line, other settings: backup" "$SETTINGS" "$(cat "$(backups)")"

with_claude $' \n'
easy --no-build > /dev/null
assert_eq "status line, blank settings: entry" "command bash ~/.claude/statusline.sh" "$(entry_command)"

own='{"statusLine": {"type": "command", "command": "mine"}}'
with_claude "$own"
assert_contains "status line, own entry: exit 0" "rc=0" "$(easy --no-build)"
assert_eq "status line, own entry: unchanged, no script" "$own" \
    "$(cat "$H/.claude/settings.json")$(find "$H/.claude" -name 'statusline.sh')$(backups)"

for s in "$SETTINGS" ""; do
    with_claude "$s"
    echo mine > "$H/.claude/statusline.sh"
    out="$(easy --no-build)"
    assert_contains "status line, only the script: says how" "$ENTRY" "$out"
    assert_eq "status line, only the script: unchanged" "$s|mine" \
        "$(cat "$H/.claude/settings.json")|$(cat "$H/.claude/statusline.sh")$(backups)"
done

for s in '{"a": 1,}' '[1]' 'null'; do
    with_claude "$s"
    out="$(easy --no-build)"
    assert_contains "status line, settings '$s': warned" "Warning: no status line added" "$out"
    assert_contains "status line, settings '$s': says how" "$ENTRY" "$out"
    assert_contains "status line, settings '$s': goes on" "rc=0" "$out"
    assert_eq "status line, settings '$s': unchanged, no script" "$s" \
        "$(cat "$H/.claude/settings.json")$(find "$H/.claude" -name 'statusline.sh')$(backups)"
done

with_claude "$SETTINGS"
touch "$S/osascript-fails"
out="$(easy --no-build)"
assert_contains "status line, osascript fails: warned" "Warning: no status line added" "$out"
assert_contains "status line, osascript fails: goes on" "rc=0" "$out"
assert_eq "status line, osascript fails: unchanged" "$SETTINGS" "$(cat "$H/.claude/settings.json")"

with_claude "$SETTINGS"
chmod 400 "$H/.claude/settings.json"
out="$(easy --no-build)"
assert_contains "status line, read-only settings: warned" "cannot write $H/.claude/settings.json" "$out"
assert_contains "status line, read-only settings: goes on" "rc=0" "$out"
assert_eq "status line, read-only settings: unchanged, no script" "$SETTINGS" \
    "$(cat "$H/.claude/settings.json")$(find "$H/.claude" -name 'statusline.sh')"

echo "bash tested: $("$TEST_BASH" --version | head -n 1)"
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
