#!/usr/bin/env bash
#
# Tests for lib/make-dist.sh. Plain bash: packs a throwaway git repository made
# of a few stand-in files, the real .gitattributes and a copy of make-dist.sh,
# and looks into the zips with unzip.
#
# Run: bash lib/tests/make-dist_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x lib/make-dist.sh lib/tests/make-dist_test.sh
#

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$(cd "$TESTS_DIR/../.." && pwd)"

if ! command -v unzip > /dev/null; then
    echo "skipped: make-dist tests (no unzip)"
    exit 0
fi

TMP="$(mktemp -d)"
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

R="$TMP/repo"
OUT="$TMP/out"
mkdir -p "$OUT"

# git with a fixed identity and without the user's config
gt() {
    HOME="$TMP" GIT_CONFIG_NOSYSTEM=1 git -C "$R" -c user.name=test -c user.email=test@invalid \
        -c init.defaultBranch=main -c core.autocrlf=false ${1+"$@"}
}

# dist [args]: runs the repo's make-dist.sh from $OUT; prints its output and rc=<status>
dist() {
    local rc=0 out
    out="$(cd "$OUT" && HOME="$TMP" GIT_CONFIG_NOSYSTEM=1 "$R/lib/make-dist.sh" ${1+"$@"} 2>&1)" || rc=$?
    printf '%s\nrc=%s\n' "$out" "$rc"
}

# files <zip>: the files in the zip, one per line, sorted
files() {
    unzip -Z1 "$1" | grep -v '/$' | LC_ALL=C sort
}

# site <dir>: a filled-in site directory
site() {
    mkdir -p "$1/firewall"
    printf '%s\n' '# e.g. https://llm.example.com' 'firewall=corp' > "$1/site.conf"
    printf '%s\n' 'allow=github.com' > "$1/firewall/corp.conf"
}

mkdir -p "$R/bin" "$R/lib/tests" "$R/lib/kits/k" "$R/.claude/skills" "$R/docs"
printf '#!/usr/bin/env bash\n' > "$R/bin/ccd"
chmod 755 "$R/bin/ccd"
printf 'x\n' > "$R/lib/tests/t.sh"
printf 'x\n' > "$R/lib/kits/k/kit.conf"
printf 'x\n' > "$R/.claude/skills/s.md"
printf 'x\n' > "$R/.claude/settings.local.json"
printf 'x\n' > "$R/AGENTS.md"
printf 'x\n' > "$R/.bpinit.toml"
printf 'x\n' > "$R/.rumdl.toml"
printf 'x\n' > "$R/README.md"
printf 'x\n' > "$R/docs/guide.md"
printf 'x\n' > "$R/homewindows_easyinstall.cmd"
printf '%s\n' '/site/' '/ACME/' '/Corp/' '/dist/' '/extra/' > "$R/.gitignore"
cp "$SRC_DIR/.gitattributes" "$R/.gitattributes"
cp "$SRC_DIR/lib/make-dist.sh" "$R/lib/make-dist.sh"
gt init -q
gt add -A
gt commit -q -m init
gt tag v1.0.0

# --- plain package --------------------------------------------------------
log="$(dist --out plain.zip)"
assert_contains "plain: exit 0" "rc=0" "$log"
assert_contains "plain: summary" "Packed ccd2 v1.0.0 into $OUT/plain.zip" "$log"
assert_eq "plain: only what users need" \
    "ccd2/README.md ccd2/bin/ccd ccd2/docs/guide.md ccd2/homewindows_easyinstall.cmd ccd2/lib/VERSION ccd2/lib/kits/k/kit.conf" \
    "$(files "$OUT/plain.zip" | tr '\n' ' ' | sed 's/ $//')"
assert_contains "plain: bin/ccd executable" "-rwx" "$(unzip -Z "$OUT/plain.zip" ccd2/bin/ccd)"
log="$(dist --out plain.zip)"
assert_contains "existing zip: refused" "exists already" "$log"
assert_contains "existing zip: exit 1" "rc=1" "$log"
log="$(dist --out plain.tgz)"
assert_contains "--out not .zip: refused" "ending in .zip" "$log"
log="$(dist --bogus)"
assert_contains "unknown argument: refused" "unknown argument '--bogus'" "$log"
log="$(dist --site)"
assert_contains "--site without value: refused" "--site needs a value" "$log"
assert_contains "--help" "Usage: lib/make-dist.sh" "$(dist --help)"

