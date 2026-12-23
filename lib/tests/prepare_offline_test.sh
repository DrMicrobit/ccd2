#!/usr/bin/env bash
#
# Tests for lib/prepare-offline.sh. Plain bash, runs on Linux and macOS: runs a
# copy of ccd2 as a Linux and as a macOS host (stubs for uname and security).
# The CA step talks to a real TLS server (openssl s_server) with a throwaway CA.
#
# Run: bash lib/tests/prepare_offline_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x lib/prepare-offline.sh lib/tests/prepare_offline_test.sh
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

TMP="$(mktemp -d)"
TMP="$(cd "$TMP" && pwd -P)"
servers=()
# shellcheck disable=SC2317  # called by the trap
cleanup() {
    if [[ ${#servers[@]} -gt 0 ]]; then
        kill "${servers[@]}" 2>/dev/null
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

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
# A copy of ccd2, stubs
# ---------------------------------------------------------------------------
C="$TMP/ccd2"
S="$TMP/state"
STUBS="$TMP/stubs"
H="$TMP/home"
mkdir -p "$C/lib" "$C/site" "$S" "$STUBS" "$H"
cp -R "$SRC_DIR/bin" "$C/"
cp -R "$SRC_DIR"/lib/{contract,cores,kits,profiles,prepare-offline.sh} "$C/lib/"

# stub <name>: writes a stub from stdin
stub() {
    { printf '#!%s\n' "$(command -v bash)"; cat; } > "$STUBS/$1"
    chmod 755 "$STUBS/$1"
}
stub uname <<'STUB'
if [[ "${1:-}" == -m ]]; then cat "$S/arch"; else cat "$S/os"; fi
STUB
# The trust store of a Mac is $S/system.pem, verify-cert is done by openssl
stub security <<'STUB'
case "$1" in
    find-certificate) [[ $# -lt 4 || "$4" != *SystemRoot* ]] || cat "$S/system.pem" ;;
    verify-cert)
        shift
        leaf=""; name=""; policy=""; : > "$S/untrusted.pem"
        while [[ $# -gt 0 ]]; do
            case "$1" in
                -c) if [[ -z "$leaf" ]]; then leaf="$2"; else cat "$2" >> "$S/untrusted.pem"; fi; shift ;;
                -n) name="$2"; shift ;;
                -p) policy="$2"; shift ;;
                -L) ;;
                *) echo "bad option $1"; exit 2 ;;
            esac
            shift
        done
        [[ "$policy" == ssl ]] || { echo "policy $policy"; exit 2; }
        openssl verify -CAfile "$S/system.pem" -untrusted "$S/untrusted.pem" -verify_hostname "$name" "$leaf" ;;
esac
STUB
# Serves the files of $S/web/<url without https://>; with $S/proxy-only, only
# through a proxy
stub curl <<'STUB'
echo "curl $*" >> "$S/log"
out="-"; url=""; proxy=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -x) proxy="$2"; shift ;;
        https://*) url="$1" ;;
    esac
    shift
done
[[ ! -e "$S/proxy-only" || -n "$proxy" ]] || exit 6
[[ -f "$S/web/${url#https://}" ]] || { echo partial > "${out/#-//dev/null}"; exit 22; }
if [[ "$out" == - ]]; then cat "$S/web/${url#https://}"; else cp "$S/web/${url#https://}" "$out"; fi
STUB
stub podman <<'STUB'
echo "podman $*" >> "$S/log"
case "$1" in
    info) [[ ! -e "$S/no-podman" ]] || exit 125; [[ "$*" != *Arch* ]] || cat "$S/podman-arch" ;;
    pull) [[ "$2" != *"$(cat "$S/no-pull" 2>/dev/null || echo none)"* ]] ;;
    save) [[ ! -e "$3" ]] || exit 125; echo "$4" > "$3" ;;
    load) [[ ! -e "$S/no-load" ]] || exit 125; echo "Loaded image: docker.io/library/x:1" ;;
    image) cat "$S/image-arch" ;;
esac
STUB
stub sysctl <<'STUB'
echo 1
STUB
echo amd64 > "$S/podman-arch"
echo arm64 > "$S/image-arch"
echo Linux > "$S/os"
echo x86_64 > "$S/arch"

# The script's own temporary directory: must be empty at the end
mkdir "$TMP/tmp"