# Default name, in dist/ of the clone; uncommitted changes are reported
printf 'y\n' >> "$R/README.md"
log="$(dist)"
assert_contains "default out: dist/ccd2-<version>.zip" "into $R/dist/ccd2-v1.0.0.zip" "$log"
assert_contains "dirty tree: warned" "uncommitted changes are not packed" "$log"
assert_eq "dirty tree: committed README packed" "x" "$(unzip -p "$R/dist/ccd2-v1.0.0.zip" ccd2/README.md)"
gt checkout -q -- README.md
assert_not_contains "attributes as committed: no warning" ".gitattributes differs" "$(dist --out attr0.zip)"
printf '%s\n' '/docs export-ignore' >> "$R/.gitattributes"
log="$(dist --out attr1.zip)"
assert_contains "attributes changed: warned" ".gitattributes differs from v1.0.0" "$log"
assert_contains "attributes changed: zip still made" "rc=0" "$log"
assert_contains "attributes changed: commit's attributes used" "ccd2/docs/guide.md" "$(files "$OUT/attr1.zip")"
gt checkout -q -- .gitattributes
assert_eq "clone unchanged: no new files (dist/ is ignored)" "" "$(gt status --porcelain)"
assert_eq "clone unchanged: index" "" "$(gt diff --cached --name-only)"

# --- --site ---------------------------------------------------------------
site "$R/ACME/site"
printf 'notes\n' > "$R/ACME/README.txt"
objects_before="$(find "$R/.git/objects" -type f | wc -l)"
log="$(dist --site ACME --out acme.zip)"
assert_contains "site: exit 0" "rc=0" "$log"
assert_contains "site: starter written" \
    "site package ACME/, acme_easyinstall.cmd (written), acme_easyinstall.command (written), acme_easyinstall.sh (written)" "$log"
list="$(files "$OUT/acme.zip")"
assert_contains "site: package files" "ccd2/ACME/site/site.conf" "$list"
assert_contains "site: firewall profiles" "ccd2/ACME/site/firewall/corp.conf" "$list"
assert_contains "site: whole package dir" "ccd2/ACME/README.txt" "$list"
assert_contains "site: starter" "ccd2/acme_easyinstall.cmd" "$list"
assert_eq "site: no objects in the clone" "$objects_before" "$(find "$R/.git/objects" -type f | wc -l)"
assert_eq "site: starter not in the clone" "no" "$([[ -e "$R/acme_easyinstall.cmd" ]] && echo yes || echo no)"
shim="$(unzip -p "$OUT/acme.zip" ccd2/acme_easyinstall.cmd)"
assert_contains "starter: runs the easy install of ACME" \
    'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\windows\easy-install.ps1" ACME %*' "$shim"
assert_eq "starter: no CR" "" "$(unzip -p "$OUT/acme.zip" ccd2/acme_easyinstall.cmd | grep -c $'\r' | grep -v '^0$')"
if command -v pwsh > /dev/null; then
    # Get-ShimText of easy-install.ps1 (dot-sourcing it would run it): its function only
    ps_shim="$(pwsh -NoProfile -Command "
        \$t = Get-Content -Raw '$SRC_DIR/lib/windows/easy-install.ps1'
        \$m = [regex]::Match(\$t, '(?ms)^function Get-ShimText.*?^}')
        Invoke-Expression \$m.Value
        [Console]::Out.Write((Get-ShimText 'ACME'))")"
    assert_eq "starter: as Get-ShimText of easy-install.ps1" "$ps_shim" "$shim"
else
    echo "skipped: starter compared with Get-ShimText (no pwsh)"
fi

# The macOS starter, as the tracked one of the example home
assert_contains "macOS starter: executable" "-rwx" "$(unzip -Z "$OUT/acme.zip" ccd2/acme_easyinstall.command)"
assert_eq "macOS starter: as homemac_easyinstall.command" \
    "$(sed -e 's/package home /package ACME /' -e 's/easy-install.sh" home /easy-install.sh" ACME /' "$SRC_DIR/homemac_easyinstall.command")" \
    "$(unzip -p "$OUT/acme.zip" ccd2/acme_easyinstall.command)"

# The Linux starter, likewise
assert_contains "Linux starter: executable" "-rwx" "$(unzip -Z "$OUT/acme.zip" ccd2/acme_easyinstall.sh)"
assert_eq "Linux starter: as homelinux_easyinstall.sh" \
    "$(sed -e 's/package home /package ACME /' -e 's/easy-install.sh" home /easy-install.sh" ACME /' "$SRC_DIR/homelinux_easyinstall.sh")" \
    "$(unzip -p "$OUT/acme.zip" ccd2/acme_easyinstall.sh)"