# prepare [args]: runs the script; prints its output and rc=<status>
prepare() {
    local rc=0 out
    out="$(env -u CCD2_CACHE HOME="$H" S="$S" PATH="$STUBS:$PATH" TMPDIR="$TMP/tmp" \
        "$TEST_BASH" "$TMP/run.sh" "$C/lib/prepare-offline.sh" ${1+"$@"} < /dev/null 2>&1)" || rc=$?
    printf '%s\nrc=%s\n' "$out" "$rc"
}
# The script with the system CAs of a Linux host in a fixture
cat > "$TMP/run.sh" <<'EOF'
script="$1"
shift
source "$script"
LINUX_CA_BUNDLES="$S/none.pem $S/system.pem"
prepare_main ${1+"$@"}
exit
EOF

ca_step() { prepare --no-claude --no-kits --no-pull ${1+"$@"}; }

# ---------------------------------------------------------------------------
# CA certificates
# ---------------------------------------------------------------------------
P="$TMP/pki"
mkdir "$P"
# ca <name> <subject> [<issuer>]: a CA certificate, self-signed without issuer
# leaf <name> <issuer> <host>: a server certificate
key() { openssl ecparam -name prime256v1 -genkey -noout -out "$P/$1.key" 2>/dev/null; }
sign() {
    openssl req -new -key "$P/$1.key" -subj "$2" -out "$P/$1.csr" 2>/dev/null
    openssl x509 -req -in "$P/$1.csr" -CA "$P/$3.pem" -CAkey "$P/$3.key" -set_serial "$((RANDOM + 1))" \
        -days 30 -extfile "$P/ext" -out "$P/$1.pem" 2>/dev/null
}
ca() {
    key "$1"
    printf 'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign\n' > "$P/ext"
    if [[ $# -gt 2 ]]; then
        sign "$1" "$2" "$3"
    else
        openssl req -new -key "$P/$1.key" -subj "$2" -out "$P/$1.csr" 2>/dev/null
        openssl x509 -req -in "$P/$1.csr" -signkey "$P/$1.key" -days 30 -extfile "$P/ext" -out "$P/$1.pem" 2>/dev/null
    fi
}
leaf() {
    key "$1"
    printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n' "$3" > "$P/ext"
    sign "$1" "/CN=$3" "$2"
}
ca public "/O=Public/CN=Public Root"
ca root "/O=Corp/CN=Proxy Root"
# The name of the real root, but another key
ca fakeroot "/O=Corp/CN=Proxy Root"
ca int "/O=Corp/CN=Proxy Issuing" root
leaf good int localhost
leaf other int other.invalid
leaf direct root localhost

# serve <leaf> [<chain file>]: starts a TLS server, sets port
serve() {
    local i chain=()
    [[ $# -lt 2 ]] || chain=(-cert_chain "$2")
    for ((i = 0; i < 20; i++)); do
        port=$((20000 + RANDOM % 20000))
        openssl s_server -accept "$port" -cert "$P/$1.pem" -key "$P/$1.key" ${chain[@]+"${chain[@]}"} -quiet \
            < /dev/null > /dev/null 2>&1 &
        servers+=("$!")
        sleep 0.3
        if kill -0 "$!" 2>/dev/null; then
            return 0
        fi
    done
    echo "cannot start openssl s_server" >&2
    exit 1
}
if ! openssl s_server -help 2>&1 | grep -q -e -cert_chain; then
    echo "skipped: all tests, this openssl cannot serve a chain ($(openssl version))"
    exit 0
fi
serve good "$P/int.pem"
good=$port
serve other "$P/int.pem"
other=$port
serve direct
direct=$port

names() { (cd "$1" && for f in *.crt; do openssl x509 -noout -subject -nameopt RFC2253 -in "$f"; done) | sed 's/^subject= *//' | tr '\n' ' '; }
certs() { grep -c -e '-----BEGIN CERTIFICATE-----' "$1"; }

for os in Linux Darwin; do
    echo "$os" > "$S/os"
    # The impostor comes first: the root is found by signature, not only by name
    cat "$P/public.pem" "$P/fakeroot.pem" "$P/root.pem" > "$S/system.pem"
    K="$TMP/cache-$os"
    out="$(ca_step --cache "$K" --ca-host "localhost:$good")"
    assert_contains "$os: exit 0" "rc=0" "$out"
    assert_eq "$os: CAs without the server's certificate, root added" \
        "CN=Proxy Issuing,O=Corp CN=Proxy Root,O=Corp " "$(names "$K/ca")"
    assert_eq "$os: the right root" "" "$(diff <(openssl x509 -in "$P/root.pem") "$K/ca/localhost-2.crt")"
    assert_eq "$os: extra-ca.pem has both" "2" "$(certs "$K/ca/extra-ca.pem")"
    assert_eq "$os: the bundle is enough to trust the server" "$P/good.pem: OK" \
        "$(openssl verify -CAfile "$K/ca/extra-ca.pem" "$P/good.pem" 2>&1)"
    assert_contains "$os: fingerprint shown" \
        "$(openssl x509 -noout -fingerprint -sha256 -in "$P/root.pem" | cut -d= -f2)" "$out"

    # Refused: nothing changes
    before="$(cat "$K"/ca/*)"
    out="$(ca_step --cache "$K" --ca-host "localhost:$other")"
    assert_contains "$os: certificate of another host, exit 1" "rc=1" "$out"
    assert_contains "$os: certificate of another host, refused" "does not trust its TLS chain" "$out"
    cat "$P/public.pem" "$P/fakeroot.pem" > "$S/system.pem"
    out="$(ca_step --cache "$K" --ca-host "localhost:$good")"
    assert_contains "$os: untrusted CA, exit 1" "rc=1" "$out"
    assert_contains "$os: untrusted CA, refused" "does not trust its TLS chain" "$out"
    assert_contains "$os: untrusted CA, issuer named" "Presented by: CN=Proxy Issuing,O=Corp" "$out"
    assert_eq "$os: refused, old files kept" "$before" "$(cat "$K"/ca/*)"
    out="$(ca_step --cache "$K-new" --ca-host "localhost:$good")"
    assert_eq "$os: refused, nothing saved" "" "$(ls -A "$K-new/ca")"
done

echo Linux > "$S/os"
cat "$P/public.pem" "$P/root.pem" > "$S/system.pem"
out="$(ca_step --cache "$TMP/c1" --ca-host localhost:1)"
assert_contains "no server: exit 1" "rc=1" "$out"
assert_contains "no server: message" "no TLS connection to it" "$out"
assert_contains "bad host: refused" "ca-host expects <host> or <host>:<port>, got '-x'" "$(ca_step --cache "$TMP/c1" --ca-host -x)"
assert_contains "bad port: refused" "got 'a:b'" "$(ca_step --cache "$TMP/c1" --ca-host a:b)"
if [[ "$(id -u)" -ne 0 ]]; then
    mkdir -p "$TMP/c4/ca"
    chmod 555 "$TMP/c4/ca"
    out="$(ca_step --cache "$TMP/c4" --ca-host "localhost:$good")"
    chmod 755 "$TMP/c4/ca"
    assert_contains "read-only ca/: exit 1" "rc=1" "$out"
    assert_contains "read-only ca/: message" "cannot write '$TMP/c4/ca/localhost-1.crt'" "$out"
else
    echo "skipped: read-only ca/ (root can write there)"
fi

# A shorter chain replaces the longer one of the same host; other files stay
cp -R "$TMP/cache-Linux" "$TMP/c2"
{ openssl x509 -in "$P/public.pem" | sed $'s/$/\r/'; } > "$TMP/c2/ca/mine.crt"
out="$(ca_step --cache "$TMP/c2" --ca-host "localhost:$direct")"
assert_eq "new chain: old files of the host gone, others kept" \
    "CN=Proxy Root,O=Corp CN=Public Root,O=Public " "$(names "$TMP/c2/ca")"
assert_contains "new chain: bundle of all .crt" "ca/extra-ca.pem: 2 certificate file(s)" "$out"
assert_eq "new chain: no CR in the bundle" "0" "$(grep -c $'\r' "$TMP/c2/ca/extra-ca.pem")"
echo rubbish > "$TMP/c2/ca/bad.crt"
assert_contains "a .crt without PEM: left out" "bad.crt is no PEM certificate" "$(ca_step --cache "$TMP/c2")"
assert_eq "a .crt without PEM: others still there" "2" "$(certs "$TMP/c2/ca/extra-ca.pem")"

# An extra-ca.pem made by hand
mkdir -p "$TMP/c3/ca"
cp "$P/public.pem" "$TMP/c3/ca/extra-ca.pem"
out="$(ca_step --cache "$TMP/c3" --ca-host "localhost:$good")"
assert_contains "own extra-ca.pem: kept, says so" "was not made by this script" "$out"
assert_contains "own extra-ca.pem: no failure" "rc=0" "$out"
ca_step --cache "$TMP/c3" > /dev/null
assert_eq "own extra-ca.pem: unchanged" "" "$(diff "$P/public.pem" "$TMP/c3/ca/extra-ca.pem")"

# Site settings, default cache
printf 'ca-host=localhost:%s\n' "$direct" > "$C/site/site.conf"
out="$(ca_step)"
assert_contains "ca-host= of the site: used" "localhost-1.crt: CN=Proxy Root,O=Corp" "$out"
assert_eq "default cache" "yes" "$([[ -f "$H/.cache/ccd2/ca/extra-ca.pem" ]] && echo yes)"
rm "$C/site/site.conf"

# ---------------------------------------------------------------------------
# Claude Code
# ---------------------------------------------------------------------------
WEB="$S/web"
sha512() { openssl dgst -sha512 -binary "$1" | openssl base64 -A; }
sha256() { openssl dgst -sha256 -r "$1" | cut -d' ' -f1; }
# release <arch> <version> [<name in the registry>]: a release on the registry
release() {
    local dir="$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-$1" tgz="claude-code-linux-$1-$2.tgz"
    mkdir -p "$dir/-"
    echo "release $1 $2" > "$dir/-/$tgz"
    printf '{"os":["linux"],"dist":{"shasum":"00","tarball":"https://registry.npmjs.org/@anthropic-ai/claude-code-linux-%s/-/%s","fileCount":4,"integrity":"sha512-%s","signatures":[{"sig":"x"}]},"_integrity":"sha512-other==","version":"%s"}' \
        "$1" "$tgz" "$(sha512 "$dir/-/$tgz")" "$2" > "$dir/${3:-$2}"
}
claude_step() { prepare --cache "$K" --no-ca --no-kits --no-pull ${1+"$@"}; }
files() { (cd "$1" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' '); }
K="$TMP/k1"
release x64 2.1.9 latest
out="$(claude_step)"
assert_contains "claude: exit 0" "rc=0" "$out"
assert_eq "claude: named as the start hook expects" "claude-code/claude-code-linux-x64-2.1.9.tgz " "$(files "$K")"
: > "$S/log"
assert_contains "claude, again: kept" "already there and verified: claude-code-linux-x64-2.1.9.tgz" "$(claude_step)"
assert_not_contains "claude, again: no download" ".tgz" "$(cat "$S/log")"
echo broken > "$K/claude-code/claude-code-linux-x64-2.1.9.tgz"
assert_contains "claude, damaged file: downloaded again" "downloaded and verified" "$(claude_step)"
# Kept: the newest two, as numbers; other architectures are not touched
touch "$K/claude-code/claude-code-linux-arm64-1.0.0.tgz" "$K/claude-code/claude-code-linux-x64-2.0.100.tgz"
release x64 2.1.10 latest
out="$(claude_step)"
assert_eq "claude: newest two kept" \
    "claude-code/claude-code-linux-arm64-1.0.0.tgz claude-code/claude-code-linux-x64-2.1.10.tgz claude-code/claude-code-linux-x64-2.1.9.tgz " \
    "$(files "$K")"
assert_contains "claude: removed one named" "removed old claude-code-linux-x64-2.0.100.tgz" "$out"

K="$TMP/k2"
release arm64 2.1.10 latest
echo arm64 > "$S/podman-arch"
claude_step > /dev/null
assert_eq "claude: architecture of podman" "claude-code/claude-code-linux-arm64-2.1.10.tgz " "$(files "$K")"
release arm64 2.1.8
claude_step --claude-version 2.1.8 > /dev/null
assert_contains "claude: --claude-version" "arm64-2.1.8.tgz" "$(files "$K")"
touch "$S/no-podman"
K="$TMP/k3"
claude_step > /dev/null
assert_contains "claude: without podman, the computer's" "linux-x64-2.1.10" "$(files "$K")"
echo Darwin > "$S/os"
K="$TMP/k4"
claude_step > /dev/null
assert_contains "claude: Mac under Rosetta" "linux-arm64-2.1.10" "$(files "$K")"
echo Linux > "$S/os"
rm "$S/no-podman"

# Failures leave nothing behind
K="$TMP/k5"
echo tampered > "$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64/-/claude-code-linux-arm64-2.1.10.tgz"
out="$(claude_step)"
assert_contains "claude, wrong checksum: exit 1" "rc=1" "$out"
assert_contains "claude, wrong checksum: message" "checksum of the downloaded Claude Code 2.1.10 is wrong" "$out"
assert_eq "claude, wrong checksum: no file" "" "$(files "$K")"
rm "$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64/-/claude-code-linux-arm64-2.1.10.tgz"
assert_contains "claude, download fails: exit 1" "rc=1" "$(claude_step)"
assert_eq "claude, download fails: no partial file" "" "$(files "$K")"
echo '<html>Blocked by policy</html>' > "$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64/latest"
assert_contains "claude, a proxy's block page: refused" "cannot read the answer of the npm registry" "$(claude_step)"
sed 's|arm64-2.1.8.tgz|arm64-../../x.tgz|' "$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64/2.1.8" \
    > "$WEB/registry.npmjs.org/@anthropic-ai/claude-code-linux-arm64/latest"
assert_contains "claude, a path as version: refused" "cannot read the answer of the npm registry" "$(claude_step)"

# The proxy, with the sign-on of the computer
release arm64 2.1.10 latest
touch "$S/proxy-only"
out="$(claude_step)"
assert_contains "no proxy known: exit 1" "rc=1" "$out"
: > "$S/log"
out="$(claude_step --proxy http://p:8080)"
assert_contains "--proxy: used after a direct try" "trying the proxy http://p:8080" "$out"
assert_contains "--proxy: downloaded" "rc=0" "$out"
assert_contains "--proxy: sign-on" "-x http://p:8080 --proxy-negotiate -U : -o" "$(cat "$S/log")"
printf 'proxy=http://site:1\n' > "$C/site/site.conf"
assert_contains "proxy= of the site: used" "trying the proxy http://site:1" "$(claude_step)"
rm "$C/site/site.conf" "$S/proxy-only"

# ---------------------------------------------------------------------------
# Kit downloads
# ---------------------------------------------------------------------------
kit_step() { prepare --cache "$K" --no-ca --no-claude --no-pull ${1+"$@"}; }
mkdir -p "$WEB/dl"
for f in tool-amd64 tool-arm64 module; do echo "$f" > "$WEB/dl/$f"; done
# downloads [<name to break>]: the powershell kit's list
downloads() {
    local f
    printf '# comment\n\n'
    for f in "tool amd64 tool-amd64" "tool arm64 tool-arm64" "Module all module"; do
        printf 'download=%s %s https://dl/%s\n' "$f" "$(sha256 "$WEB/dl/${f##* }")" "${f##* }"
    done
}
downloads > "$C/lib/kits/powershell/downloads.conf"
K="$TMP/k6"
out="$(kit_step --profiles psdev)"
assert_contains "kits: exit 0" "rc=0" "$out"
assert_eq "kits: this architecture and all" "kits/powershell/module kits/powershell/tool-arm64 " "$(files "$K")"
kit_step --profiles "psdev python" --arch x64 > /dev/null
assert_eq "kits: --arch, the other one is still listed" \
    "kits/powershell/module kits/powershell/tool-amd64 kits/powershell/tool-arm64 " "$(files "$K")"
touch "$K/kits/powershell/tool-old"
: > "$S/log"
assert_contains "kits: unlisted file removed" "removed old tool-old" "$(kit_step --profiles psdev)"
assert_not_contains "kits, again: no download" "curl" "$(cat "$S/log")"
echo other > "$WEB/dl/module"
rm "$K/kits/powershell/module"
out="$(kit_step --profiles psdev)"
assert_contains "kits, wrong checksum: exit 1" "rc=1" "$out"
assert_contains "kits, wrong checksum: named" "module: the checksum is not that of" "$out"
rm "$WEB/dl/module"
assert_contains "kits, download fails: exit 1" "rc=1" "$(kit_step --profiles psdev)"
assert_eq "kits, failures: nothing left behind" "kits/powershell/tool-amd64 kits/powershell/tool-arm64 " "$(files "$K")"
assert_contains "kits: a profile without any" "none of the profiles (python)" "$(kit_step --profiles python)"
printf 'profiles=psdev\n' > "$C/site/site.conf"
assert_contains "kits: profiles= of the site" "Kit powershell:" "$(kit_step)"
rm "$C/site/site.conf"
assert_contains "kits: unknown profile" "unknown profile 'nope'" "$(kit_step --profiles nope)"
printf 'download=x all ../../evil %s https://dl/x\n' "$(sha256 "$WEB/dl/tool-amd64")" > "$C/lib/kits/powershell/downloads.conf"
assert_contains "kits: a path as file name refused" "expected download=<name>" "$(kit_step --profiles psdev)"
# The real list can be read
cp "$SRC_DIR/lib/kits/powershell/downloads.conf" "$C/lib/kits/powershell/"
assert_eq "kits: every real entry is tried" "3" "$(kit_step --profiles psdev | grep -c '^Warning: the download of')"

# ---------------------------------------------------------------------------
# Base images, import
# ---------------------------------------------------------------------------
image_step() { prepare --cache "$K" --no-ca --no-claude --no-kits ${1+"$@"}; }
K="$TMP/k7"
: > "$S/log"
out="$(image_step --profiles "bach-current python claude-minimal" --save-images)"
assert_contains "images: exit 0" "rc=0" "$out"
assert_eq "images: each pulled once" "podman pull docker.io/library/node:24-trixie podman pull docker.io/library/debian:trixie-slim " \
    "$(grep pull "$S/log" | tr '\n' ' ')"
assert_eq "images: saved, named as on Windows" \
    "images/docker.io_library_debian_trixie-slim.tar images/docker.io_library_node_24-trixie.tar " "$(files "$K")"
assert_contains "images, again: archive replaced" "rc=0" "$(image_step --save-images)"
: > "$S/log"
image_step --no-pull > /dev/null
assert_not_contains "images: --no-pull" "pull" "$(cat "$S/log")"
echo node > "$S/no-pull"
out="$(image_step --profiles "python minimal")"
assert_contains "images, pull fails: exit 1" "rc=1" "$out"
assert_contains "images, pull fails: goes on" "podman pull docker.io/library/debian:trixie-slim" "$out"
rm "$S/no-pull"

mkdir -p "$K/claude-code" "$K/kits/powershell" "$K/ca"
echo c > "$K/claude-code/claude-code-linux-arm64-9.9.9.tgz"
echo p > "$K/kits/powershell/tool"
cp "$P/root.pem" "$K/ca/proxy-1.crt"
cp "$P/root.pem" "$K/ca/extra-ca.pem"
SRC="$K"
K="$TMP/k8"
: > "$S/log"
out="$(prepare --cache "$K" --import "$SRC")"
assert_contains "import: exit 0" "rc=0" "$out"
assert_eq "import: files" "ca/extra-ca.pem ca/proxy-1.crt claude-code/claude-code-linux-arm64-9.9.9.tgz kits/powershell/tool " "$(files "$K")"
assert_eq "import: images loaded, nothing else done" "2 0" "$(grep -c 'podman load' "$S/log") $(grep -c 'curl\|pull' "$S/log")"
echo amd64 > "$S/image-arch"
out="$(prepare --cache "$K" --import "$SRC")"
assert_contains "import, images of another architecture: exit 1" "rc=1" "$out"
assert_contains "import, images of another architecture: named" "docker.io/library/x:1 is for amd64, but podman runs on arm64" "$out"
touch "$S/no-load"
assert_contains "import, load fails: exit 1" "rc=1" "$(prepare --cache "$K" --import "$SRC")"
rm "$S/no-load"
assert_contains "import: no directory" "is not a directory" "$(prepare --cache "$K" --import "$TMP/nope")"
assert_contains "import: itself refused" "is this computer's cache itself" "$(prepare --cache "$K" --import "$K")"
# An extra-ca.pem without .crt: copied only where there is none
rm "$SRC/ca/proxy-1.crt" "$SRC"/images/*
prepare --cache "$TMP/k9" --import "$SRC" > /dev/null
assert_eq "import: own extra-ca.pem copied" "" "$(diff "$SRC/ca/extra-ca.pem" "$TMP/k9/ca/extra-ca.pem")"
cp "$P/public.pem" "$K/ca/extra-ca.pem"
assert_contains "import: existing one kept" "was not copied" "$(prepare --cache "$K" --import "$SRC")"
assert_eq "import: existing one unchanged" "" "$(diff "$P/public.pem" "$K/ca/extra-ca.pem")"

# --- arguments ------------------------------------------------------------
assert_contains "bad --arch" "--arch expects x64 or arm64, got 'riscv'" "$(prepare --arch riscv)"
assert_contains "bad --claude-version" "expects X.Y.Z, got 'latest/../x'" "$(prepare --claude-version latest/../x)"
assert_contains "--help" "Usage: bash lib/prepare-offline.sh" "$(prepare --help)"
assert_contains "unknown option" "unknown option '--bogus'" "$(prepare --bogus)"

assert_eq "no temporary files left" "" "$(ls -A "$TMP/tmp")"

echo "bash tested: $("$TEST_BASH" --version | head -n 1)"
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