# Existing starters are packed as they are, those of macOS and Linux executable
printf 'own starter\n' > "$R/acme_easyinstall.cmd"
printf 'own mac starter\n' > "$R/acme_easyinstall.command"
printf 'own linux starter\n' > "$R/acme_easyinstall.sh"
log="$(dist --site ACME --out acme2.zip)"
assert_contains "site: existing starter" "site package ACME/, acme_easyinstall.cmd" "$log"
assert_not_contains "site: existing starter not written" "(written)" "$log"
assert_eq "site: existing starter packed" "own starter" "$(unzip -p "$OUT/acme2.zip" ccd2/acme_easyinstall.cmd)"
assert_eq "site: existing macOS starter packed" "own mac starter" "$(unzip -p "$OUT/acme2.zip" ccd2/acme_easyinstall.command)"
assert_contains "site: existing macOS starter executable" "-rwx" "$(unzip -Z "$OUT/acme2.zip" ccd2/acme_easyinstall.command)"
assert_eq "site: existing Linux starter packed" "own linux starter" "$(unzip -p "$OUT/acme2.zip" ccd2/acme_easyinstall.sh)"
assert_contains "site: existing Linux starter executable" "-rwx" "$(unzip -Z "$OUT/acme2.zip" ccd2/acme_easyinstall.sh)"
rm "${R:?}/acme_easyinstall.cmd" "${R:?}/acme_easyinstall.command" "${R:?}/acme_easyinstall.sh"

# Default name with sites
log="$(dist --site ACME)"
assert_contains "default out with site" "into $R/dist/ccd2-v1.0.0-acme.zip" "$log"

# Refused site packages
log="$(dist --site site)"
assert_contains "site: reserved name" "is a directory of ccd2 itself" "$log"
log="$(dist --site '../x')"
assert_contains "site: bad name" "a name of letters, digits" "$log"
log="$(dist --site Nope)"
assert_contains "site: missing" "no site package 'Nope'" "$log"
site "$R/Corp/site"
touch "$R/Corp/site/TEMPLATE"
log="$(dist --site Corp --out corp.zip)"
assert_contains "site: template refused" "is a template" "$log"
assert_contains "site: template exit 1" "rc=1" "$log"
rm "$R/Corp/site/TEMPLATE"
printf '%s\n' 'env=ANTHROPIC_BASE_URL=https://llm.example.com' >> "$R/Corp/site/site.conf"
log="$(dist --site Corp --out corp.zip)"
assert_contains "site: placeholder refused" "still names the placeholder host example.com" "$log"
assert_contains "site: placeholder line shown" "site.conf:3:" "$log"
site "$R/Corp/site"
rm "$R/Corp/site/firewall/corp.conf"
log="$(dist --site Corp --out corp.zip)"
assert_contains "site: no firewall profiles" "has no firewall profiles" "$log"
site "$R/Corp/site"
rm "$R/Corp/site/site.conf"
log="$(dist --site Corp --out corp.zip)"
assert_contains "site: no site.conf" "has no $R/Corp/site/site.conf" "$log"
assert_eq "refused: no zip left" "no" "$([[ -e "$OUT/corp.zip" ]] && echo yes || echo no)"

# --- --add ----------------------------------------------------------------
site "$R/site"
mkdir -p "$R/extra/sub"
printf 'e\n' > "$R/extra/sub/e.txt"
log="$(dist --add site --add extra/ --out add.zip)"
assert_contains "add: exit 0" "rc=0" "$log"
list="$(files "$OUT/add.zip")"
assert_contains "add: site/" "ccd2/site/firewall/corp.conf" "$list"
assert_contains "add: with subdirectories" "ccd2/extra/sub/e.txt" "$list"
log="$(dist --add README.md)"
assert_contains "add: tracked file refused" "--add README.md: it is in" "$log"
log="$(dist --add ../x)"
assert_contains "add: outside refused" "a path inside" "$log"
log="$(dist --add /etc)"
assert_contains "add: absolute refused" "relative to" "$log"
log="$(dist --add .git/config)"
assert_contains "add: .git refused" "a path inside" "$log"
log="$(dist --add nothere)"
assert_contains "add: missing refused" "does not exist" "$log"
touch "$R/site/TEMPLATE"
log="$(dist --add site)"
assert_contains "add site: checked as a site package" "is a template" "$log"
rm "$R/site/TEMPLATE"

# --- version and --release ------------------------------------------------
# lib/VERSION: git describe without the v, release tags v<x>.<y>.<z> only
assert_eq "version: in the zip" "1.0.0" "$(unzip -p "$OUT/plain.zip" ccd2/lib/VERSION)"
assert_contains "--help: --release" "--release" "$(dist --help)"
log="$(dist --release --out rel0.zip)"
assert_contains "release: lightweight tag refused" "v1.0.0 is a lightweight tag" "$log"
assert_contains "release: lightweight exit 1" "rc=1" "$log"
printf 'y\n' > "$R/docs/guide.md"
gt commit -q -a -m 'guide'
gt tag v2
gt tag v1.2
log="$(dist --out snap.zip)"
assert_contains "snapshot: other tags ignored" "Packed ccd2 v1.0.0-1-g" "$log"
assert_eq "snapshot: version" "1.0.0-1-g$(gt rev-parse --short=7 HEAD)" \
    "$(unzip -p "$OUT/snap.zip" ccd2/lib/VERSION | sed 's/-g\([0-9a-f]\{7\}\).*/-g\1/')"
gt tag v01.2.3
log="$(dist --release --out rel1.zip)"
assert_contains "release: no tag vX.Y.Z refused" "has no tag vX.Y.Z" "$log"
assert_contains "release: hint to tag" "git tag -a vX.Y.Z" "$log"
gt tag -a -m 'ccd2 1.1.0' v1.1.0
gt tag -a -m 'ccd2 1.1.1' v1.1.1
log="$(dist --release --out rel2.zip)"
assert_contains "release: two tags refused" "more than one release tag: v1.1.0 v1.1.1" "$log"
gt tag -d v1.1.1 > /dev/null
printf 'z\n' >> "$R/README.md"
log="$(dist --release --out rel3.zip)"
assert_contains "release: uncommitted changes refused" "--release: uncommitted changes" "$log"
gt checkout -q -- README.md
assert_eq "release: refused, no zips" "" "$(find "$OUT" -name 'rel*')"
log="$(dist --release --out rel.zip)"
assert_contains "release: exit 0" "rc=0" "$log"
assert_contains "release: summary" "Packed the release ccd2 v1.1.0 into $OUT/rel.zip" "$log"
assert_contains "release: push reminder" "git push origin v1.1.0" "$log"
assert_eq "release: version" "1.1.0" "$(unzip -p "$OUT/rel.zip" ccd2/lib/VERSION)"
log="$(dist --release --ref v1.1.0 --out rel-ref.zip)"
assert_contains "release: --ref of the tag" "Packed the release ccd2 v1.1.0" "$log"
gt checkout -q -b side
printf 's\n' > "$R/docs/side.md"
gt add docs/side.md
gt commit -q -m side
gt tag -a -m 'ccd2 2.0.0' v2.0.0
log="$(dist --release --out side.zip)"
assert_contains "release: not on main refused" "v2.0.0 is not on branch main" "$log"
printf '9.9.9\n' > "$R/lib/VERSION"
gt add lib/VERSION
gt commit -q -m 'version file'
log="$(dist --out withver.zip)"
assert_contains "committed lib/VERSION refused" "lib/VERSION is committed" "$log"
gt checkout -q main
assert_eq "version: lib/VERSION never in the clone" "no" "$([[ -e "$R/lib/VERSION" ]] && echo yes || echo no)"

# --- checks of the tree ---------------------------------------------------
printf 'x\r\n' > "$R/extra/crlf.txt"
log="$(dist --add extra --out cr.zip)"
assert_contains "CR refused" "Windows line endings" "$log"
assert_contains "CR: file named" "extra/crlf.txt" "$log"
rm "$R/extra/crlf.txt"
gt update-index --chmod=-x bin/ccd
gt commit -q -m 'not executable'
log="$(dist --out x.zip)"
assert_contains "bin/ccd not executable: refused" "bin/ccd is not executable" "$log"
log="$(dist --ref v1.0.0 --out v1.zip)"
assert_contains "--ref: older commit" "rc=0" "$log"
log="$(dist --ref nope)"
assert_contains "--ref: unknown" "no commit 'nope'" "$log"

# --- the real repository --------------------------------------------------
for p in /.claude /AGENTS.md /.bpinit.toml /.rumdl.toml /lib/tests /lib/make-dist.sh; do
    assert_eq "real .gitattributes: $p left out" "yes" \
        "$(grep -qxF "$p export-ignore" "$SRC_DIR/.gitattributes" && echo yes)"
done
assert_eq "real .gitignore: dist/ ignored" "yes" "$(grep -qxF '/dist/' "$SRC_DIR/.gitignore" && echo yes)"
assert_eq "make-dist.sh: executable" "yes" "$([[ -x "$SRC_DIR/lib/make-dist.sh" ]] && echo yes)"

# ---------------------------------------------------------------------------
echo "passed: $passed, failed: $failed"
[[ $failed -eq 0 ]]
