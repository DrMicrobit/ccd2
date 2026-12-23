#!/usr/bin/env bash
#
# Tests for ccd. Plain bash, no podman needed: sources ccd (its main is
# guarded) and calls its functions; the main smoke tests put a stub `podman`
# first in PATH that logs its arguments.
#
# Run: bash lib/tests/ccd_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x bin/ccd lib/tests/ccd_test.sh
# TEST_BASH=<absolute path of another bash> runs all of it with that one, e.g.
# /usr/local/bin/bash-3.2 (profile scriptdev). What runs on the host is started with
# "$BASH", what runs in containers with their bash.
#
# shellcheck source-path=SCRIPTDIR

if [[ -n "${TEST_BASH+set}" ]]; then
    # No fallback to another bash: such a run would prove nothing
    if [[ "$TEST_BASH" != /* || -d "$TEST_BASH" || ! -x "$TEST_BASH" ]]; then
        echo "TEST_BASH: '$TEST_BASH' is not the absolute path of a bash" >&2
        exit 2
    fi
    test_bash="$TEST_BASH"
    unset TEST_BASH
    exec "$test_bash" "${BASH_SOURCE[0]}" ${1+"$@"}
fi

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CCD="$TESTS_DIR/../../bin/ccd"
# shellcheck source=../../bin/ccd
source "$CCD"
# ccd turns on errexit; the asserts below need to see failures instead
set +e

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

# assert_fails <description> <expected stderr substring> <command...>
# Runs the command in a subshell (die exits it) and expects exit status 1.
assert_fails() {
    local desc="$1" expected_err="$2" err rc
    shift 2
    err="$( ("$@") 2>&1 >/dev/null)"
    rc=$?
    if [[ $rc -ne 1 ]]; then
        fail "$desc" "expected exit 1, got $rc" "stderr: $err"
    elif [[ "$err" != *"$expected_err"* ]]; then
        fail "$desc" "stderr lacks: '$expected_err'" "stderr: '$err'"
    else
        pass
    fi
}

# assert_fits <description> <text>: no line of text is wider than WRAP_WIDTH
assert_fits() {
    local line
    while IFS= read -r line; do
        if (( ${#line} > WRAP_WIDTH )); then
            fail "$1" "line over $WRAP_WIDTH columns (${#line}): '$line'"
            return
        fi
    done <<< "$2"
    pass
}

# ---------------------------------------------------------------------------
# sanitize_name
# ---------------------------------------------------------------------------
assert_eq "sanitize: valid name kept"      "my_app-2" "$(sanitize_name my_app-2)"
assert_eq "sanitize: uppercase"            "myapp" "$(sanitize_name MyApp)"
assert_eq "sanitize: spaces and parens"    "my-project-old" "$(sanitize_name 'My Project (old)')"
assert_eq "sanitize: dot"                  "app-v2" "$(sanitize_name app.v2)"
assert_eq "sanitize: trims - and _"        "x" "$(sanitize_name '_-x.-_')"
assert_eq "sanitize: non-ASCII"            "caf" "$(sanitize_name 'Café')"
assert_eq "sanitize: only symbols"         "project" "$(sanitize_name '...')"

# ---------------------------------------------------------------------------
# parse_ports
# ---------------------------------------------------------------------------
assert_eq "ports: start only -> 10 ports"  "8000-8009" "$(parse_ports 8000)"
assert_eq "ports: explicit range"          "8000-8100" "$(parse_ports 8000-8100)"
assert_eq "ports: single-port range"       "8000-8000" "$(parse_ports 8000-8000)"
assert_eq "ports: leading zeros"           "8000-8009" "$(parse_ports 08000)"
assert_eq "ports: upper bound"             "65526-65535" "$(parse_ports 65526)"
assert_eq "ports: start only, :lan"        "8000-8009:lan" "$(parse_ports 8000:lan)"
assert_eq "ports: range, :lan"             "8000-8100:lan" "$(parse_ports 8000-8100:lan)"
assert_fails "ports: not a number"   "--ports expects <start>[-<end>][:lan], got 'abc'" parse_ports abc
for v in 8000:LAN 8000: 8000:foo 8000:lan:lan 127.0.0.1:8000 :lan; do
    assert_fails "ports: refused $v" "--ports expects <start>[-<end>][:lan], got '$v'" parse_ports "$v"
done
assert_fails "ports: overflow, :lan" "invalid port range 65530-65539" parse_ports 65530:lan
assert_fails "ports: trailing dash"  "--ports expects" parse_ports 8000-
assert_fails "ports: zero"           "invalid port range 0-9" parse_ports 0
assert_fails "ports: reversed"       "invalid port range 9000-8000" parse_ports 9000-8000
assert_fails "ports: overflow"       "invalid port range 65530-65539" parse_ports 65530

# ---------------------------------------------------------------------------
# parse_args
# ---------------------------------------------------------------------------
parse_args proj
assert_eq "args: defaults command"         "run" "$opt_command"
assert_eq "args: defaults rebuild"         "false" "$opt_rebuild"
assert_eq "args: defaults update"          "false" "$opt_update_claude"
assert_eq "args: defaults verbose"         "false" "$opt_verbose"
assert_eq "args: defaults profile/ports/caches" "|||" "$opt_profile|$opt_ports|$opt_cache|$opt_cache_uv"
assert_eq "args: defaults mounts"          "0" "${#opt_mounts[@]}"
assert_eq "args: project"                  "proj" "$opt_project"

parse_args --profile claude-minimal --rebuild --verbose --update-claude --ports 8000 --mount 'a ref' --mount b:rw --cache /caches --cache-uv /uv -- -dash-dir
assert_eq "args: --profile"                "claude-minimal" "$opt_profile"
assert_eq "args: --rebuild"                "true" "$opt_rebuild"
assert_eq "args: --update-claude"          "true" "$opt_update_claude"
assert_eq "args: --verbose"                "true" "$opt_verbose"
assert_eq "args: --ports"                  "8000" "$opt_ports"
assert_eq "args: --mount repeatable"       "a ref|b:rw" "${opt_mounts[0]}|${opt_mounts[1]}"
assert_eq "args: --cache"                  "/caches" "$opt_cache"
assert_eq "args: --cache-uv"               "/uv" "$opt_cache_uv"
assert_eq "args: -- ends options"          "-dash-dir" "$opt_project"

parse_args profiles
assert_eq "args: profiles command"         "profiles|false" "$opt_command|$opt_details"
parse_args profiles --details
assert_eq "args: profiles --details"       "profiles|true" "$opt_command|$opt_details"
parse_args ./profiles
assert_eq "args: ./profiles is a project"  "run|./profiles" "$opt_command|$opt_project"
parse_args -- profiles
assert_eq "args: -- profiles is a project" "run|profiles" "$opt_command|$opt_project"
parse_args init --profile claude-minimal 'my dir'
assert_eq "args: init"                     "init|claude-minimal|my dir" "$opt_command|$opt_profile|$opt_project"
parse_args init x
assert_eq "args: init default profile"     "init||x" "$opt_command|$opt_profile|$opt_project"
parse_args ./init
assert_eq "args: ./init is a project"      "run|./init" "$opt_command|$opt_project"
assert_fails "args: init no dir"     "Usage: ccd init" parse_args init
assert_fails "args: init two dirs"   "Usage: ccd init" parse_args init a b
assert_fails "args: init other flag" "'ccd init' only takes --profile and --dir, got '--rebuild'" parse_args init --rebuild x
parse_args init --dir foo --profile claude-minimal x
assert_eq "args: init --dir"               "init|foo|claude-minimal|x" "$opt_command|$opt_dir|$opt_profile|$opt_project"
parse_args init x
assert_eq "args: init without --dir"       "" "$opt_dir"
assert_fails "args: init --dir no value" "--dir requires a directory name argument" parse_args init --dir
assert_fails "args: --dir only with init" "--dir" parse_args --dir foo x
parse_args fetch playwright
assert_eq "args: fetch"                    "fetch|playwright|0||" "$opt_command|$opt_fetch_kit|${#opt_fetch_args[@]}|$opt_profile|$opt_cache"
parse_args fetch --profile web --cache /c --rebuild --verbose -- playwright 1.58.2 --only-shell 'a b'
assert_eq "args: fetch options"            "fetch|playwright|web|/c|true|true" "$opt_command|$opt_fetch_kit|$opt_profile|$opt_cache|$opt_rebuild|$opt_verbose"
assert_eq "args: fetch args as they are"   "1.58.2|--only-shell|a b" "${opt_fetch_args[0]}|${opt_fetch_args[1]}|${opt_fetch_args[2]}"
parse_args fetch playwright --profile x
assert_eq "args: fetch options end at the kit" "|--profile x" "$opt_profile|${opt_fetch_args[*]}"
assert_fails "args: fetch no kit"    "Usage: ccd fetch" parse_args fetch
assert_fails "args: fetch no kit after options" "Usage: ccd fetch" parse_args fetch --verbose
assert_fails "args: fetch other flag" "'ccd fetch' only takes --profile, --cache, --rebuild and --verbose before the kit, got '--ports'" parse_args fetch --ports 1 playwright
assert_fails "args: fetch --profile no value" "--profile requires a profile name argument" parse_args fetch --profile
parse_args ./fetch
assert_eq "args: ./fetch is a project"     "run|./fetch" "$opt_command|$opt_project"

assert_contains "args: --help" "Usage: ccd" "$(parse_args --help)"
assert_not_contains "args: --help is short" "cache-uv" "$(parse_args --help)"
assert_contains "args: --help names --help-all" "ccd --help-all" "$(parse_args --help)"
out="$(parse_args --help-all)"
for k in $HOME_KEYS; do
    assert_contains "args: --help-all has key $k=" "
  $k=" "$out"
done
for c in init profiles build prune fetch; do
    assert_contains "args: --help-all has $c" "Usage: ccd $c" "$out"
    for o in -h --help; do
        assert_contains "args: $c $o" "Usage: ccd $c" "$(parse_args "$c" "$o")"
        assert_not_contains "args: $c $o is about $c only" "Common options" "$(parse_args "$c" "$o")"
    done
done
assert_contains "args: --help-all has --version" "--version" "$out"
assert_contains "args: --help names fetch" "ccd fetch [options] <kit>" "$(parse_args --help)"

# The version: lib/VERSION of a zip, else git describe of a clone, else unknown
mkdir -p "$TMP/vzip/lib" "$TMP/vgit"
assert_eq "version: none"                 "unknown" "$(ccd2_version "$TMP/vzip")"
printf '0.2.0\n' > "$TMP/vzip/lib/VERSION"
assert_eq "version: lib/VERSION of a zip" "0.2.0" "$(ccd2_version "$TMP/vzip")"
printf 'v0.2.0-3-gabc1234\n' > "$TMP/vzip/lib/VERSION"
assert_eq "version: without the v"        "0.2.0-3-gabc1234" "$(ccd2_version "$TMP/vzip")"
vgit() {
    HOME="$TMP" GIT_CONFIG_NOSYSTEM=1 git -C "$TMP/vgit" -c user.name=t -c user.email=t@invalid "$@"
}
if command -v git > /dev/null; then
    vgit init -q && printf 'x\n' > "$TMP/vgit/f" && vgit add f && vgit commit -q -m one
    vgit tag v1 && vgit tag -a -m 'ccd2 0.3.0' v0.3.0
    assert_eq "version: clone, release tag only" "0.3.0" "$(HOME="$TMP" ccd2_version "$TMP/vgit")"
    printf 'y\n' > "$TMP/vgit/f"
    assert_eq "version: clone, changed"       "0.3.0-dirty" "$(HOME="$TMP" ccd2_version "$TMP/vgit")"
    vgit commit -q -a -m two
    assert_contains "version: clone, later commit" "0.3.0-1-g" "$(HOME="$TMP" ccd2_version "$TMP/vgit")"
else
    echo "skipped: version of a clone (no git)"
fi
assert_eq "args: --version" "ccd2 $(ccd2_version "$INSTALLED_DIR")" "$(parse_args --version)"
assert_contains "args: init --help converts" "mv ~/projects/myapp ~/projects/myapp.tmp" "$(parse_args init --help)"
assert_fits "args: --help fits"     "$(parse_args --help)"
assert_fits "args: --help-all fits" "$(parse_args --help-all)"

assert_eq "wrap: fits one line"     "ab: x y" "$(wrap_text 4 'ab: ' 'x y')"
assert_eq "wrap: spaces collapse"   "ab: x y" "$(wrap_text 4 'ab: ' '  x   y ')"
assert_eq "wrap: empty text"        "ab: " "$(wrap_text 4 'ab: ' '')"
assert_eq "wrap: no globbing"       "ab: * ?" "$(wrap_text 4 'ab: ' '* ?')"
w76="$(printf '%076d' 0)"
assert_eq "wrap: exact fit"         "ab: $w76" "$(wrap_text 4 'ab: ' "$w76")"
assert_eq "wrap: hanging indent"    "ab: $w76
    x" "$(wrap_text 4 'ab: ' "$w76 x")"
assert_eq "wrap: long word kept"    "ab: x
    ${w76}12" "$(wrap_text 4 'ab: ' "x ${w76}12")"
assert_eq "entry: name column"      "$(printf '  %-18s %s' k1 'Kit one')" "$(print_entry k1 'Kit one')"
assert_fails "args: none shows the help" "Usage: ccd [options] <project-home>" parse_args
assert_fails "args: only flags"     "project-home is required" parse_args --rebuild
assert_fails "args: two projects"   "too many arguments" parse_args a b
assert_fails "args: unknown option" "unknown option '--bogus'" parse_args --bogus x
assert_fails "args: profiles + arg" "'ccd profiles' only takes --details, got 'x'" parse_args profiles x
assert_fails "args: profiles --details + arg" "'ccd profiles' takes at most --details" parse_args profiles --details x
assert_fails "args: unknown option hint" "ccd --help-all" parse_args --bogus x
assert_fails "args: --profile no value"  "--profile requires a profile name argument" parse_args --profile
assert_fails "args: --ports no value"    "--ports requires a port argument" parse_args --ports
assert_fails "args: --mount no value"    "--mount requires a directory argument" parse_args --mount
assert_fails "args: --cache no value"    "--cache requires a directory argument" parse_args --cache
assert_fails "args: --cache-uv no value" "--cache-uv requires a directory argument" parse_args --cache-uv
assert_fails "args: old --uv-cache"      "unknown option '--uv-cache'" parse_args --uv-cache /uv x

# ---------------------------------------------------------------------------
# resolve_dir
# ---------------------------------------------------------------------------
mkdir -p "$TMP/dirs/with space"
assert_eq "dir: absolute"                  "$TMP/dirs/with space" "$(resolve_dir "$TMP/dirs/with space")"
assert_eq "dir: relative"                  "$TMP/dirs/with space" "$(cd "$TMP/dirs" && resolve_dir 'with space')"
assert_eq "dir: absolute with . and /"     "$TMP/dirs/with space" "$(resolve_dir "$TMP/dirs/./with space/")"
assert_eq "dir: absolute with .."          "$TMP/dirs" "$(resolve_dir "$TMP/dirs/with space/..")"
mkdir -p "$TMP/cdpath/with space"
assert_eq "dir: CDPATH ignored"            "$TMP/dirs/with space" \
    "$(cd "$TMP/dirs" && CDPATH="$TMP/cdpath" resolve_dir 'with space')"
assert_fails "dir: missing relative" "'nope' is not a directory" resolve_dir nope
assert_fails "dir: missing absolute" "'/nonexistent/x' is not a directory" resolve_dir /nonexistent/x
touch "$TMP/dirs/file"
assert_fails "dir: file"             "is not a directory" resolve_dir "$TMP/dirs/file"

# ---------------------------------------------------------------------------
# resolve_cache
# ---------------------------------------------------------------------------
assert_eq "cache: own dir wins over root"  "$TMP/uv-own" "$(resolve_cache uv "$TMP/uv-own" "$TMP/root")"
assert_eq "cache: root not used then"      "no" "$([[ -e "$TMP/root" ]] && echo yes || echo no)"
assert_eq "cache: own dir created"         "yes" "$([[ -d "$TMP/uv-own" ]] && echo yes)"
assert_eq "cache: in root"                 "$TMP/root/uv" "$(resolve_cache uv "" "$TMP/root")"
assert_eq "cache: in root created"         "yes" "$([[ -d "$TMP/root/uv" ]] && echo yes)"
assert_eq "cache: root with slash"         "$TMP/root/uv" "$(resolve_cache uv "" "$TMP/root/")"
assert_eq "cache: other kind in root"      "$TMP/root/hf" "$(resolve_cache hf "" "$TMP/root")"
assert_eq "cache: relative root"           "$TMP/root-rel/uv" "$(cd "$TMP" && resolve_cache uv "" root-rel)"
assert_eq "cache: relative"                "$TMP/uv-rel" "$(cd "$TMP" && resolve_cache uv uv-rel "")"
assert_eq "cache: relative, missing parents" "$TMP/uv-a/b/c" "$(cd "$TMP" && resolve_cache uv uv-a/b/c "")"
assert_eq "cache: missing parents created" "yes" "$([[ -d "$TMP/uv-a/b/c" ]] && echo yes)"
assert_eq "cache: normalized"              "$TMP/uv-rel" "$(resolve_cache uv "$TMP/uv-a/../uv-rel/" "")"
assert_eq "cache: first pair's own dir wins" "$TMP/o1" "$(resolve_cache uv "$TMP/o1" "$TMP/r1" "$TMP/o2" "$TMP/r2")"
assert_eq "cache: first pair's root wins"  "$TMP/r1/uv" "$(resolve_cache uv "" "$TMP/r1" "$TMP/o2" "$TMP/r2")"
assert_eq "cache: second pair's own dir"   "$TMP/o2" "$(resolve_cache uv "" "" "$TMP/o2" "$TMP/r2")"
assert_eq "cache: second pair's root"      "$TMP/r2/uv" "$(resolve_cache uv "" "" "" "$TMP/r2")"
touch "$TMP/uv-file"
assert_fails "cache: cannot create" "cannot create uv cache directory '$TMP/uv-file/x'" \
    resolve_cache uv "$TMP/uv-file/x" ""
# Nothing set: the default below $HOME, never the real one here
# default_cache <home> <kind> [pairs...]: resolve_cache with that $HOME
default_cache() {
    local home="$1"
    shift
    HOME="$home" resolve_cache "$@"
}
assert_eq "cache: default"                 "$TMP/ch/.cache/ccd2/uv" "$(default_cache "$TMP/ch" uv "" "" "" "" 2> "$TMP/ch-err")"
assert_eq "cache: default created"         "yes" "$([[ -d "$TMP/ch/.cache/ccd2/uv" ]] && echo yes)"
assert_contains "cache: default notice"    "Created cache directory $TMP/ch/.cache/ccd2/uv (shared" "$(cat "$TMP/ch-err")"
assert_contains "cache: notice names var"  "set CCD2_CACHE now" "$(cat "$TMP/ch-err")"
assert_eq "cache: no notice if it exists"  "" "$(default_cache "$TMP/ch" uv "" "" 2>&1 >/dev/null)"
assert_contains "cache: notice per cache"  "$TMP/ch/.cache/ccd2/hf" "$(default_cache "$TMP/ch" hf "" "" 2>&1 >/dev/null)"
assert_eq "cache: no notice if set"        "" "$(default_cache "$TMP/ch2" uv "" "" "" "$TMP/ch2-set" 2>&1 >/dev/null)"
assert_eq "cache: default not used then"   "no" "$([[ -e "$TMP/ch2" ]] && echo yes || echo no)"
assert_fails "cache: cannot create default" "cannot create uv cache directory '$TMP/uv-file/.cache/ccd2/uv'" \
    default_cache "$TMP/uv-file" uv "" ""
assert_not_contains "cache: no notice on failure" "Created" "$(default_cache "$TMP/uv-file" uv "" "" 2>&1)"
assert_fails "cache: no HOME"        "uv cache directory is required" default_cache "" uv "" ""
assert_fails "cache: names root var" "Set CCD2_CACHE (the uv cache is \$CCD2_CACHE/uv) or use --cache <dir>" default_cache "" uv "" ""
assert_fails "cache: names own var"  "CCD2_CACHE_UV or --cache-uv <dir>" default_cache "" uv "" ""

# ---------------------------------------------------------------------------
# extra_ca_file, extra_ca_args (docs/adr/0013)
# ---------------------------------------------------------------------------
PEM_CERT=$'-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----'
mkdir -p "$TMP/ca-root/ca" "$TMP/ca-bad/ca" "$TMP/ca-home/.cache/ccd2/ca"
printf '%s\n' "$PEM_CERT" > "$TMP/ca-root/ca/extra-ca.pem"
printf '%s\n' "$PEM_CERT" > "$TMP/ca-home/.cache/ccd2/ca/extra-ca.pem"
printf 'not a certificate\n' > "$TMP/ca-bad/ca/extra-ca.pem"
assert_eq "extra CA: --cache"              "$TMP/ca-root/ca/extra-ca.pem" "$(extra_ca_file "$TMP/ca-root" "$TMP/ca-none")"
assert_eq "extra CA: CCD2_CACHE"           "$TMP/ca-root/ca/extra-ca.pem" "$(extra_ca_file "" "$TMP/ca-root/")"
assert_eq "extra CA: --cache wins, even without file" "" "$(extra_ca_file "$TMP/ca-none" "$TMP/ca-root")"
assert_eq "extra CA: relative root"        "$TMP/ca-root/ca/extra-ca.pem" "$(cd "$TMP" && extra_ca_file ca-root/../ca-root "")"
assert_eq "extra CA: default root"         "$TMP/ca-home/.cache/ccd2/ca/extra-ca.pem" "$(HOME="$TMP/ca-home" extra_ca_file "" "")"
assert_eq "extra CA: none in the default"  "" "$(HOME="$TMP/ca-empty" extra_ca_file "" "")"
assert_eq "extra CA: nothing created"      "no" "$([[ -e "$TMP/ca-none" || -e "$TMP/ca-empty" ]] && echo yes || echo no)"
assert_fails "extra CA: no PEM certificate" "no PEM certificate in '$TMP/ca-bad/ca/extra-ca.pem'" \
    extra_ca_file "$TMP/ca-bad" ""
run_args=()
extra_ca_args ""
assert_eq "extra CA: none -> no args"      "0" "${#run_args[@]}"
extra_ca_args "/c a/extra-ca.pem"
assert_eq "extra CA: args" \
    "-v|/c a/extra-ca.pem:/etc/ccd2/extra-ca.pem:ro|-e|NODE_EXTRA_CA_CERTS=/etc/ccd2/extra-ca.pem|-e|SSL_CERT_FILE=/etc/ccd2/ca/bundle.pem|-e|CURL_CA_BUNDLE=/etc/ccd2/ca/bundle.pem|-e|GIT_SSL_CAINFO=/etc/ccd2/ca/bundle.pem|-e|REQUESTS_CA_BUNDLE=/etc/ccd2/ca/bundle.pem|-e|WGETRC=/etc/ccd2/ca/wgetrc" \
    "$(IFS='|'; echo "${run_args[*]}")"
run_args=()

# ---------------------------------------------------------------------------
# trim, conf_read, conf_value
# ---------------------------------------------------------------------------
assert_eq "trim: both ends"                "a b" "$(trim $' \t a b \t ')"
assert_eq "trim: empty"                    "" "$(trim '   ')"

printf '%s\n' '# comment' '' '  cmd =  /bin/zsh -l ' 'env=A=b=c' '   # indented comment' \
    'features=uv' 'features=venv' > "$TMP/a.conf"
printf 'cmd=x' > "$TMP/no-newline.conf"
assert_eq "conf: normalized lines" $'cmd=/bin/zsh -l\nenv=A=b=c\nfeatures=uv\nfeatures=venv' \
    "$(conf_read "$TMP/a.conf" "cmd env features")"
assert_eq "conf: last line without newline" "cmd=x" "$(conf_read "$TMP/no-newline.conf" "cmd")"
printf '%s\n' 'cmd=a' 'bogus=1' > "$TMP/bad-key.conf"
assert_fails "conf: unknown key"  "$TMP/bad-key.conf:2: unknown key 'bogus'" conf_read "$TMP/bad-key.conf" "cmd"
printf '%s\n' 'just text' > "$TMP/bad-line.conf"
assert_fails "conf: no ="         "$TMP/bad-line.conf:1: expected key=value, got 'just text'" \
    conf_read "$TMP/bad-line.conf" "cmd"
assert_fails "conf: missing file" "config file '$TMP/none.conf' not found" conf_read "$TMP/none.conf" "cmd"
{ printf '\xef\xbb\xbf'; printf '%s\n' 'cmd=x' 'env=A=1'; } > "$TMP/bom.conf"
assert_eq "conf: UTF-8 BOM dropped"        $'cmd=x\nenv=A=1' "$(conf_read "$TMP/bom.conf" "cmd env")"
printf 'cmd=x\n\xef\xbb\xbfenv=A=1\n' > "$TMP/bom2.conf"
assert_fails "conf: BOM only dropped at the start" "$TMP/bom2.conf:2: unknown key" conf_read "$TMP/bom2.conf" "cmd env"
printf '%s\r\n' 'cmd=x' '# c' 'env=A=1' > "$TMP/crlf.conf"
assert_eq "conf: CRLF lines"               $'cmd=x\nenv=A=1' "$(conf_read "$TMP/crlf.conf" "cmd env")"

lines="$(conf_read "$TMP/a.conf" "cmd env features")"
assert_eq "conf_value: scalar"             "/bin/zsh -l" "$(conf_value "$lines" cmd)"
assert_eq "conf_value: last wins"          "venv" "$(conf_value "$lines" features)"
assert_eq "conf_value: absent"             "" "$(conf_value "$lines" base)"

# ---------------------------------------------------------------------------
# apply_conf (layering)
# ---------------------------------------------------------------------------
reset_conf
apply_conf $'cmd=/bin/bash\nfeatures=uv venv\nvolume={project}-data:/data\nenv=A=1' "one"
apply_conf $'cmd=claude\nfeatures=venv playwright\nenv=B=2\ndescription=ignored\nbase=ignored' "two"
assert_eq "layer: scalar overridden"       "claude" "$cfg_cmd"
assert_eq "layer: features appended, deduped" "uv venv playwright" "$cfg_features"
assert_eq "layer: volumes"                 "{project}-data:/data" "${cfg_volumes[*]}"
assert_eq "layer: envs appended"           "A=1 B=2" "${cfg_envs[*]}"
has_feature venv; assert_eq "has_feature: yes" "0" "$?"
has_feature firewall; assert_eq "has_feature: no" "1" "$?"
assert_fails "layer: unknown feature" "src: unknown feature 'gpu'" apply_conf 'features=uv gpu' src
assert_fails "layer: bind mount refused" "src: volume expects <volume-name>:/<container-path>, got '/host:/x'" \
    apply_conf 'volume=/host:/x' src
assert_fails "layer: relative container path" "volume expects" apply_conf 'volume=v:x' src
assert_fails "layer: bad env"     "src: env expects KEY=value, got '1A=x'" apply_conf 'env=1A=x' src
reset_conf
assert_eq "memory: none"                   "|" "$cfg_memory_mib|$cfg_memory_origin"
apply_conf 'memory=512m' one
assert_eq "memory: m"                      "512|one" "$cfg_memory_mib|$cfg_memory_origin"
apply_conf 'memory=4g' two
assert_eq "memory: g, higher wins"         "4096|two" "$cfg_memory_mib|$cfg_memory_origin"
apply_conf 'memory=1g' three
assert_eq "memory: lower does not win"     "4096|two" "$cfg_memory_mib|$cfg_memory_origin"
assert_fails "memory: unit GB" "src: memory expects <n>g or <n>m (e.g. 4g), got '4GB'" apply_conf 'memory=4GB' src
assert_fails "memory: zero"    "got '0g'" apply_conf 'memory=0g' src
assert_fails "memory: words"   "got 'four'" apply_conf 'memory=four' src
echo memory=4g > "$TMP/memory.conf"
assert_fails "memory: not in ccd2.conf" "unknown key 'memory'" conf_read "$TMP/memory.conf" "$HOME_KEYS"
rm "$TMP/memory.conf"
reset_conf
apply_conf 'banner=Tool: run x' one
apply_conf 'banner=Seventeen chars a:   y z' two
assert_eq "banner: appended in order" "Tool: run x|Seventeen chars a:   y z" "$(IFS='|'; echo "${cfg_banners[*]}")"
assert_fails "banner: no colon" "src: banner expects <label>: <text> (label at most 17 characters), got 'run x'" \
    apply_conf 'banner=run x' src
assert_fails "banner: label too long" "got 'Eighteen chars abc: x'" apply_conf 'banner=Eighteen chars abc: x' src
assert_fails "banner: no text" "got 'Tool:'" apply_conf 'banner=Tool:' src
assert_fails "banner: no space after colon" "got 'Tool:x'" apply_conf 'banner=Tool:x' src
echo 'banner=Tool: x' > "$TMP/banner.conf"
assert_fails "banner: not in ccd2.conf" "unknown key 'banner'" conf_read "$TMP/banner.conf" "$HOME_KEYS"
rm "$TMP/banner.conf"


# ---------------------------------------------------------------------------
# cores, kits, profiles (fixture dirs under $TMP, docs/adr/0010)
# ---------------------------------------------------------------------------
REAL_PROFILES_DIR="$PROFILES_DIR"
REAL_CORES_DIR="$CORES_DIR"
REAL_KITS_DIR="$KITS_DIR"
REAL_CONTRACT_DIR="$CONTRACT_DIR"
PROFILES_DIR="$TMP/profiles"
CORES_DIR="$TMP/cores"
KITS_DIR="$TMP/kits"
CONTRACT_DIR="$TMP/contract"
FROM_IMG=docker.io/library/debian:trixie-slim
mkdir -p "$CONTRACT_DIR" "$CORES_DIR"/{c1,short,untagged,nofrom,withdf} \
    "$KITS_DIR"/{k1,k2,k3,knodf,kdup} \
    "$PROFILES_DIR"/{root,mid,leaf,loop1,loop2,orphan,both,badcore,badkit,nodfkit,dup,order,shortcore,untaggedcore,nofromcore,withdfcore,notaprofile}
# shellcheck disable=SC2016  # literal Dockerfile lines
printf '%s\n' 'ARG CCD2_FROM' 'FROM ${CCD2_FROM}' > "$CONTRACT_DIR/Dockerfile"
echo 'echo entry' > "$CONTRACT_DIR/entrypoint.sh"
printf '%s\n' 'description=Core one' "from=$FROM_IMG" 'cmd=/bin/bash' > "$CORES_DIR/c1/core.conf"
echo 'from=debian:trixie-slim' > "$CORES_DIR/short/core.conf"
echo 'from=docker.io/library/debian' > "$CORES_DIR/untagged/core.conf"
echo 'description=No image' > "$CORES_DIR/nofrom/core.conf"
echo "from=$FROM_IMG" > "$CORES_DIR/withdf/core.conf"
echo 'FROM x' > "$CORES_DIR/withdf/Dockerfile"
# shellcheck disable=SC2016  # a literal Dockerfile line
for k in k1 k2 k3 kdup; do echo 'FROM ${CCD2_BASE_IMAGE}' > "$KITS_DIR/$k/Dockerfile"; done
printf '%s\n' 'description=Kit one' 'features=uv' 'env=K1=1' > "$KITS_DIR/k1/kit.conf"
printf '%s\n' 'requires=k1' 'features=venv' 'volume={project}-k2:/k2' > "$KITS_DIR/k2/kit.conf"
printf '%s\n' 'requires=uv' 'requires=k2' > "$KITS_DIR/k3/kit.conf"
echo 'description=No Dockerfile' > "$KITS_DIR/knodf/kit.conf"
printf '%s\n' 'description=Dup' 'memory=2g' > "$KITS_DIR/kdup/kit.conf"
printf '%s\n' 'description=Root' 'core=c1' 'kits=k1' 'features=firewall' > "$PROFILES_DIR/root/profile.conf"
printf '%s\n' 'base=root' 'kits=k2' 'kits=k3' 'requires=zsh' > "$PROFILES_DIR/mid/profile.conf"
# shellcheck disable=SC2016  # a literal Dockerfile line
echo 'FROM ${CCD2_BASE_IMAGE}' > "$PROFILES_DIR/mid/Dockerfile"
printf '%s\n' 'description=Leaf' 'base=mid' 'kits=kdup' 'cmd=claude' 'requires=zsh git' 'memory=1g' > "$PROFILES_DIR/leaf/profile.conf"
echo 'base=loop2' > "$PROFILES_DIR/loop1/profile.conf"
echo 'base=loop1' > "$PROFILES_DIR/loop2/profile.conf"
echo 'cmd=x' > "$PROFILES_DIR/orphan/profile.conf"
printf '%s\n' 'core=c1' 'base=root' > "$PROFILES_DIR/both/profile.conf"
echo 'core=nope' > "$PROFILES_DIR/badcore/profile.conf"
printf '%s\n' 'core=c1' 'kits=nope' > "$PROFILES_DIR/badkit/profile.conf"
printf '%s\n' 'core=c1' 'kits=knodf' > "$PROFILES_DIR/nodfkit/profile.conf"
printf '%s\n' 'base=root' 'kits=kdup k1' > "$PROFILES_DIR/dup/profile.conf"
printf '%s\n' 'core=c1' 'kits=k2 k1' > "$PROFILES_DIR/order/profile.conf"
echo 'core=short' > "$PROFILES_DIR/shortcore/profile.conf"
echo 'core=untagged' > "$PROFILES_DIR/untaggedcore/profile.conf"
echo 'core=nofrom' > "$PROFILES_DIR/nofromcore/profile.conf"
echo 'core=withdf' > "$PROFILES_DIR/withdfcore/profile.conf"

assert_eq "names: profiles" \
    "badcore badkit both dup leaf loop1 loop2 mid nodfkit nofromcore order orphan root shortcore untaggedcore withdfcore" \
    "$(list_profile_names | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
assert_eq "names: cores"                   "c1 nofrom short untagged withdf" "$(list_names core | tr '\n' ' ' | sed 's/ $//')"
assert_eq "names: kits"                    "k1 k2 k3 kdup knodf" "$(list_names kit | tr '\n' ' ' | sed 's/ $//')"
assert_eq "chain: root"                    "root" "$(profile_chain root)"
assert_eq "chain: leaf"                    "root mid leaf" "$(profile_chain leaf)"
assert_fails "chain: unknown"      "unknown profile 'nope'" profile_chain nope
assert_fails "chain: available listed" "Available profiles: badcore" profile_chain nope
assert_fails "chain: not a profile" "unknown profile 'notaprofile'" profile_chain notaprofile
assert_fails "chain: bad name"     "unknown profile '../root'" profile_chain ../root
assert_fails "chain: cycle"        "base= chain longer than" profile_chain loop1
mkdir -p "$PROFILES_DIR/broken" && echo 'base=nope' > "$PROFILES_DIR/broken/profile.conf"
assert_fails "chain: unknown base" "unknown profile 'nope'" profile_chain broken
rm -r "$PROFILES_DIR/broken"
assert_fails "chain: neither core nor base" "profile 'orphan' has neither core= nor base=" profile_chain orphan
assert_fails "chain: core and base"  "profile 'both': core= and base= exclude each other" profile_chain both
assert_fails "chain: unknown core"   "unknown core 'nope'" profile_chain badcore
assert_fails "chain: unknown kit"    "unknown kit 'nope'" profile_chain badkit
assert_fails "chain: available kits" "Available kits: k1 k2 k3 kdup knodf" profile_chain badkit
assert_fails "chain: kit without Dockerfile" "kit 'knodf' has no Dockerfile" profile_chain nodfkit
assert_fails "chain: core without from=" "core 'nofrom' has no from=" profile_chain nofromcore
assert_fails "chain: core with Dockerfile" "core 'withdf' has a Dockerfile" profile_chain withdfcore
assert_fails "chain: short image name" "from= expects a fully qualified image with tag or digest, got 'debian:trixie-slim'" \
    profile_chain shortcore
assert_fails "chain: untagged image" "got 'docker.io/library/debian'" profile_chain untaggedcore
for img in localhost/ccd2-x:1 quay.io:443/a/b:v1.2 "docker.io/library/node@sha256:$(printf '%064d' 0)" \
    "ghcr.io/o/i:t@sha256:$(printf '%064d' 1)"; do
    validate_core c1 "from=$img" > /dev/null 2>&1
    assert_eq "from: valid image $img" "0" "$?"
done
echo 'from=x' > "$TMP/from.conf"
echo 'cmd=x' > "$TMP/cmd.conf"
assert_fails "conf: from= not a profile key" "unknown key 'from'" conf_read "$TMP/from.conf" "$PROFILE_KEYS"
assert_fails "conf: cmd= not a kit key" "unknown key 'cmd'" conf_read "$TMP/cmd.conf" "$KIT_KEYS"
assert_eq "conf_list: all lines"           "a b c" "$(conf_list $'kits=a b\nother=x\nkits=c' kits)"
assert_eq "conf_list: none"                "" "$(conf_list 'other=x' kits)"

# expand_steps: core, then per profile its kits and own Dockerfile
expand_steps "root mid leaf"
assert_eq "steps: kinds"                   "core kit kit kit profile kit" "${step_kinds[*]}"
assert_eq "steps: names"                   "c1 k1 k2 k3 mid kdup" "${step_names[*]}"
assert_eq "steps: kits so far"             "|k1|k1 k2|k1 k2 k3|k1 k2 k3|k1 k2 k3 kdup" \
    "$(IFS='|'; echo "${step_kits[*]}")"
expand_steps "root"
assert_eq "steps: root only"               "c1 k1" "${step_names[*]}"
assert_fails "steps: requires order"  "kit 'k2' requires 'k1', which no kit before it provides (profile 'order')" \
    expand_steps order
assert_fails "steps: requires hint"   "List a kit that provides 'k1' before 'k2'" expand_steps order
assert_fails "steps: kit twice"       "profile 'dup': kit 'k1' is already in the chain (k1 kdup)" \
    expand_steps "root dup"
printf '%s\n' 'base=root' 'kits=k3' > "$PROFILES_DIR/order/profile.conf"
# k3 requires uv (a feature of k1: provided) and k2 (missing)
assert_fails "steps: feature counts, kit missing" "kit 'k3' requires 'k2'" expand_steps "root order"
printf '%s\n' 'core=c1' 'kits=k2 k1' > "$PROFILES_DIR/order/profile.conf"

reset_conf
load_profile_chain "root mid leaf"
assert_eq "load chain: cmd core, then leaf" "claude" "$cfg_cmd"
assert_eq "load chain: kit + profile features in step order" "uv firewall venv" "$cfg_features"
assert_eq "load chain: requires appended, deduped" "k1 uv k2 zsh git" "$cfg_requires"
assert_eq "load chain: kit env"            "K1=1" "${cfg_envs[*]}"
assert_eq "load chain: kit volume"         "{project}-k2:/k2" "${cfg_volumes[*]}"
reset_conf
load_profile_chain "root"
assert_eq "load chain: cmd from core"      "/bin/bash" "$cfg_cmd"
assert_fails "requires: bad name" "src: requires expects capability names ([a-z0-9_-]), got 'Zsh!'" \
    apply_conf 'requires=Zsh!' src

assert_eq "stack: leaf"                    "c1, kits: k1 k2 k3 kdup, Dockerfile: mid" "$(profile_stack leaf)"
assert_eq "stack: root"                    "c1, kits: k1" "$(profile_stack root)"
mkdir "$PROFILES_DIR/cmdprof"
printf '%s\n' core=c1 'cmd=/usr/bin/claude --x /y' > "$PROFILES_DIR/cmdprof/profile.conf"
assert_eq "cmd: from profile, no directory" "claude --x /y" "$(profile_cmd cmdprof)"
rm -r "$PROFILES_DIR/cmdprof"
assert_eq "cmd: from core"                 "bash" "$(profile_cmd root)"
out="$(print_profiles)"
assert_contains "list: profile"            "$(printf '  %-18s %s' root Root)
$(printf '  %-18s %s' '' 'starts: bash')" "$out"
assert_contains "list: invalid profile"    "invalid: kit 'k2' requires 'k1'" "$out"
assert_not_contains "list: no cores"       "Core one" "$out"
assert_not_contains "list: no kits"        "Kit one" "$out"
assert_not_contains "list: no stack"       "kits: k1" "$out"
assert_contains "list: --details hint"     "ccd profiles --details" "$out"
out="$(print_profile_details)"
assert_contains "details: cores heading"      "Cores (an upstream image plus the ccd contract" "$out"
assert_contains "details: core"               "$(printf '  %-18s %s' c1 'Core one')" "$out"
assert_contains "details: core from"          "from: $FROM_IMG" "$out"
assert_contains "details: kit"                "$(printf '  %-18s %s' k1 'Kit one')" "$out"
assert_contains "details: kit no description" "$(printf '  %-18s %s' k2 '(no description)')" "$out"
assert_contains "details: kit features, requires" "features: venv, requires: k1" "$out"
assert_contains "details: kit requires only"  "requires: uv k2" "$out"
assert_contains "details: kit memory"         "$(printf '  %-18s %s' '' 'memory: 2g')" "$out"
assert_contains "details: profile memory"     "$(printf '  %-18s %s' '' 'memory: 1g')" "$out"
reset_conf
load_profile_chain "root mid leaf"
assert_eq "load chain: memory, highest of kit and profile" "2048|$KITS_DIR/kdup/kit.conf" \
    "$cfg_memory_mib|$cfg_memory_origin"
assert_contains "details: profile"            "$(printf '  %-18s %s' root Root)" "$out"
assert_contains "details: profile base"       "based on: mid" "$out"
assert_contains "details: profile stack"      "c1, kits: k1 k2 k3 kdup, Dockerfile: mid" "$out"
assert_contains "details: invalid profile"    "invalid: kit 'k2' requires 'k1'" "$out"

# step_hash
h_c1="$(step_hash core c1 "")"
assert_eq "hash: stable"                   "$h_c1" "$(step_hash core c1 "")"
assert_eq "hash: parent changes it"        "no" "$([[ "$(step_hash core c1 other)" == "$h_c1" ]] && echo yes || echo no)"
touch "$CORES_DIR/c1/.DS_Store" "$CONTRACT_DIR/.DS_Store"
assert_eq "hash: dotfiles ignored"         "$h_c1" "$(step_hash core c1 "")"
echo '# changed' >> "$CONTRACT_DIR/entrypoint.sh"
assert_eq "hash: contract/ changes a core" "no" "$([[ "$(step_hash core c1 "")" == "$h_c1" ]] && echo yes || echo no)"
h_k1_before="$(step_hash kit k1 "$h_c1")"
echo 'echo entry' > "$CONTRACT_DIR/entrypoint.sh"
assert_eq "hash: contract/ not hashed for a kit" "$h_k1_before" "$(step_hash kit k1 "$h_c1")"
sed -i.bak "s|^from=.*|from=docker.io/library/debian:trixie|" "$CORES_DIR/c1/core.conf"
rm -f "$CORES_DIR/c1/core.conf.bak"
assert_eq "hash: from= changes it"         "no" "$([[ "$(step_hash core c1 "")" == "$h_c1" ]] && echo yes || echo no)"
printf '%s\n' 'description=Core one' "from=$FROM_IMG" 'cmd=/bin/bash' > "$CORES_DIR/c1/core.conf"
assert_eq "hash: restored"                 "$h_c1" "$(step_hash core c1 "")"
mkdir -p "$PROFILES_DIR/k1" && cp "$KITS_DIR/k1/"* "$PROFILES_DIR/k1/"
assert_eq "hash: kind is part of it"       "no" \
    "$([[ "$(step_hash profile k1 "$h_c1")" == "$(step_hash kit k1 "$h_c1")" ]] && echo yes || echo no)"
rm -r "$PROFILES_DIR/k1"

# check_no_cr: the files step_hash reads, with LF only
check_no_cr core c1; assert_eq "no CR: fixture core and contract" "0" "$?"
printf 'a\r\n' > "$KITS_DIR/k2/x.sh"
assert_fails "no CR: kit file refused" "'$KITS_DIR/k2/x.sh' has Windows line endings (CR)" check_no_cr kit k2
# shellcheck disable=SC2016  # expanded by the inner bash
assert_fails "no CR: step_images_of refuses it" "has Windows line endings" \
    "$BASH" -c 'source "$1" && KITS_DIR="$2" CORES_DIR="$3" PROFILES_DIR="$4" CONTRACT_DIR="$5" &&
        expand_steps "root mid" && step_images_of' - "$CCD" "$KITS_DIR" "$CORES_DIR" "$PROFILES_DIR" "$CONTRACT_DIR"
mv "$KITS_DIR/k2/x.sh" "$KITS_DIR/k2/.x.sh"
check_no_cr kit k2; assert_eq "no CR: dotfiles ignored, as by step_hash" "0" "$?"
rm "$KITS_DIR/k2/.x.sh"
printf 'a\r\n' > "$CONTRACT_DIR/x.sh"
assert_fails "no CR: contract file refused for a core" "'$CONTRACT_DIR/x.sh' has Windows line endings" check_no_cr core c1
check_no_cr kit k1; assert_eq "no CR: contract not checked for a kit" "0" "$?"
rm "$CONTRACT_DIR/x.sh"

expand_steps "root mid"
step_images_of
h_k1="${step_hashes[1]}"
assert_eq "images: chained hashes"         "$h_c1 $h_k1" "${step_hashes[0]} $(step_hash kit k1 "$h_c1")"
assert_eq "images: names"                  "localhost/ccd2-core-c1:$h_c1 localhost/ccd2-kit-k1:$h_k1" \
    "${step_images[0]} ${step_images[1]}"
assert_eq "images: profile step"           "localhost/ccd2-profile-mid:${step_hashes[4]}" "${step_images[4]}"
assert_eq "images: run image is last"      "${step_images[4]}" "$run_image"
echo '# changed' >> "$KITS_DIR/k2/Dockerfile"
old_images=("${step_images[@]}")
step_images_of
assert_eq "images: kit change keeps earlier steps" "${old_images[0]} ${old_images[1]}" \
    "${step_images[0]} ${step_images[1]}"
assert_eq "images: kit change renames later steps" "no no no" \
    "$(for i in 2 3 4; do [[ "${step_images[$i]}" == "${old_images[$i]}" ]] && printf 'yes ' || printf 'no '; done | sed 's/ $//')"
# shellcheck disable=SC2016  # a literal Dockerfile line
echo 'FROM ${CCD2_BASE_IMAGE}' > "$KITS_DIR/k2/Dockerfile"
step_images_of

# plan_builds (podman stubbed: STUB_IMAGES = the images that exist)
# shellcheck disable=SC2317  # called indirectly by needs_rebuild
podman() {
    [[ "$1 $2" == "image exists" && " ${STUB_IMAGES:-} " == *" $3 "* ]]
}
STUB_IMAGES=""
built_images=""
plan_builds false
assert_eq "plan: builds all, in order"     "0 1 2 3 4" "${build_steps[*]}"
STUB_IMAGES="${step_images[*]}"
plan_builds false
assert_eq "plan: up to date -> no builds"  "0" "${#build_steps[@]}"
plan_builds true
assert_eq "plan: --rebuild -> all"         "0 1 2 3 4" "${build_steps[*]}"
STUB_IMAGES="${STUB_IMAGES/${step_images[2]}/${step_images[2]}0}"
plan_builds false
assert_eq "plan: missing step only"        "2" "${build_steps[*]}"
STUB_IMAGES="${step_images[*]}"
echo '# changed' >> "$KITS_DIR/k2/kit.conf"
plan_builds false
assert_eq "plan: kit.conf change -> kit and later steps" "2 3 4" "${build_steps[*]}"
STUB_IMAGES="$STUB_IMAGES ${step_images[*]}"
plan_builds false
assert_eq "plan: kit.conf change builds once" "0" "${#build_steps[@]}"
built_images="${step_images[0]} ${step_images[1]}"
plan_builds true
assert_eq "plan: built in this run skipped" "2 3 4" "${build_steps[*]}"
built_images=""
unset STUB_IMAGES

# build_image (podman stubbed: prints its arguments)
# shellcheck disable=SC2317  # called indirectly by build_image
podman() { printf '[%s] ' "$@"; }
out="$(TZ=UTC USER=tester build_image core c1 h1 false "" "" true)"
assert_contains "build: core tag"          "[build] [-t] [localhost/ccd2-core-c1:h1] [--build-arg]" "$out"
assert_contains "build: core FROM"         "[--build-arg] [CCD2_FROM=$FROM_IMG]" "$out"
assert_contains "build: core TZ"           "[--build-arg] [TZ=UTC] [--build-arg] [CCD2_SRC_HASH=h1]" "$out"
assert_not_contains "build: core no host user" "HOST_USER" "$out"
assert_contains "build: core context contract/" "[CCD2_SRC_HASH=h1] [$CONTRACT_DIR]" "$out"
assert_not_contains "build: core no labels" "--label" "$out"
out="$(build_image kit k2 h2 true localhost/ccd2-kit-k1:h1 "k1 k2" true)"
assert_contains "build: kit no-cache, base" "[--no-cache] [--build-arg] [CCD2_BASE_IMAGE=localhost/ccd2-kit-k1:h1]" "$out"
assert_contains "build: kit labels" \
    "[--label] [ccd2.provides.k2=1] [--label] [ccd2.provides.venv=1] [--label] [ccd2.kits=k1 k2]" "$out"
assert_contains "build: kit context"       "[CCD2_SRC_HASH=h2] [$KITS_DIR/k2]" "$out"
assert_not_contains "build: kit no CCD2_FROM" "CCD2_FROM" "$out"
assert_not_contains "build: kit without claude no host user" "HOST_USER" "$out"
mkdir -p "$KITS_DIR/kclaude"
printf '%s\n' 'description=K' 'features=venv claude' > "$KITS_DIR/kclaude/kit.conf"
out="$(USER=tester build_image kit kclaude h2 false localhost/ccd2-kit-k1:h1 "k1 kclaude" true)"
assert_contains "build: claude kit gets host user" \
    "[--label] [ccd2.provides.claude=1] [--build-arg] [HOST_USER=tester] [--label] [ccd2.kits=k1 kclaude]" "$out"
rm -r "$KITS_DIR/kclaude"
out="$(build_image profile mid h3 false localhost/ccd2-kit-k3:h2 "k1 k2 k3" true)"
assert_contains "build: profile step"      "[-t] [localhost/ccd2-profile-mid:h3] [--build-arg] [CCD2_BASE_IMAGE=localhost/ccd2-kit-k3:h2]" "$out"
assert_contains "build: profile context"   "[CCD2_SRC_HASH=h3] [$PROFILES_DIR/mid]" "$out"
assert_not_contains "build: profile no labels" "--label" "$out"
# Extra CA certificates: the directory of ca/extra-ca.pem, for kits and profiles
assert_not_contains "build: no CA file, no mount" "$BUILD_CA_DIR" \
    "$(HOME="$TMP/ca-empty" CCD2_CACHE="" build_image kit k2 h2 false base "k1 k2" true)"
out="$(CCD2_CACHE="$TMP/ca-root" build_image kit k2 h2 false base "k1 k2" true)"
assert_contains "build: kit gets the CA dir" "[-v] [$TMP/ca-root/ca:$BUILD_CA_DIR:ro]" "$out"
out="$(opt_cache="$TMP/ca-root" CCD2_CACHE="" build_image profile mid h3 false base "k1" true)"
assert_contains "build: profile gets it, --cache" "[-v] [$TMP/ca-root/ca:$BUILD_CA_DIR:ro]" "$out"
assert_not_contains "build: core gets no CA dir" "$BUILD_CA_DIR" \
    "$(CCD2_CACHE="$TMP/ca-root" build_image core c1 h1 false "" "" true)"
# shellcheck disable=SC2329  # called by assert_fails
env_build_bad_ca() { CCD2_CACHE="$TMP/ca-bad" build_image kit k2 h2 false base "k1 k2" true; }
assert_fails "build: CA file without PEM stops" "no PEM certificate in '$TMP/ca-bad/ca/extra-ca.pem'" \
    env_build_bad_ca

# build_step: previous step's image as base, remembered as built
expand_steps "root mid"
step_images_of
built_images=""
out="$(build_step 1 false true; echo "|$built_images")"
assert_contains "build step: base is previous" "[CCD2_BASE_IMAGE=${step_images[0]}]" "$out"
assert_contains "build step: remembered"   "|${step_images[1]}" "$out"
out="$(build_step 0 false true)"
assert_contains "build step: core without base" "[CCD2_FROM=$FROM_IMG]" "$out"

# build_image quiet (default): one line, podman output only in the log
assert_eq "duration: seconds"              "5s" "$(format_duration 5)"
assert_eq "duration: minutes"              "1m 12s" "$(format_duration 72)"
mkdir "$TMP/buildlogs"
# shellcheck disable=SC2317  # called indirectly by build_image
podman() { echo "STEP 1/2: FROM x"; echo "STEP 2/2: RUN y" >&2; }
out="$(TMPDIR="$TMP/buildlogs" build_image kit k1 h1 false base "k1" 2>&1)"
assert_contains "build quiet: progress line" "Building image localhost/ccd2-kit-k1:h1 ... done (" "$out"
assert_not_contains "build quiet: no podman output" "STEP" "$out"
assert_eq "build quiet: log removed"       "" "$(ls "$TMP/buildlogs")"
# shellcheck disable=SC2317,SC2329  # called indirectly by build_image
podman() { echo "STEP 1/2: FROM x"; echo "Error: boom" >&2; return 1; }
quiet_build() { TMPDIR="$TMP/buildlogs" build_image kit k1 h1 false base "k1"; }
assert_fails "build quiet: failure shows log tail" "Error: boom" quiet_build
assert_fails "build quiet: failure names the kit" "image build for kit 'k1' failed" quiet_build
assert_fails "build quiet: failure names log" "Full log: $TMP/buildlogs/ccd2-build-kit-k1." quiet_build
assert_contains "build quiet: log kept on failure" "ccd2-build-kit-k1." "$(ls "$TMP/buildlogs")"

# check_contract (podman stubbed: STUB_CONTRACT = "user|workdir")
# shellcheck disable=SC2317,SC2329  # called indirectly by check_contract
podman() { [[ -n "${STUB_CONTRACT+x}" ]] || return 125; printf '%s\n' "$STUB_CONTRACT"; }
STUB_CONTRACT="node|/workspace"
check_contract img; assert_eq "contract: kept" "0" "$?"
STUB_CONTRACT="root|/workspace"
assert_fails "contract: root user" "image 'img' breaks the ccd contract: user|working dir is 'root|/workspace'" \
    check_contract img
assert_fails "contract: hint" "must end with USER node and WORKDIR /workspace" check_contract img
STUB_CONTRACT="node|/"
assert_fails "contract: working dir" "is 'node|/'" check_contract img
unset STUB_CONTRACT
assert_fails "contract: inspect fails" "cannot inspect image 'img'" check_contract img

# check_requires (podman stubbed: STUB_LABELS = the image's label names)
# shellcheck disable=SC2317  # called indirectly by image_label_names
podman() { [[ -n "${STUB_LABELS+x}" ]] || return 125; printf '%s \n' "$STUB_LABELS"; }
reset_conf
apply_conf $'features=uv venv\nrequires=zsh' t
STUB_LABELS="ccd2.src-hash ccd2.provides.uv ccd2.provides.venv ccd2.provides.zsh"
check_requires img prof; assert_eq "requires: all provided" "0" "$?"
STUB_LABELS="ccd2.src-hash ccd2.provides.uvx ccd2.provides.venv"
out="$( (check_requires img prof) 2>&1)"
assert_contains "requires: message"        "the image of profile 'prof' (img) lacks what the configuration needs:" "$out"
assert_contains "requires: missing feature" "  feature 'uv' needs label ccd2.provides.uv" "$out"
assert_contains "requires: missing requires=" "  requires=zsh needs label ccd2.provides.zsh" "$out"
assert_not_contains "requires: provided not listed" "venv" "$out"
STUB_LABELS=""
assert_fails "requires: no labels"   "feature 'uv' needs label" check_requires img prof
unset STUB_LABELS
assert_fails "requires: inspect fails" "cannot inspect image 'img'" check_requires img prof
reset_conf
check_requires img prof; assert_eq "requires: nothing needed -> no inspect" "0" "$?"
unset -f podman

# require_podman on macOS (uname and podman stubbed): STUB_INFO_RC = exit code
# of `podman info` (STUB_INFO_AFTER after a machine start), STUB_MACHINE_INFO =
# "name state" of the machine ("" = none), STUB_START_RC of the start
# shellcheck disable=SC2317  # called indirectly by require_podman
uname() { echo Darwin; }
# shellcheck disable=SC2317  # called indirectly by require_podman
podman() {
    echo "podman $*" >> "$TMP/machine.log"
    case "$1 ${2:-}" in
        "info "*)
            if [[ -f "$TMP/machine.started" ]]; then
                return "${STUB_INFO_AFTER:-0}"
            fi
            return "${STUB_INFO_RC:-0}"
            ;;
        "machine inspect") [[ -n "$STUB_MACHINE_INFO" ]] && echo "$STUB_MACHINE_INFO" ;;
        "machine start")
            touch "$TMP/machine.started"
            echo "start output"
            return "${STUB_START_RC:-0}"
            ;;
    esac
}
# machine_case <verbose>: runs require_podman, prints its output and rc
machine_case() {
    rm -f "$TMP/machine.log" "$TMP/machine.started"
    (require_podman "$1") 2>&1
    echo "rc=$?"
}
STUB_INFO_RC=0 STUB_MACHINE_INFO=""
out="$(machine_case false)"
assert_eq "machine: reachable, nothing else" "rc=0" "$out"
assert_eq "machine: reachable, no inspect" "podman info" "$(cat "$TMP/machine.log")"
STUB_INFO_RC=125 STUB_MACHINE_INFO="podman-machine-default stopped"
out="$(machine_case false)"
assert_contains "machine: stopped is started" "Starting podman machine podman-machine-default ... done (" "$out"
assert_contains "machine: stopped, rc 0"   "rc=0" "$out"
assert_not_contains "machine: output hidden" "start output" "$out"
assert_contains "machine: inspects the default machine" "podman machine inspect --format {{.Name}} {{.State}}" "$(cat "$TMP/machine.log")"
assert_contains "machine: starts it by name" "podman machine start podman-machine-default" "$(cat "$TMP/machine.log")"
out="$(machine_case true)"
assert_contains "machine: verbose streams" $'Starting podman machine podman-machine-default\nstart output' "$out"
STUB_START_RC=1 STUB_INFO_AFTER=125
out="$(machine_case false)"
assert_contains "machine: start failed"    "Starting podman machine podman-machine-default ... failed" "$out"
assert_contains "machine: start output shown" "start output" "$out"
assert_contains "machine: still unreachable" "podman is not reachable after starting the podman machine 'podman-machine-default'" "$out"
assert_contains "machine: restart hint" "Try: podman machine stop podman-machine-default; podman machine start podman-machine-default" "$out"
assert_contains "machine: failed, rc 1"    "rc=1" "$out"
STUB_INFO_AFTER=0
out="$(machine_case false)"
assert_contains "machine: start failed but another ccd started it" "rc=0" "$out"
STUB_START_RC=0
STUB_MACHINE_INFO="dev running"
out="$(machine_case false)"
assert_contains "machine: running but unreachable" "podman is not reachable, although the podman machine 'dev' runs" "$out"
assert_contains "machine: running, hint" "Try: podman machine stop dev; podman machine start dev" "$out"
assert_not_contains "machine: running is never restarted" "machine start" "$(cat "$TMP/machine.log")"
assert_not_contains "machine: running is never stopped" "machine stop" "$(cat "$TMP/machine.log")"
STUB_MACHINE_INFO=""
out="$(machine_case false)"
assert_contains "machine: none"            "podman is not reachable and there is no podman machine" "$out"
assert_contains "machine: none, hint"      "podman machine init && podman machine start" "$out"
assert_contains "machine: none, rc 1"      "rc=1" "$out"
# shellcheck disable=SC2317  # called indirectly by require_podman
uname() { echo Linux; }
STUB_MACHINE_INFO="podman-machine-default stopped"
out="$(machine_case false)"
assert_contains "machine: Linux never starts a machine" "rc=0" "$out"
assert_eq "machine: Linux, no podman info" "" "$(cat "$TMP/machine.log" 2>/dev/null)"
unset -f uname podman machine_case
unset STUB_INFO_RC STUB_INFO_AFTER STUB_MACHINE_INFO STUB_START_RC

# check_memory (podman stubbed: STUB_MEMTOTAL = MemTotal in bytes; the podman
# machine test stubbed: STUB_MACHINE = true|false)
assert_eq "format_gib: whole"     "4.0 GiB" "$(format_gib 4096)"
assert_eq "format_gib: rounds down" "1.8 GiB" "$(format_gib 1945)"
# shellcheck disable=SC2317  # called indirectly by uses_podman_machine
uname() { echo Darwin; }
uses_podman_machine; assert_eq "machine: macOS" "0" "$?"
# shellcheck disable=SC2317  # called indirectly by uses_podman_machine
uname() { echo Linux; }
uses_podman_machine; assert_eq "machine: Linux has none" "1" "$?"
unset -f uname
# shellcheck disable=SC2317  # called indirectly by check_memory
podman() { echo "podman $*" >&2; }
reset_conf
assert_eq "memory check: nothing asked -> no podman" "" "$( (check_memory prof) 2>&1)"
# shellcheck disable=SC2317  # called indirectly by check_memory
podman() {
    [[ "$*" == "info --format {{.Host.MemTotal}}" && -n "${STUB_MEMTOTAL+x}" ]] || return 125
    printf '%s\n' "$STUB_MEMTOTAL"
}
# check_memory in a subshell, machine test stubbed by STUB_MACHINE; stdout+stderr
memory_check() {
    (
        # shellcheck disable=SC2317  # called indirectly by check_memory
        uses_podman_machine() { [[ "$STUB_MACHINE" == true ]]; }
        check_memory prof
    ) 2>&1
}
apply_conf 'memory=4g' /k/kit.conf
STUB_MACHINE=true
STUB_MEMTOTAL=$((2040 * 1048576))
out="$(memory_check)"; rc=$?
assert_eq "memory check: never dies" "0" "$rc"
assert_contains "memory check: warning" \
    "Warning: profile 'prof' wants 4.0 GiB of memory (memory= in /k/kit.conf), podman has 1.9 GiB." "$out"
assert_contains "memory check: machine fix" \
    "  podman machine stop && podman machine set --memory 4096 && podman machine start" "$out"
STUB_MACHINE=false
out="$(memory_check)"
assert_contains "memory check: host note" "The host has less memory than that" "$out"
assert_not_contains "memory check: no machine fix on a host" "podman machine" "$out"
STUB_MEMTOTAL=$((3891 * 1048576))
assert_eq "memory check: 4 GiB VM reports less, no warning" "" "$(memory_check)"
STUB_MEMTOTAL=$((8192 * 1048576))
assert_eq "memory check: enough" "" "$(memory_check)"
STUB_MEMTOTAL=lots
assert_eq "memory check: not a number -> silent" "" "$(memory_check)"
unset STUB_MEMTOTAL
out="$(memory_check)"; rc=$?
assert_eq "memory check: podman info fails -> silent" "0|" "$rc|$out"
unset STUB_MACHINE
unset -f podman memory_check
reset_conf

# run_container: -t only with a terminal on stdin and stdout
# shellcheck disable=SC2016  # expanded by the inner bash
tty_probe='source "$1"; podman() { printf "[%s] " "$@"; }; run_container img ccd2-x /p /w "" web'
assert_contains "run: -i without a terminal" "[-i] [--name]" "$("$BASH" -c "$tty_probe" - "$CCD" < /dev/null)"
assert_contains "run: CCD2_PROFILE" "[-e] [CCD2_PROJECT_DIR=/w] [-e] [CCD2_PROFILE=web]" "$("$BASH" -c "$tty_probe" - "$CCD" < /dev/null)"
if script -qec true /dev/null > /dev/null 2>&1; then
    assert_contains "run: -it with a terminal" "[-it] [--name]" \
        "$(script -qec "'$BASH' -c '$tty_probe' - '$CCD'" /dev/null < /dev/null)"
else
    echo "skipped: run_container with a terminal (needs util-linux script)"
fi

# feature_args
reset_conf
apply_conf $'features=uv venv playwright firewall podman\nvolume={project}-gradle:/home/node/.gradle\nenv=K=v w' t
run_args=()
feature_args ccd2-app "/uv dir" "/workspace/My App"
assert_eq "features: all args" \
    "-e|UV_LINK_MODE=symlink|-v|/uv dir:/home/node/.cache/uv|-v|ccd2-app-venv:/workspace/My App/.venv|-v|ccd2-playwright:/ms-playwright|--cap-add|NET_ADMIN|--cap-add|NET_RAW|--security-opt|unmask=ALL|--device|/dev/net/tun|-v|ccd2-app-gradle:/home/node/.gradle|-e|K=v w" \
    "$(IFS='|'; echo "${run_args[*]}")"
reset_conf
run_args=()
feature_args ccd2-app "" /workspace/app
assert_eq "features: none -> no args"      "0" "${#run_args[@]}"
reset_conf
apply_conf 'features=claude' t
run_args=()
HOME="/h o" feature_args ccd2-app "" /workspace/app
assert_eq "features: claude" \
    "-e|CLAUDE_CONFIG_DIR=/home/node/.claude|-v|/h o/.claude:/home/node/.claude|-v|ccd2-claude-install:/home/node/.local/share/claude|-v|ccd2-claude-state:/home/node/.local/state/claude" \
    "$(IFS='|'; echo "${run_args[*]}")"

PROFILES_DIR="$REAL_PROFILES_DIR"
CORES_DIR="$REAL_CORES_DIR"
KITS_DIR="$REAL_KITS_DIR"
CONTRACT_DIR="$REAL_CONTRACT_DIR"

# ---------------------------------------------------------------------------
# The shipped cores, kits and profiles are valid
# ---------------------------------------------------------------------------
for p in $(list_profile_names); do
    (profile_chain "$p" > /dev/null && expand_steps "$(profile_chain "$p")") 2> "$TMP/err"
    assert_eq "shipped profile $p is valid" "" "$(cat "$TMP/err")"
done
for k in $(list_names kit); do
    assert_eq "shipped kit $k has a Dockerfile" "yes" "$([[ -f "$KITS_DIR/$k/Dockerfile" ]] && echo yes)"
    assert_eq "shipped kit $k ends as node in /workspace" "USER node|WORKDIR /workspace" \
        "$(grep -E '^(USER|WORKDIR) ' "$KITS_DIR/$k/Dockerfile" | tail -n 2 | sort | tr '\n' '|' | sed 's/|$//')"
    assert_not_contains "shipped kit $k: labels come from ccd" "ccd2.provides" "$(cat "$KITS_DIR/$k/Dockerfile")"
done
assert_eq "shipped: shellcheck in agent-essentials" "yes" \
    "$(grep -q shellcheck "$KITS_DIR/agent-essentials/Dockerfile" && echo yes)"
for p in claude-minimal python bach-current web; do
    assert_contains "shipped: $p has agent-essentials" "agent-essentials" "$(profile_stack "$p")"
    assert_contains "shipped: $p has git" " git" "$(profile_stack "$p")"
done
assert_eq "shipped: minimal has no kits" "core-slim, kits: (none)" "$(profile_stack minimal)"
assert_eq "shipped: psdev is the PowerShell development profile" \
    "core-dev, kits: agent-essentials git zsh powershell markdown firewall claude" "$(profile_stack psdev)"
assert_eq "shipped: scriptdev is psdev plus bash 3.2" \
    "$(profile_stack psdev) bash32" "$(profile_stack scriptdev)"
assert_eq "shipped: ccd2dev is scriptdev plus podman" \
    "$(profile_stack scriptdev) podman" "$(profile_stack ccd2dev)"
for p in $(list_profile_names); do
    if [[ "$p" != ccd2dev ]]; then
        assert_not_contains "shipped: $p has no podman" " podman" "$(profile_stack "$p")"
    fi
done
assert_contains "shipped: podman kit keeps its storage per project" \
    "volume={project}-podman:/home/node/.local/share/containers" "$(cat "$KITS_DIR/podman/kit.conf")"

# The podman kit's start hook: one container at a time per volume. It runs in the
# container only, so with its bash. The stub setsid tells the lock holder's pid.
PODMAN_HOOK="$KITS_DIR/podman/40-podman-lock.required.sh"
if command -v flock > /dev/null 2>&1; then
    mkdir -p "$TMP/podman-hook/bin" "$TMP/podman-hook/home/.local/share/containers"
    # shellcheck disable=SC2016  # expanded by the stub
    printf '%s\n' '#!/bin/bash' 'echo $$ > "$HOLDER_PID"' 'exec "$@"' > "$TMP/podman-hook/bin/setsid"
    chmod +x "$TMP/podman-hook/bin/setsid"
    run_podman_hook() {
        HOME="$1" HOLDER_PID="$TMP/podman-hook/pid" PATH="$TMP/podman-hook/bin:$PATH" \
            bash "$PODMAN_HOOK" 2>&1
        echo "rc=$?"
    }
    assert_eq "podman hook: first container" "rc=0" "$(run_podman_hook "$TMP/podman-hook/home")"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if [[ -s "$TMP/podman-hook/pid" ]]; then break; fi
        sleep 0.2
    done
    holder="$(cat "$TMP/podman-hook/pid")"
    out="$(run_podman_hook "$TMP/podman-hook/home")"
    assert_contains "podman hook: second container refused" "rc=1" "$out"
    assert_contains "podman hook: says why" "another container of this project is running" "$out"
    kill "$holder"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if ! kill -0 "$holder" 2>/dev/null; then break; fi
        sleep 0.2
    done
    rm "$TMP/podman-hook/pid"
    assert_eq "podman hook: free after the first ended" "rc=0" "$(run_podman_hook "$TMP/podman-hook/home")"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if [[ -s "$TMP/podman-hook/pid" ]]; then break; fi
        sleep 0.2
    done
    kill "$(cat "$TMP/podman-hook/pid")"
    out="$(run_podman_hook "$TMP/podman-hook/missing")"
    assert_contains "podman hook: no storage directory" "cannot write to" "$out"
    assert_contains "podman hook: no storage directory, exit 1" "rc=1" "$out"
else
    echo "skipped: podman hook (needs util-linux flock)"
fi
assert_eq "shipped: bash32 kit pins the commit" "1" \
    "$(grep -cE '^ARG BASH32_COMMIT=[0-9a-f]{40}$' "$KITS_DIR/bash32/Dockerfile")"
assert_eq "shipped: bash32 kit installs only bash-3.2, never as bash" \
    "COPY --from=build --chmod=755 /tmp/bash-3.2 /usr/local/bin/bash-3.2" \
    "$(sed -n '/^FROM /h; /^FROM /!H; ${ g; p; }' "$KITS_DIR/bash32/Dockerfile" | grep -E '^COPY |ln -s|install -m')"
assert_eq "shipped: web is the web development profile" \
    "core-dev, kits: agent-essentials git zsh markdown web playwright firewall claude" "$(profile_stack web)"
# Pinned downloads, read by the kit's build and by lib/windows/prepare-offline.ps1:
# download=<name> <arch> <file> <sha256> <url>
for f in "$KITS_DIR"/*/downloads.conf; do
    assert_eq "shipped: $(basename "$(dirname "$f")")/downloads.conf is well-formed" "" \
        "$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$f" |
            grep -vE '^download=[A-Za-z0-9_-]+ (amd64|arm64|all) [A-Za-z0-9._-]+ [0-9a-f]{64} https://[^ ]+$')"
done
assert_contains "shipped: claude kit installs only missing packages" "if [ -n \"\$missing\" ]; then" \
    "$(cat "$KITS_DIR/claude/Dockerfile")"
assert_not_contains "shipped: contract installs no packages" "apt-get" "$(cat "$CONTRACT_DIR/Dockerfile")"
assert_eq "shipped: no agent in the contract" "" "$(grep -rni claude "$CONTRACT_DIR")"
assert_contains "shipped: claude kit installs what it uses" " bash curl ca-certificates procps; " \
    "$(tr '\n' ' ' < "$KITS_DIR/claude/Dockerfile")"
for p in claude-minimal python bach-current web; do
    assert_contains "shipped: $p has claude" " claude" "$(profile_stack "$p")"
done
for p in claude-minimal python bach-current psdev web; do
    assert_contains "shipped: $p has markdown" " markdown " "$(profile_stack "$p")"
done
assert_contains "shipped: rumdl pinned in the markdown kit" "ARG RUMDL_VERSION=" "$(cat "$KITS_DIR/markdown/Dockerfile")"
assert_contains "shipped: markdown kit checks rumdl's sha256" "sha256sum -c" "$(cat "$KITS_DIR/markdown/Dockerfile")"
for a in PNPM_VERSION TYPESCRIPT_VERSION TYPESCRIPT_LANGUAGE_SERVER_VERSION; do
    assert_contains "shipped: web kit pins $a" "ARG $a=" "$(cat "$KITS_DIR/web/Dockerfile")"
done
assert_eq "shipped: web kit starter files are in the image" \
    "COPY ccd2-web-init /usr/local/bin/|COPY starter/ /usr/local/share/ccd2/web-starter/" \
    "$(grep '^COPY ' "$KITS_DIR/web/Dockerfile" | tr '\n' '|' | sed 's/|$//')"
assert_eq "shipped: web hook scripts are executable" "yes" \
    "$(for f in "$KITS_DIR"/web/ccd2-web-init "$KITS_DIR"/web/starter/claude/hooks/*.sh; do
        [[ -x $f ]] || echo "$f"; done | grep -q . || echo yes)"
assert_eq "shipped: web hooks in settings.json exist" \
    "verify.sh" \
    "$(grep -o 'hooks/[a-z-]*\.sh' "$KITS_DIR/web/starter/claude/settings.json" | sed 's#hooks/##' | sort | tr '\n' ' ' | sed 's/ $//')"
assert_eq "shipped: web hook scripts all referenced" "verify.sh" \
    "$(cd "$KITS_DIR/web/starter/claude/hooks" && printf '%s ' *.sh | sed 's/ $//')"

# The web kit's Stop hook runs the checks only if something changed since the
# last pass. Fixed old times: the result does not depend on the clock.
if command -v jq > /dev/null; then
    WV="$TMP/web verify"
    mkdir -p "$WV/bin" "$WV/project/src" "$WV/project/node_modules/.cache/ccd2-web"
    # shellcheck disable=SC2016  # for the stub to expand
    printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$PNPM_LOG"' 'exit "${PNPM_RC:-0}"' > "$WV/bin/pnpm"
    chmod +x "$WV/bin/pnpm"
    echo '{"scripts":{"verify":"true"}}' > "$WV/project/package.json"
    # All files and directories are older than the last pass
    web_verify_passed() {
        touch "$WV/project/src/a.ts" "$WV/project/src/b.ts"
        find "$WV/project" -exec touch -t 202001010000 {} +
        touch -t 202001020000 "$WV/project/node_modules/.cache/ccd2-web/verify-passed"
        rm -f "$WV/log"
    }
    run_web_verify() {
        echo '{"stop_hook_active":false}' | PNPM_LOG="$WV/log" PATH="$WV/bin:$PATH" \
            CLAUDE_PROJECT_DIR="$WV/project" bash "$KITS_DIR/web/starter/claude/hooks/verify.sh" 2> "$WV/err"
        echo "rc=$? $(cat "$WV/log" 2>/dev/null)"
    }
    web_verify_passed
    assert_eq "web verify: nothing changed, no run" "rc=0 " "$(run_web_verify)"
    web_verify_passed
    echo 1 > "$WV/project/src/a.ts"
    assert_eq "web verify: file changed" "rc=0 run verify" "$(run_web_verify)"
    web_verify_passed
    rm "$WV/project/src/b.ts"
    assert_eq "web verify: file only deleted" "rc=0 run verify" "$(run_web_verify)"
    web_verify_passed
    touch "$WV/project/node_modules/new"
    assert_eq "web verify: generated files do not count" "rc=0 " "$(run_web_verify)"
    web_verify_passed
    echo 2 > "$WV/project/src/a.ts"
    assert_eq "web verify: failure sends Claude back" "rc=2 run verify" "$(PNPM_RC=1 run_web_verify)"
    assert_contains "web verify: failure says why" "failed (attempt 1 of 3)" "$(cat "$WV/err")"
else
    echo "skipped: the web kit's verify.sh (needs jq)"
fi
assert_eq "shipped: rumdl only in the markdown kit" "" "$(grep -rl rumdl "$KITS_DIR" | grep -v "/markdown/")"
for d in .claude .local/share/claude .local/state/claude; do
    assert_contains "shipped: claude kit mount point $d" "/home/node/$d" \
        "$(sed -n '/^USER node/,$p' "$KITS_DIR/claude/Dockerfile" | grep -v '^#')"
done
assert_contains "shipped: ccy in the claude kit" "alias ccy=" "$(cat "$KITS_DIR/claude/20-claude.zsh")"
assert_contains "shipped: ccy for bash in the claude kit" \
    "\"alias ccy='claude --dangerously-skip-permissions'\" >> /etc/bash.bashrc" \
    "$(tr -s ' \\\n' ' ' < "$KITS_DIR/claude/Dockerfile")"
assert_contains "shipped: claude kit names ccy in the banner" "banner=Skip permissions: ccy " \
    "$(cat "$KITS_DIR/claude/kit.conf")"
assert_not_contains "shipped: no ccy in the zsh kit" "ccy" "$(cat "$KITS_DIR/zsh/"*)"
# shellcheck disable=SC2016  # literal text of the Dockerfile
assert_contains "shipped: contract keeps bash history in the volume, without space-led commands" \
    'if [ "$EUID" = 1000 ]; then HISTFILE=/commandhistory/.bash_history; HISTCONTROL=ignoreboth; fi' "$(cat "$CONTRACT_DIR/Dockerfile")"
assert_contains "shipped: zsh kit keeps zsh history in the volume, without space-led commands" \
    $'\nHISTFILE=/commandhistory/.zsh_history\nunsetopt share_history\nsetopt inc_append_history hist_ignore_space' \
    "$(cat "$KITS_DIR/zsh/10-ccd2.zsh")"
assert_eq "shipped: HISTFILE is never exported (bash and zsh formats differ)" "" \
    "$(grep -rnE '(export|ENV|env=)[[:space:]]*HISTFILE' "$CONTRACT_DIR" "$CORES_DIR" "$KITS_DIR" "$PROFILES_DIR")"
assert_contains "shipped: git and less in the git kit" " git less " "$(cat "$KITS_DIR/git/Dockerfile")"
assert_contains "shipped: procps in agent-essentials" " procps " "$(cat "$KITS_DIR/agent-essentials/Dockerfile")"
assert_contains "shipped: tmux in agent-essentials" " tmux " "$(cat "$KITS_DIR/agent-essentials/Dockerfile")"
assert_contains "shipped: agent-essentials installs tmux.conf" "tmux.conf /etc/tmux.conf" \
    "$(grep '^COPY ' "$KITS_DIR/agent-essentials/Dockerfile")"
# A login bash would reset PATH (/etc/profile)
assert_contains "shipped: tmux starts non-login shells" \
    "set -g default-command 'exec \"\${SHELL:-/bin/bash}\"'" "$(cat "$KITS_DIR/agent-essentials/tmux.conf")"
assert_not_contains "shipped: bach-current has tmux from agent-essentials" "tmux" \
    "$(cat "$PROFILES_DIR/bach-current/Dockerfile")"

# ---------------------------------------------------------------------------
# Site settings and firewall profiles (fixture site dirs, the real kits)
# ---------------------------------------------------------------------------
SITE_DIR="$TMP/site"
mkdir -p "$SITE_DIR/firewall"
assert_eq "site: none -> no lines"        "" "$(read_site)"
printf '%s\n' 'env=A=1' 'firewall=corp' 'token-env=T' > "$SITE_DIR/site.conf"
assert_eq "site: lines"                   $'env=A=1\nfirewall=corp\ntoken-env=T' "$(read_site)"
echo 'mount=x' > "$SITE_DIR/site.conf"
assert_fails "site: project key refused"  "$SITE_DIR/site.conf:1: unknown key 'mount'" read_site
rm "$SITE_DIR/site.conf"

# check_platform: Windows shells (uname stubbed) are refused
for os in MINGW64_NT-10.0-19045 MSYS_NT-10.0 CYGWIN_NT-10.0; do
    # shellcheck disable=SC2317,SC2329  # called indirectly by check_platform
    uname() { echo "$os"; }
    assert_fails "platform: $os refused" "ccd runs on Linux and macOS, not in Git Bash, MSYS2 or Cygwin." check_platform
    assert_fails "platform: $os hint"    'On Windows use ccd.ps1 (bin\ccd.cmd) from PowerShell, see docs/windows.md.' check_platform
done
for os in Linux Darwin; do
    # shellcheck disable=SC2317,SC2329  # called indirectly by check_platform
    uname() { echo "$os"; }
    assert_eq "platform: $os ok" "" "$(check_platform 2>&1)"
done
unset -f uname
unset os

# firewall_file: only site profiles, none built into the kit
assert_fails "fw file: no built-in home"  "src: unknown firewall profile 'home'" firewall_file home src
echo 'description=Corp' > "$SITE_DIR/firewall/corp.conf"
assert_eq "fw file: site"                 "$SITE_DIR/firewall/corp.conf" "$(firewall_file corp x)"
assert_fails "fw file: unknown"           "src: unknown firewall profile 'nope'" firewall_file nope src
assert_fails "fw file: unknown lists known" "Known: corp off" firewall_file nope src
assert_fails "fw file: unknown names the examples" "(examples: site.examples/home/firewall/, site.examples/company/firewall/)" firewall_file nope src
assert_fails "fw file: bad name"          "src: firewall expects a profile name ([a-z0-9_-]) or off, got '../x'" firewall_file ../x src

# check_firewall_allow: as init-firewall.sh's add_allow
for v in example.com example.com:22 10.0.0.0/8 10.0.0.1:8443 2001:db8::1 2001:db8::/32 '[2001:db8::/32]:22' a_b.example; do
    check_firewall_allow "$v" src; assert_eq "allow ok: $v" "0" "$?"
done
assert_fails "allow: colon without port"  "src: expected <target>[:<port>], got 'host:abc'" check_firewall_allow host:abc src
assert_fails "allow: bad host"            "src: not a host name, IPv4 or IPv6 address: 'bad host'" check_firewall_allow 'bad host' src
assert_fails "allow: port 0"              "src: port must be 1-65535, got 'example.com:0'" check_firewall_allow example.com:0 src
assert_fails "allow: port too big"        "port must be 1-65535" check_firewall_allow example.com:70000 src
assert_fails "allow: port too long"       "port must be 1-65535" check_firewall_allow '[::1]:000443' src

# gateway_allow: host:port of ANTHROPIC_BASE_URL
assert_eq "gateway: https default port"   "gw.example.com:443" "$(gateway_allow https://gw.example.com/anthropic src)"
assert_eq "gateway: http, port, case"     "gw:8080" "$(gateway_allow HTTP://GW:8080 src)"
assert_eq "gateway: http default port"    "gw:80" "$(gateway_allow http://gw src)"
assert_eq "gateway: user, IPv6"           "[2001:db8::1]:8443" "$(gateway_allow 'https://u:p@[2001:db8::1]:8443/x?y' src)"
assert_fails "gateway: none"              "src: allow-gateway=yes needs ANTHROPIC_BASE_URL" gateway_allow "" src
assert_fails "gateway: not a URL"         "ANTHROPIC_BASE_URL is no absolute URL: 'gw.example.com'" gateway_allow gw.example.com src
assert_fails "gateway: other scheme"      "has no port and is neither http nor https" gateway_allow ftp://gw src

# read_firewall_profile: policy lines and the display block
fwp="$TMP/fwp.conf"
printf '%s\n' '# other comment' '# ccd2-firewall-display-begin' '# First detail' '#' '#   Indented' \
    '# ccd2-firewall-display-end' '' ' description = Example ' 'allow=example.com' > "$fwp"
read_firewall_profile "$fwp"
assert_eq "profile: policy lines"         "description=Example|allow=example.com" "$(IFS='|'; echo "${fwp_lines[*]}")"
assert_eq "profile: display lines"        "First detail||  Indented" "$(IFS='|'; echo "${fwp_display[*]}")"
# fw_bad <description> <expected error> <lines...>
fw_bad() {
    local desc="$1" err="$2"
    shift 2
    printf '%s\n' "$@" > "$fwp"
    assert_fails "$desc" "$err" read_firewall_profile "$fwp"
}
fw_bad "profile: unknown key"   "$fwp:1: unknown key 'allowed'" 'allowed=x'
fw_bad "profile: no ="          "$fwp:1: expected key=value, got 'x'" 'x'
fw_bad "profile: two blocks"    "$fwp:3: duplicate firewall display block" '# ccd2-firewall-display-begin' '# ccd2-firewall-display-end' '# ccd2-firewall-display-begin'
fw_bad "profile: block late"    "$fwp:2: firewall display block must precede policy entries" 'dns=any' '# ccd2-firewall-display-begin'
fw_bad "profile: end only"      "$fwp:1: firewall display block ends without a begin marker" '# ccd2-firewall-display-end'
fw_bad "profile: no end"        "$fwp: firewall display block has no end marker" '# ccd2-firewall-display-begin' '# x'
fw_bad "profile: key in block"  "$fwp:2: firewall display block accepts only comment lines" '# ccd2-firewall-display-begin' 'dns=any'
fw_bad "profile: control char"  "$fwp:2: firewall display text contains a control character" '# ccd2-firewall-display-begin' $'# a\x07b' '# ccd2-firewall-display-end'

# resolve_firewall: --firewall > ccd2.conf > site; off and the resolved lines
printf '%s\n' 'description=Corp' 'allow-gateway=yes' 'allow=pkg.example.com' 'dns=resolver' > "$SITE_DIR/firewall/corp.conf"
# The home example of site.examples/, as copied to site/firewall/
cp "$INSTALLED_DIR/site.examples/home/firewall/home.conf" "$SITE_DIR/firewall/home.conf"
resolve_firewall "" "" "" /h/ccd2.conf ""
assert_eq "resolve: nothing"              "|false|deny by default|0" "$fw_name|$fw_auto|$fw_desc|${#fw_lines[@]}"
resolve_firewall "" "firewall=home" "" /h/ccd2.conf ""
assert_eq "resolve: site default"         "home|true|$SITE_DIR/firewall/home.conf" "$fw_name|$fw_auto|$fw_file"
assert_eq "resolve: description first"    "description=home: Anthropic, npm, GitHub, VS Code, SSH" "${fw_lines[0]}"
assert_contains "resolve: home template lines kept" "allow=api.anthropic.com|allow=statsig.com" "$(IFS='|'; echo "${fw_lines[*]}")"
assert_contains "resolve: home template, SSH to any host" "allow=0.0.0.0/0:22|allow=[::/0]:22|dns=resolver" "$(IFS='|'; echo "${fw_lines[*]}")"
assert_not_contains "resolve: home template, commented hosts left out" "pypi.org" "$(IFS='|'; echo "${fw_lines[*]}")"
assert_contains "resolve: home template display block" "A small firewall which" "$(IFS='|'; echo "${fw_display[*]}")"
assert_contains "resolve: home template display, more hosts" "More hosts: allow=" "$(IFS='|'; echo "${fw_display[*]}")"
resolve_firewall "" "firewall=home" "firewall=corp" /h/ccd2.conf "https://gw.example.com/x"
assert_eq "resolve: ccd2.conf wins over site" "corp|true" "$fw_name|$fw_auto"
assert_eq "resolve: gateway resolved"     "description=Corp|allow=gw.example.com:443|allow=pkg.example.com|dns=resolver" \
    "$(IFS='|'; echo "${fw_lines[*]}")"
resolve_firewall home "firewall=corp" "firewall=corp" /h/ccd2.conf ""
assert_eq "resolve: --firewall wins"      "home|true" "$fw_name|$fw_auto"
resolve_firewall off "firewall=corp" "firewall=home" /h/ccd2.conf ""
assert_eq "resolve: --firewall off keeps ccd2.conf's, manual" "home|false" "$fw_name|$fw_auto"
resolve_firewall off "firewall=home" "" /h/ccd2.conf ""
assert_eq "resolve: --firewall off keeps the site's" "home|false" "$fw_name|$fw_auto"
resolve_firewall "" "firewall=home" "firewall=off" /h/ccd2.conf ""
assert_eq "resolve: firewall=off, deny by default" "|false|0" "$fw_name|$fw_auto|${#fw_lines[@]}"
resolve_firewall "" $'firewall=home\nfirewall-allow=a.example' $'firewall-allow=b.example:22' /h/ccd2.conf ""
assert_eq "resolve: firewall-allow, site then project" "allow=a.example|allow=b.example:22" \
    "$(IFS='|'; echo "${fw_lines[*]: -2}")"
# firewall-allow= of ccd2.conf needs a selected profile; the site's does not
fw_none="/h/ccd2.conf: firewall-allow needs a firewall profile, but none is selected"
assert_fails "resolve: firewall-allow, no profile" "$fw_none" \
    resolve_firewall "" "" firewall-allow=a.example /h/ccd2.conf ""
assert_fails "resolve: firewall-allow, firewall=off" "$fw_none" \
    resolve_firewall "" "firewall=home" $'firewall=off\nfirewall-allow=a.example' /h/ccd2.conf ""
assert_fails "resolve: firewall-allow, --firewall off, no profile" "$fw_none" \
    resolve_firewall off "" firewall-allow=a.example /h/ccd2.conf ""
resolve_firewall off "firewall=home" firewall-allow=a.example /h/ccd2.conf ""
assert_eq "resolve: firewall-allow, --firewall off keeps the site's" "home|false|allow=a.example" \
    "$fw_name|$fw_auto|${fw_lines[*]: -1}"
resolve_firewall "" $'firewall=home\nfirewall-allow=a.example' "firewall=off" /h/ccd2.conf ""
assert_eq "resolve: site's firewall-allow, firewall=off" "|false|0" "$fw_name|$fw_auto|${#fw_lines[@]}"
assert_fails "resolve: gateway without URL" "$SITE_DIR/firewall/corp.conf: allow-gateway=yes needs ANTHROPIC_BASE_URL" \
    resolve_firewall corp "" "" /h/ccd2.conf ""
assert_fails "resolve: bad firewall-allow" "/h/ccd2.conf: firewall-allow: not a host name" \
    resolve_firewall home "" 'firewall-allow=a b' /h/ccd2.conf ""
assert_fails "resolve: unknown in ccd2.conf" "/h/ccd2.conf: unknown firewall profile 'x'" \
    resolve_firewall "" "" firewall=x /h/ccd2.conf ""
printf '%s\n' 'allow-gateway=maybe' > "$SITE_DIR/firewall/bad.conf"
assert_fails "resolve: bad allow-gateway" "allow-gateway expects yes or no, got 'maybe'" resolve_firewall bad "" "" /h/c ""
printf '%s\n' 'dns=all' > "$SITE_DIR/firewall/bad.conf"
assert_fails "resolve: bad dns" "dns expects resolver or any, got 'all'" resolve_firewall bad "" "" /h/c ""
printf '%s\n' 'allow=x:y' > "$SITE_DIR/firewall/bad.conf"
assert_fails "resolve: bad allow" "$SITE_DIR/firewall/bad.conf: expected <target>[:<port>], got 'x:y'" resolve_firewall bad "" "" /h/c ""
printf '%s\n' 'dns=any' > "$SITE_DIR/firewall/bad.conf"
resolve_firewall bad "" "" /h/c ""
assert_eq "resolve: description defaults to the name" "bad|description=bad" "$fw_desc|${fw_lines[0]}"
rm "$SITE_DIR/firewall/bad.conf"

# firewall_policy_text: the file the container gets
printf '%s\n' '# ccd2-firewall-display-begin' '# Ask IT' '# ccd2-firewall-display-end' 'description=Corp' 'dns=any' > "$SITE_DIR/firewall/corp.conf"
resolve_firewall corp "" "" /h/c ""
assert_eq "policy text" "# Firewall policy 'corp' of ccd2-x-1, written by ccd from $SITE_DIR/firewall/corp.conf
# ccd2-firewall-display-begin
# Ask IT
# ccd2-firewall-display-end
description=Corp
dns=any" "$(firewall_policy_text ccd2-x-1)"
resolve_firewall "" "" "" /h/c ""
assert_eq "policy text: deny by default is empty" "" "$(firewall_policy_text ccd2-x-1)"
assert_eq "firewall run dir: XDG_STATE_HOME" "/st/ccd2/firewall" "$(XDG_STATE_HOME=/st firewall_run_dir)"
assert_eq "firewall run dir: default"     "/hm/.local/state/ccd2/firewall" "$(XDG_STATE_HOME="" HOME=/hm firewall_run_dir)"
rm -r "$SITE_DIR"
unset -f fw_bad

# ---------------------------------------------------------------------------
# ccd.ps1 (Windows launcher, docs/adr/0012) keeps the rules of ccd; it can't run
# here, so only its constants and file format are checked
# ---------------------------------------------------------------------------
CCD_PS1="$INSTALLED_DIR/lib/windows/ccd.ps1"
# ps1_list <variable>: the words of "$script:<variable> = @('a', 'b')"
ps1_list() {
    sed -n "s/^\\\$script:$1 = @(\\(.*\\))\$/\\1/p" "$CCD_PS1" | tr -d "',"
}
assert_eq "ccd.ps1: core keys"            "$CORE_KEYS" "$(ps1_list CoreKeys)"
assert_eq "ccd.ps1: kit keys"             "$KIT_KEYS" "$(ps1_list KitKeys)"
assert_eq "ccd.ps1: profile keys"         "$PROFILE_KEYS" "$(ps1_list ProfileKeys)"
assert_eq "ccd.ps1: home keys"            "$HOME_KEYS" "$(ps1_list HomeKeys)"
assert_eq "ccd.ps1: site keys"            "$SITE_KEYS" "$(ps1_list SiteKeys)"
assert_eq "ccd.ps1: firewall keys"        "$FIREWALL_KEYS" "$(ps1_list FirewallKeys)"
# home_template <script>: the ccd2.conf that init writes, without lines that have variables
home_template() {
    sed -n -E '/^# ccd project home settings/,/^(EOF|"@)$/p' "$1" | grep -v -E '[$]|^(EOF|"@)$'
}
assert_contains "new ccd2.conf: read to the last key" "#volume=" "$(home_template "$INSTALLED_DIR/bin/ccd")"
assert_eq "ccd.ps1: new ccd2.conf"        "$(home_template "$INSTALLED_DIR/bin/ccd")" "$(home_template "$CCD_PS1")"
assert_eq "ccd.ps1: firewall mount"       "$FIREWALL_MOUNT" "$(sed -n "s/^\\\$script:FirewallMount = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: firewall auto mount"  "$FIREWALL_AUTO_MOUNT" "$(sed -n "s/^\\\$script:FirewallAutoMount = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: features"             "$KNOWN_FEATURES" "$(ps1_list KnownFeatures)"
assert_contains "ccd.ps1: podman feature" "'--security-opt', 'unmask=ALL', '--device', '/dev/net/tun'" "$(cat "$CCD_PS1")"
assert_eq "ccd.ps1: extra CA variables"   "$EXTRA_CA_ENV" "$(ps1_list ExtraCaEnv)"
assert_eq "ccd.ps1: extra CA mount"       "$EXTRA_CA_MOUNT" "$(sed -n "s/^\\\$script:ExtraCaMount = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: extra CA file"        "${EXTRA_CA_FILE//\//\\}" "$(sed -n "s/^\\\$script:ExtraCaFile = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: build CA dir"         "$BUILD_CA_DIR" "$(sed -n "s/^\\\$script:BuildCaDir = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_contains "ccd.ps1: Claude Code cache" "Join-Path \$cacheRoot '$CLAUDE_CACHE'" "$(cat "$CCD_PS1")"
assert_contains "ccd.ps1: Claude Code cache mount" "\${offlineDir}:$CLAUDE_CACHE_MOUNT:ro" "$(cat "$CCD_PS1")"
assert_contains "ccd.ps1: kit cache mount" "\${kitCache}:$KIT_CACHE_MOUNT/\$(\$Step.Name):ro" "$(cat "$CCD_PS1")"
assert_eq "ccd.ps1: version file"         "${VERSION_FILE//\//\\}" "$(sed -n "s/^\\\$script:VersionFile = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: release tag glob"     "$RELEASE_TAG_GLOB" "$(sed -n "s/^\\\$script:ReleaseTagGlob = '\\(.*\\)'\$/\\1/p" "$CCD_PS1")"
ps1_default_profile="$(sed -n "s/^\\\$script:DefaultProfile = '\\(.*\\)'$/\\1/p" "$CCD_PS1")"
assert_eq "ccd.ps1: default profile" "$DEFAULT_PROFILE" "$ps1_default_profile"
assert_eq "default profile" "claude-minimal" "$DEFAULT_PROFILE"
assert_contains "default profile: has the firewall kit (the home site selects a policy)" " firewall " \
    "$(profile_stack "$DEFAULT_PROFILE")"
assert_eq "ccd.ps1: default profile exists" "yes" \
    "$( [[ -n "$ps1_default_profile" && -f "$PROFILES_DIR/$ps1_default_profile/profile.conf" ]] && echo yes)"
assert_contains "ccd.ps1: manual firewall status, reminder and hint" \
    $'if ($firewall.Name -ne \'\') {\n                    Write-Host "Firewall         : off (manual profile: $($firewall.Name) - $($firewall.Description))"\n                    Write-Host \'Firewall reminder: sudo /usr/local/bin/init-firewall.sh\'\n                } else {\n                    # No reminder: the deny-by-default policy would block Claude Code too\n                    Write-Host \'Firewall         : off - network open, no profile selected\'\n                    Write-Host \'Firewall hint    : firewall=<name> in site\\site.conf or ccd2.conf\'\n                }' \
    "$(cat "$CCD_PS1")"
for f in "$INSTALLED_DIR/lib/windows/"*.ps1 "$INSTALLED_DIR/bin/ccd.cmd" "$TESTS_DIR/ccd_ps1_test.ps1"; do
    # Windows PowerShell 5.1 reads a script without BOM in the ANSI code page
    assert_eq "$(basename "$f"): ASCII only" "" "$(LC_ALL=C grep -n '[^[:print:][:space:]]' "$f" | head -n 3)"
    assert_eq "$(basename "$f"): no CR" "" "$(grep -n $'\r' "$f" | head -n 3)"
done
if command -v pwsh > /dev/null; then
    ps1_out="$(env -u LOCALAPPDATA pwsh -NoProfile -File "$TESTS_DIR/ccd_ps1_test.ps1" 2>&1)"
    assert_eq "ccd.ps1: its own tests (pwsh)" "all passed" "$(printf '%s\n' "$ps1_out" | tail -n 1)"
    printf '%s\n' "$ps1_out" | grep -A2 '^FAIL' || true
else
    echo "skipped: tests/ccd_ps1_test.ps1 (no pwsh)"
fi
assert_eq "site/ is git-ignored" "yes" "$(grep -qx '/site/' "$INSTALLED_DIR/.gitignore" && echo yes)"
assert_eq "lib/VERSION is git-ignored"    "yes" "$(grep -qxF '/lib/VERSION' "$INSTALLED_DIR/.gitignore" && echo yes)"
assert_eq "company example is a template (easy-install.ps1)" "yes" \
    "$([[ -f "$INSTALLED_DIR/site.examples/company/TEMPLATE" && ! -e "$INSTALLED_DIR/site.examples/home/TEMPLATE" ]] && echo yes)"
ex="$INSTALLED_DIR/site.examples"
assert_eq "site.examples/ has all examples" "yes" \
    "$([[ -f "$ex/home/site.conf" && -f "$ex/home/firewall/home.conf" && -f "$ex/home/firewall/claude-only.conf" \
        && -f "$ex/company/site.conf" && -f "$ex/company/firewall/company_llmgw.conf" \
        && -f "$ex/company/firewall/company_llmgw-gh.conf" ]] && echo yes)"
for f in "$ex"/*/site.conf; do
    assert_eq "example parses: ${f#"$ex"/}" "0" "$( (conf_read "$f" "$SITE_KEYS") >/dev/null 2>&1; echo $?)"
done
for f in "$ex"/*/firewall/*.conf; do
    assert_eq "example parses: ${f#"$ex"/}" "0" "$( (read_firewall_profile "$f") >/dev/null 2>&1; echo $?)"
done
assert_eq "no firewall profile built into the kit" "no" \
    "$([[ -e "$REAL_KITS_DIR/firewall/profiles" ]] && echo yes || echo no)"

# ---------------------------------------------------------------------------
# The contract's CA bundle (ccd2-ca-bundle.sh, run by the entrypoint)
# ---------------------------------------------------------------------------
CA_BUNDLE="$REAL_CONTRACT_DIR/ccd2-ca-bundle.sh"
mkdir -p "$TMP/cab/out" "$TMP/cab/home"
printf 'SYSTEM' > "$TMP/cab/system.crt"   # no final newline
printf '%s\n' "$PEM_CERT" > "$TMP/cab/extra.pem"
# run_ca_bundle <extra> [<system>]: prints the exit status, stderr in $TMP/err
run_ca_bundle() {
    HOME="$TMP/cab/home" bash "$CA_BUNDLE" "$1" "$TMP/cab/out" "${2:-$TMP/cab/system.crt}" 2> "$TMP/err"
    echo "rc=$?"
}
assert_eq "ca bundle: exit 0"              "rc=0" "$(run_ca_bundle "$TMP/cab/extra.pem")"
assert_eq "ca bundle: system, then extra"  "SYSTEM
$PEM_CERT" "$(grep -v '^$' "$TMP/cab/out/bundle.pem")"
assert_eq "ca bundle: no warning"          "" "$(cat "$TMP/err")"
assert_eq "ca bundle: wgetrc"              "ca_certificate = $TMP/cab/out/bundle.pem" "$(cat "$TMP/cab/out/wgetrc")"
printf '%s\n' 'tries = 3' > "$TMP/cab/home/.wgetrc"
run_ca_bundle "$TMP/cab/extra.pem" > /dev/null
assert_eq "ca bundle: wgetrc keeps ~/.wgetrc" "tries = 3
ca_certificate = $TMP/cab/out/bundle.pem" "$(grep -v '^$' "$TMP/cab/out/wgetrc")"
assert_eq "ca bundle: no system bundle"    "rc=0" "$(run_ca_bundle "$TMP/cab/extra.pem" "$TMP/cab/none.crt")"
assert_eq "ca bundle: extra only then"     "$PEM_CERT" "$(grep -v '^$' "$TMP/cab/out/bundle.pem")"
printf 'garbage\n' > "$TMP/cab/bad.pem"
assert_eq "ca bundle: bad extra, exit 0"   "rc=0" "$(run_ca_bundle "$TMP/cab/bad.pem")"
assert_contains "ca bundle: bad extra warns" "no PEM certificate in $TMP/cab/bad.pem" "$(cat "$TMP/err")"
assert_eq "ca bundle: bad extra, system only" "SYSTEM" "$(grep -v '^$' "$TMP/cab/out/bundle.pem")"
assert_eq "ca bundle: missing extra, exit 0" "rc=0" "$(run_ca_bundle "$TMP/cab/missing.pem")"
assert_eq "ca bundle: no temp files left"  "" "$(find "$TMP/cab/out" -name '.*')"
assert_eq "ca bundle: unwritable dir"      "rc=1" "$(HOME="$TMP/cab/home" bash "$CA_BUNDLE" "$TMP/cab/extra.pem" "$TMP/cab/no dir" 2> "$TMP/err"; echo "rc=$?")"
assert_contains "ca bundle: unwritable says so" "cannot write $TMP/cab/no dir/bundle.pem" "$(cat "$TMP/err")"
assert_eq "ca bundle: stops at the first failure" "1" "$(grep -c 'cannot write' "$TMP/err")"
# The paths the variables of the launchers point at
assert_contains "ca bundle: entrypoint writes to the variables' dir" \
    "ccd2-ca-bundle $EXTRA_CA_MOUNT /etc/ccd2/ca" "$(cat "$REAL_CONTRACT_DIR/entrypoint.sh")"
assert_contains "ca bundle: in the image"  "ccd2-ca-bundle.sh /usr/local/bin/ccd2-ca-bundle" "$(cat "$REAL_CONTRACT_DIR/Dockerfile")"
for v in $EXTRA_CA_ENV; do
    case "$v" in
        NODE_EXTRA_CA_CERTS=*) assert_eq "ca bundle: $v" "$EXTRA_CA_MOUNT" "${v#*=}" ;;
        WGETRC=*) assert_eq "ca bundle: $v" /etc/ccd2/ca/wgetrc "${v#*=}" ;;
        *) assert_eq "ca bundle: $v" /etc/ccd2/ca/bundle.pem "${v#*=}" ;;
    esac
done

# ccd2-with-ca (contract, for downloads in builds), installed next to
# ccd2-ca-bundle as in the image
mkdir -p "$TMP/wca/bin" "$TMP/wca/ca" "$TMP/wca/tmp" "$TMP/wca/none"
cp "$REAL_CONTRACT_DIR/ccd2-with-ca.sh" "$TMP/wca/bin/ccd2-with-ca"
cp "$CA_BUNDLE" "$TMP/wca/bin/ccd2-ca-bundle"
chmod +x "$TMP/wca/bin/"*
printf '%s\n' "$PEM_CERT" > "$TMP/wca/ca/extra-ca.pem"
# with_ca <ca dir> <command...>: runs ccd2-with-ca, prints the exit status
with_ca() {
    local dir="$1"
    shift
    CCD2_BUILD_CA_DIR="$dir" TMPDIR="$TMP/wca/tmp" HOME="$TMP/cab/home" "$TMP/wca/bin/ccd2-with-ca" "$@"
    echo "rc=$?"
}
# shellcheck disable=SC2016  # expanded by the inner shell
show_env='printf "%s|" "${SSL_CERT_FILE:-}" "${CURL_CA_BUNDLE:-}" "${GIT_SSL_CAINFO:-}" "${REQUESTS_CA_BUNDLE:-}" "${WGETRC:-}" "${NODE_EXTRA_CA_CERTS:-}"'
assert_eq "with-ca: no usage without command" "rc=2" "$(with_ca "$TMP/wca/ca" 2> /dev/null)"
# shellcheck disable=SC2016  # expanded by the inner shell
assert_eq "with-ca: no CA, command as is"  "a b|rc=0" "$(with_ca "$TMP/wca/none" sh -c 'printf "%s|" "$1 $2"' - a b)"
assert_eq "with-ca: no CA, no variables"   "||||||rc=0" "$(SSL_CERT_FILE="" CURL_CA_BUNDLE="" GIT_SSL_CAINFO="" REQUESTS_CA_BUNDLE="" WGETRC="" NODE_EXTRA_CA_CERTS="" with_ca "$TMP/wca/none" sh -c "$show_env")"
assert_eq "with-ca: no CA, exit status"    "rc=3" "$(with_ca "$TMP/wca/none" sh -c 'exit 3')"
# shellcheck disable=SC2016  # expanded by the inner shell
out="$(with_ca "$TMP/wca/ca" sh -c "$show_env"' && cat "$SSL_CERT_FILE"')"
vars="$(printf '%s\n' "$out" | head -n 1 | cut -d'|' -f1-6)"
bundle="${vars%%|*}"
assert_contains "with-ca: bundle in TMPDIR" "$TMP/wca/tmp/ccd2-ca." "$bundle"
assert_eq "with-ca: variables"             "$bundle|$bundle|$bundle|$bundle|${bundle%/bundle.pem}/wgetrc|$TMP/wca/ca/extra-ca.pem" \
    "$vars"
assert_contains "with-ca: bundle has the extra CA" "$PEM_CERT" "$out"
assert_eq "with-ca: the launchers' variables" \
    "$(for v in $EXTRA_CA_ENV; do printf '%s ' "${v%%=*}"; done | tr ' ' '\n' | sort | tr '\n' ' ')" \
    "$(sed -n 's/^export \([A-Z_]*\)=.*/\1/p' "$REAL_CONTRACT_DIR/ccd2-with-ca.sh" | sort | tr '\n' ' ')"
assert_eq "with-ca: temp dir removed"      "" "$(ls "$TMP/wca/tmp")"
assert_eq "with-ca: exit status"           "rc=4" "$(with_ca "$TMP/wca/ca" sh -c 'exit 4')"
assert_eq "with-ca: removed after failure" "" "$(ls "$TMP/wca/tmp")"
assert_eq "with-ca: unwritable TMPDIR"     "rc=1" "$(CCD2_BUILD_CA_DIR="$TMP/wca/ca" TMPDIR="$TMP/wca/missing" "$TMP/wca/bin/ccd2-with-ca" true 2> /dev/null; echo "rc=$?")"
assert_contains "with-ca: in the image"    "ccd2-with-ca.sh /usr/local/bin/ccd2-with-ca" "$(cat "$REAL_CONTRACT_DIR/Dockerfile")"
assert_contains "with-ca: reads the launchers' mount" "\${CCD2_BUILD_CA_DIR:-$BUILD_CA_DIR}/extra-ca.pem" \
    "$(cat "$REAL_CONTRACT_DIR/ccd2-with-ca.sh")"

# ---------------------------------------------------------------------------
# The claude kit's start hook (needs flock and GNU find/sort, as in the container)
# ---------------------------------------------------------------------------
if command -v flock > /dev/null && find . -maxdepth 0 -printf "" 2> /dev/null; then
    HOOK="$KITS_DIR/claude/10-claude.sh"
    HOOK_HOME="$TMP/hook home"
    mkdir -p "$HOOK_HOME/.local/share/claude/versions" "$TMP/hookbin"
    # curl stub: fails, like an offline start
    # shellcheck disable=SC2016  # literal text of the stub
    printf '%s\n' '#!/bin/bash' 'echo called >> "$HOME/curl.log"' 'exit 22' > "$TMP/hookbin/curl"
    chmod +x "$TMP/hookbin/curl"
    # Without an offline cache: a missing directory, never the hook's default
    # /opt/ccd2/cache/claude-code, which exists in containers started by ccd.ps1
    run_hook() {
        HOME="$HOOK_HOME" PATH="$TMP/hookbin:$PATH" CCD2_CLAUDE_OFFLINE_DIR="$TMP/no offline cache" \
            bash "$HOOK" > "$TMP/out" 2> "$TMP/err"
        echo "rc=$?"
    }
    link="$HOOK_HOME/.local/bin/claude"
    versions="$HOOK_HOME/.local/share/claude/versions"
    assert_eq "hook: failed install"       "rc=1" "$(run_hook)"
    assert_contains "hook: failed install warns" "Claude Code setup failed" "$(cat "$TMP/err")"
    assert_eq "hook: installer fetched"    "called" "$(cat "$HOOK_HOME/curl.log")"
    assert_eq "hook: failed install, no link" "no" "$([[ -L "$link" ]] && echo yes || echo no)"
    rm "$HOOK_HOME/curl.log"
    # shellcheck disable=SC2016  # literal text of the fake claude
    for v in 2.0.9 2.0.10; do
        printf '%s\n' '#!/bin/bash' 'echo "$1" >> "$HOME/claude.log"' 'exit "${FAKE_RC:-0}"' > "$versions/$v"
        chmod +x "$versions/$v"
    done
    assert_eq "hook: installed"            "rc=0" "$(run_hook)"
    assert_eq "hook: links newest version" "$versions/2.0.10" "$(readlink "$link")"
    assert_eq "hook: no install, no update" "no no" \
        "$([[ -e "$HOOK_HOME/curl.log" ]] && echo yes || echo no) $([[ -e "$HOOK_HOME/claude.log" ]] && echo yes || echo no)"
    assert_eq "hook: update"               "rc=0" "$(CCD2_UPDATE_CLAUDE=1 run_hook)"
    assert_eq "hook: update called"        "update" "$(cat "$HOOK_HOME/claude.log")"
    assert_eq "hook: failed update"        "rc=1" "$(FAKE_RC=1 CCD2_UPDATE_CLAUDE=1 run_hook)"
    assert_contains "hook: failed update warns" "Claude Code update failed" "$(cat "$TMP/err")"
    assert_eq "hook: failed update keeps link" "$versions/2.0.10" "$(readlink "$link")"

    # Offline install from a directory of npm tarballs (package/claude)
    case "$(uname -m)" in x86_64 | amd64) arch=x64 ;; aarch64 | arm64) arch=arm64 ;; *) arch="" ;; esac
    offline="$TMP/offline cache"
    mkdir -p "$offline" "$TMP/pkg/package"
    # shellcheck disable=SC2016  # literal text of the fake claude
    printf '%s\n' '#!/bin/bash' 'echo offline' > "$TMP/pkg/package/claude"
    tar -czf "$offline/claude-code-linux-$arch-2.1.5.tgz" -C "$TMP/pkg" package/claude
    tar -czf "$offline/claude-code-linux-$arch-2.1.40.tgz" -C "$TMP/pkg" package/claude
    tar -czf "$offline/claude-code-linux-other-9.9.9.tgz" -C "$TMP/pkg" package/claude
    run_offline() {
        HOME="$HOOK_HOME" PATH="$TMP/hookbin:$PATH" CCD2_CLAUDE_OFFLINE_DIR="$offline" \
            bash "$HOOK" > "$TMP/out" 2> "$TMP/err"
        echo "rc=$?"
    }
    if [[ -n "$arch" ]]; then
        assert_eq "hook offline: installed"     "rc=0" "$(run_offline)"
        assert_contains "hook offline: says so" "Installing Claude Code 2.1.40 from the offline cache" "$(cat "$TMP/out")"
        assert_eq "hook offline: newest tarball, executable" "yes" \
            "$([[ -x "$versions/2.1.40" && ! -e "$versions/2.1.5" ]] && echo yes)"
        assert_eq "hook offline: other arch ignored" "no" "$([[ -e "$versions/9.9.9" ]] && echo yes || echo no)"
        assert_eq "hook offline: links it"      "$versions/2.1.40" "$(readlink "$link")"
        assert_eq "hook offline: no temp dir left" "" "$(find "$versions" -name '.offline.*')"
        assert_eq "hook offline: no installer"  "no" "$([[ -e "$HOOK_HOME/curl.log" ]] && echo yes || echo no)"
        assert_eq "hook offline: again"         "rc=0" "$(run_offline)"
        assert_not_contains "hook offline: installed once" "Installing" "$(cat "$TMP/out")"
        # A fresh volume: the offline tarball replaces the online installer
        rm -rf "$HOOK_HOME/.local"
        assert_eq "hook offline: fresh volume" "rc=0" "$(run_offline)"
        assert_eq "hook offline: fresh volume linked" "$versions/2.1.40" "$(readlink "$link")"
        assert_eq "hook offline: fresh volume, no installer" "no" \
            "$([[ -e "$HOOK_HOME/curl.log" ]] && echo yes || echo no)"
        # A broken tarball only warns; the installer is the fallback
        rm -rf "$HOOK_HOME/.local"
        printf 'broken' > "$offline/claude-code-linux-$arch-2.2.0.tgz"
        assert_eq "hook offline: broken tarball" "rc=1" "$(run_offline)"
        assert_contains "hook offline: broken tarball warns" "cannot install Claude Code from" "$(cat "$TMP/err")"
        assert_eq "hook offline: then the installer" "called" "$(cat "$HOOK_HOME/curl.log")"
        assert_eq "hook offline: no temp dir after failure" "" "$(find "$versions" -name '.offline.*')"
    else
        echo "skipped: claude start hook offline install (unknown architecture $(uname -m))"
    fi
else
    echo "skipped: claude start hook (needs flock, GNU find)"
fi

# ---------------------------------------------------------------------------
# The playwright kit's fetch command (npm, the package's playwright and
# ccd2-with-ca stubbed; the record needs node)
# ---------------------------------------------------------------------------
PW_FETCH="$KITS_DIR/playwright/ccd2-playwright-fetch"
if command -v node > /dev/null; then
    PWV="$TMP/ms-playwright"
    mkdir -p "$TMP/pwbin" "$PWV"
    # shellcheck disable=SC2016  # literal text of the stub
    printf '%s\n' '#!/bin/bash' 'echo "with-ca $*" >> "$PW_LOG"' '"$@"' > "$TMP/pwbin/ccd2-with-ca"
    # npm stub: `npm install --prefix <dir> ... playwright@<v>` puts a fake
    # package there (latest: $NPM_LATEST, default 1.64.1): browsers.json (1.58.2: revision 1200, 1.64.1: 1248, both
    # ffmpeg 1013) and a playwright command that creates the browser dirs
    cat > "$TMP/pwbin/npm" <<'EOF'
#!/bin/bash
echo "npm $* | cache=$npm_config_cache" >> "$PW_LOG"
echo "$npm_config_cache" > "$PW_LOG.cache"
[[ -z "${NPM_RC:-}" ]] || exit "$NPM_RC"
prefix="" spec=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix) prefix="$2"; shift 2 ;;
        playwright@*) spec="$1"; shift ;;
        *) shift ;;
    esac
done
v="${spec#playwright@}"
[[ "$v" == latest ]] && v="${NPM_LATEST:-1.64.1}"
rev=1248
[[ "$v" == 1.58.2 ]] && rev=1200
core="$prefix/node_modules/playwright-core"
mkdir -p "$core" "$prefix/node_modules/.bin" "$prefix/node_modules/playwright"
printf '{"name":"playwright","version":"%s"}\n' "$v" > "$prefix/node_modules/playwright/package.json"
printf '{"browsers":[{"name":"chromium","revision":"%s"},{"name":"chromium-headless-shell","revision":"%s"},{"name":"firefox","revision":"9"},{"name":"ffmpeg","revision":"1013"}]}\n' "$rev" "$rev" > "$core/browsers.json"
cat > "$prefix/node_modules/.bin/playwright" <<STUB
#!/bin/bash
echo "playwright \$* | \$PLAYWRIGHT_BROWSERS_PATH | gc-off=\$PLAYWRIGHT_SKIP_BROWSER_GC" >> "\$PW_LOG"
dirs="chromium_headless_shell-$rev ffmpeg-1013"
[[ " \$* " == *" --only-shell "* ]] || dirs="chromium-$rev \$dirs"
for d in \$dirs; do
    mkdir -p "\$PLAYWRIGHT_BROWSERS_PATH/\$d" && touch "\$PLAYWRIGHT_BROWSERS_PATH/\$d/INSTALLATION_COMPLETE"
done
mkdir -p "\$PLAYWRIGHT_BROWSERS_PATH/.links"
echo "$core" > "\$PLAYWRIGHT_BROWSERS_PATH/.links/link-$v"
exit "\${PW_RC:-0}"
STUB
chmod +x "$prefix/node_modules/.bin/playwright"
EOF
    chmod +x "$TMP/pwbin/ccd2-with-ca" "$TMP/pwbin/npm"
    # run_pw_fetch [env assignments...] -- [args...]: prints rc= and the stub log
    run_pw_fetch() {
        local envs=()
        while [[ "$1" != "--" ]]; do envs+=("$1"); shift; done
        shift
        : > "$TMP/pw.log"
        env PATH="$TMP/pwbin:$PATH" PW_LOG="$TMP/pw.log" PLAYWRIGHT_BROWSERS_PATH="$PWV" \
            ${envs[@]+"${envs[@]}"} \
            bash "$PW_FETCH" "$@" > "$TMP/out" 2> "$TMP/err"
        echo "rc=$?"
        cat "$TMP/pw.log"
    }
    log="$(run_pw_fetch --)"
    assert_contains "pw fetch: exit 0"         "rc=0" "$log"
    assert_contains "pw fetch: package from npm through ccd2-with-ca, own cache" \
        "npm install --prefix" "$log"
    assert_contains "pw fetch: default is npm's latest" "--no-save --no-audit --no-fund --loglevel=error playwright@latest | cache=" "$log"
    assert_contains "pw fetch: says it gets the newest" "Getting the newest stable Playwright from the npm registry" "$(cat "$TMP/out")"
    assert_contains "pw fetch: says which version that is" "Installing the browsers of Playwright 1.64.1 into" "$(cat "$TMP/out")"
    assert_eq "pw fetch: no record named latest" "1.64.1" "$(ls "$PWV/.ccd2-versions")"
    pw_cache="$(cat "$TMP/pw.log.cache")"
    assert_contains "pw fetch: npm cache next to the package" "npm install --prefix ${pw_cache%/cache}/pkg " "$log"
    assert_contains "pw fetch: the package's own playwright, through ccd2-with-ca" \
        "/pkg/node_modules/.bin/playwright install chromium" "$(grep -F 'with-ca' <<< "$log")"
    assert_contains "pw fetch: into the volume, GC off" "playwright install chromium | $PWV | gc-off=1" "$log"
    assert_not_contains "pw fetch: no npx" "npx" "$log"
    assert_eq "pw fetch: record of the version" $'chromium-1248\nchromium_headless_shell-1248\nffmpeg-1013' \
        "$(cat "$PWV/.ccd2-versions/1.64.1")"
    assert_eq "pw fetch: temporary package's link removed" "" "$(ls -A "$PWV/.links")"
    assert_eq "pw fetch: temporary dir removed" "no" "$([[ -e "$(dirname "$(cat "$TMP/pw.log.cache")")" ]] && echo yes || echo no)"
    assert_contains "pw fetch: ends with the list" "  1.64.1: chromium-1248 (" "$(cat "$TMP/out")"
    assert_contains "pw fetch: names the check" "Then ccd2-playwright-check there says" "$(cat "$TMP/out")"
    assert_contains "pw fetch: npm example of the version" "  pnpm add -D @playwright/test@1.64.1 " "$(cat "$TMP/out")"
    assert_contains "pw fetch: uv example of the version" "  uv add --dev playwright==1.64.1" "$(cat "$TMP/out")"

    log="$(run_pw_fetch -- 1.58.2 --only-shell chromium)"
    assert_contains "pw fetch: version and args" "playwright@1.58.2 |" "$log"
    assert_contains "pw fetch: says it gets that version" "Getting Playwright 1.58.2 from the npm registry" "$(cat "$TMP/out")"
    assert_contains "pw fetch: install args" "playwright install --only-shell chromium |" "$log"
    assert_eq "pw fetch: --only-shell record" $'chromium_headless_shell-1200\nffmpeg-1013' "$(cat "$PWV/.ccd2-versions/1.58.2")"
    assert_eq "pw fetch: other version kept" "yes" "$([[ -d "$PWV/chromium-1248" ]] && echo yes)"
    log="$(run_pw_fetch -- --only-shell chromium)"
    assert_contains "pw fetch: args without version" "playwright@latest |" "$log"

    mkdir -p "$PWV/chromium-1100"
    log="$(run_pw_fetch -- --list)"
    assert_contains "pw list: exit 0"          "rc=0" "$log"
    assert_contains "pw list: a version"       "  1.58.2: chromium_headless_shell-1200 (" "$(cat "$TMP/out")"
    assert_contains "pw list: other version"   "  1.64.1: chromium-1248 (" "$(cat "$TMP/out")"
    assert_contains "pw list: unrecorded dir"  "  not installed by ccd fetch: chromium-1100 (" "$(cat "$TMP/out")"
    assert_contains "pw list: total"           "  total: " "$(cat "$TMP/out")"
    assert_not_contains "pw list: no network"  "npm" "$log"
    rm -r "$PWV/chromium-1100"

    log="$(run_pw_fetch -- --remove 1.58.2)"
    assert_contains "pw remove: exit 0"        "rc=0" "$log"
    assert_contains "pw remove: own dirs"      "Removed the browsers of Playwright 1.58.2: chromium_headless_shell-1200" "$(cat "$TMP/out")"
    assert_contains "pw remove: shared dir kept" "Kept, used by other versions: ffmpeg-1013" "$(cat "$TMP/out")"
    assert_eq "pw remove: dirs left" "chromium-1248 chromium_headless_shell-1248 ffmpeg-1013" "$(cd "$PWV" && echo -- */ | sed 's|/||g; s|^-- ||')"
    assert_eq "pw remove: record gone" "1.64.1" "$(ls "$PWV/.ccd2-versions")"
    log="$(run_pw_fetch -- --remove 1.58.2)"
    assert_contains "pw remove: unknown version" "no browsers of Playwright 1.58.2 recorded" "$(cat "$TMP/err")"
    log="$(run_pw_fetch -- --remove)"
    assert_contains "pw remove: needs a version" "usage: --remove <version>" "$(cat "$TMP/err")"
    log="$(run_pw_fetch -- --remove ../x)"
    assert_contains "pw remove: version checked" "expected a Playwright version" "$(cat "$TMP/err")"
    log="$(run_pw_fetch -- --remove 1.64.1)"
    assert_contains "pw remove: last version, all its dirs" "Removed the browsers of Playwright 1.64.1: chromium-1248, chromium_headless_shell-1248, ffmpeg-1013" "$(cat "$TMP/out")"

    log="$(run_pw_fetch -- 1.58)"
    assert_contains "pw fetch: bad version"    "rc=1" "$log"
    assert_contains "pw fetch: bad version message" "expected a Playwright version such as 1.58.2, got '1.58'" "$(cat "$TMP/err")"
    log="$(run_pw_fetch NPM_LATEST=1.67.0-beta-1 --)"
    assert_contains "pw fetch: latest is a prerelease" "rc=1" "$log"
    assert_contains "pw fetch: latest is a prerelease, message" "latest Playwright is '1.67.0-beta-1', not a stable version" "$(cat "$TMP/err")"
    assert_not_contains "pw fetch: latest is a prerelease, no browser" "playwright install" "$log"
    log="$(run_pw_fetch -- chromium --with-deps)"
    assert_contains "pw fetch: --with-deps refused" "--with-deps is not needed" "$(cat "$TMP/err")"
    assert_not_contains "pw fetch: --with-deps runs nothing" "npm" "$log"
    log="$(run_pw_fetch PLAYWRIGHT_BROWSERS_PATH="$TMP/no-volume" --)"
    assert_contains "pw fetch: no volume"      "rc=1" "$log"
    assert_contains "pw fetch: no volume message" "$TMP/no-volume is not a writable directory" "$(cat "$TMP/err")"
    log="$(run_pw_fetch PW_RC=3 --)"
    assert_contains "pw fetch: failed install, its status" "rc=3" "$log"
    log="$(run_pw_fetch NPM_RC=4 --)"
    assert_contains "pw fetch: failed npm, its status" "rc=4" "$log"
    assert_eq "pw fetch: failed npm, temporary dir removed" "no" "$([[ -e "$(dirname "$(cat "$TMP/pw.log.cache")")" ]] && echo yes || echo no)"
else
    echo "skipped: the playwright kit's fetch command (needs node)"
fi
assert_contains "pw kit: GC off in every container" "ENV PLAYWRIGHT_SKIP_BROWSER_GC=1" "$(cat "$KITS_DIR/playwright/Dockerfile")"

# ccd2-playwright-check and the start hook (fixture projects; needs node)
if command -v node > /dev/null; then
    PW_CHECK="$KITS_DIR/playwright/ccd2-playwright-check"
    PW_HOOK="$KITS_DIR/playwright/60-playwright.sh"
    PWC="$TMP/pwcheck"
    # pw_install <dir> <version> <headless shell revision ("" = none)> <chromium revision>
    pw_install() {
        mkdir -p "$1"
        printf '{"name":"playwright-core","version":"%s"}\n' "$2" > "$1/package.json"
        if [[ -n "$3" ]]; then
            printf '{"browsers":[{"name":"chromium","revision":"%s"},{"name":"chromium-headless-shell","revision":"%s"},{"name":"firefox","revision":"9"}]}\n' "$4" "$3" > "$1/browsers.json"
        else
            printf '{"browsers":[{"name":"chromium","revision":"%s"}]}\n' "$4" > "$1/browsers.json"
        fi
    }
    # pw_browser <name-revision>: a finished browser in the fixture volume
    pw_browser() { mkdir -p "$PWC/vol/$1" && touch "$PWC/vol/$1/INSTALLATION_COMPLETE"; }
    # run_pw_check [env assignments...] -- [args...]: rc=, then stdout and stderr
    run_pw_check() {
        local envs=()
        while [[ "$1" != "--" ]]; do envs+=("$1"); shift; done
        shift
        env PLAYWRIGHT_BROWSERS_PATH="$PWC/vol" CCD2_PROFILE=web \
            ${envs[@]+"${envs[@]}"} bash "$PW_CHECK" "$@" > "$TMP/out" 2> "$TMP/err"
        echo "rc=$?"
        cat "$TMP/out" "$TMP/err"
    }
    mkdir -p "$PWC/vol" "$PWC/none"
    out="$(run_pw_check -- "$PWC/none")"
    assert_contains "pw check: empty volume, rc 1" "rc=1" "$out"
    assert_contains "pw check: empty volume hint" \
        "Playwright       : no browser in $PWC/vol yet; on the host: ccd fetch --profile web playwright [<version>] (the project's Playwright version; default: the newest stable one)" "$out"
    assert_contains "pw check: --quiet still reports missing" "no browser in" "$(run_pw_check -- --quiet "$PWC/none")"
    assert_contains "pw check: default dir CCD2_PROJECT_DIR" "rc=1" "$(run_pw_check CCD2_PROJECT_DIR="$PWC/none" --)"
    assert_contains "pw check: no profile known" "ccd fetch --profile <profile> playwright" "$(run_pw_check CCD2_PROFILE= -- "$PWC/none")"
    pw_browser chromium_headless_shell-1100
    out="$(run_pw_check -- "$PWC/none")"
    assert_contains "pw check: no project install, a browser: rc 0" "rc=0" "$out"
    assert_contains "pw check: lists the browsers" "no Playwright package in $PWC/none (node_modules, .venv), nothing to check against; browsers in $PWC/vol: chromium_headless_shell-1100" "$out"
    assert_eq "pw check: --quiet silent when fine" "rc=0" "$(run_pw_check -- --quiet "$PWC/none")"

    # The records of ccd fetch name the version for a new project: the newest
    # stable one whose headless shell is finished
    pw_record() { mkdir -p "$PWC/vol/.ccd2-versions" && printf '%s\n' "$2" ffmpeg-1013 > "$PWC/vol/.ccd2-versions/$1"; }
    pw_record 1.70.0 chromium_headless_shell-1400
    assert_contains "pw check: only an unfinished version, none named" "nothing to check against; browsers in $PWC/vol: chromium_headless_shell-1100" "$(run_pw_check -- "$PWC/none")"
    pw_record 1.66.1 chromium_headless_shell-1100
    pw_record 1.9.0 chromium_headless_shell-1100
    pw_record 1.71.0-beta-1 chromium_headless_shell-1100
    pw_record 1.72.0 chromium-1100
    pw_browser chromium-1100
    out="$(run_pw_check -- "$PWC/none")"
    assert_contains "pw check: version for a new project, rc 0" "rc=0" "$out"
    assert_contains "pw check: version for a new project" "nothing to check against; browsers of Playwright 1.9.0, 1.66.1 in $PWC/vol; for a new project use 1.66.1" "$out"
    assert_eq "pw check: --quiet names no version" "rc=0" "$(run_pw_check -- --quiet "$PWC/none")"

    # npm layout: the headless shell of its revision is needed
    pw_install "$PWC/npm/node_modules/playwright-core" 1.58.2 1200 1200
    out="$(run_pw_check -- "$PWC/npm")"
    assert_contains "pw check: npm missing, rc 1" "rc=1" "$out"
    assert_contains "pw check: npm missing hint" \
        "Playwright       : browser of Playwright 1.58.2 missing in $PWC/vol; on the host: ccd fetch --profile web playwright 1.58.2" "$out"
    mkdir -p "$PWC/vol/chromium_headless_shell-1200"
    assert_contains "pw check: unfinished install counts as missing" "rc=1" "$(run_pw_check -- "$PWC/npm")"
    pw_browser chromium_headless_shell-1200
    out="$(run_pw_check -- "$PWC/npm")"
    assert_contains "pw check: npm installed, rc 0" "rc=0" "$out"
    assert_contains "pw check: npm installed line" "browser of Playwright 1.58.2 installed ($PWC/vol/chromium_headless_shell-1200)" "$out"
    assert_eq "pw check: --quiet when installed" "rc=0" "$(run_pw_check -- --quiet "$PWC/npm")"

    # pnpm layout with two versions, one missing; the hook only informs
    pw_install "$PWC/pnpm/node_modules/.pnpm/playwright-core@1.58.2/node_modules/playwright-core" 1.58.2 1200 1200
    pw_install "$PWC/pnpm/node_modules/.pnpm/playwright-core@1.60.0/node_modules/playwright-core" 1.60.0 1300 1300
    out="$(run_pw_check -- --quiet "$PWC/pnpm")"
    assert_contains "pw check: pnpm, one missing, rc 1" "rc=1" "$out"
    assert_contains "pw check: pnpm missing version" "browser of Playwright 1.60.0 missing" "$out"
    assert_not_contains "pw check: pnpm present version quiet" "1.58.2" "$out"
    hook_out="$(cd "$PWC" && PATH="$KITS_DIR/playwright:$PATH" PLAYWRIGHT_BROWSERS_PATH="$PWC/vol" \
        CCD2_PROJECT_DIR="$PWC/pnpm" CCD2_PROFILE=web bash -c 'sed "s|/usr/local/bin/ccd2-playwright-check|ccd2-playwright-check|" "$1" | bash; echo "rc=$?"' - "$PW_HOOK" 2>&1)"
    assert_contains "pw hook: reports the missing browser" "browser of Playwright 1.60.0 missing" "$hook_out"
    assert_contains "pw hook: never fails" "rc=0" "$hook_out"

    # Python venv layout; an old browsers.json without headless shell needs chromium
    pw_install "$PWC/py/.venv/lib/python3.13/site-packages/playwright/driver/package" 1.40.0 "" 1090
    assert_contains "pw check: venv, old version needs chromium" "browser of Playwright 1.40.0 missing" "$(run_pw_check -- "$PWC/py")"
    pw_browser chromium-1090
    assert_contains "pw check: venv, chromium present" "rc=0" "$(run_pw_check -- "$PWC/py")"

    # An unreadable install is skipped with a note
    mkdir -p "$PWC/bad/node_modules/playwright-core"
    echo '{' > "$PWC/bad/node_modules/playwright-core/browsers.json"
    out="$(run_pw_check -- "$PWC/bad")"
    assert_contains "pw check: unreadable install noted" "cannot read the Playwright install in $PWC/bad/node_modules/playwright-core, skipped" "$out"
    assert_contains "pw check: unreadable, falls back to the volume" "rc=0" "$out"
    assert_contains "pw check: --help" "Usage: ccd2-playwright-check [--quiet] [<project dir>]" "$(bash "$PW_CHECK" --help)"
else
    echo "skipped: ccd2-playwright-check (needs node)"
fi

# ---------------------------------------------------------------------------
# resolve_home, expand_path
# ---------------------------------------------------------------------------
mkdir -p "$TMP/homes/app/app/src" "$TMP/homes/app/other" "$TMP/homes/old-style" "$TMP/homes/nodir" \
    "$TMP/homes/plain/plain" "$TMP/homes/a:b/a:b"
touch "$TMP/homes/app/ccd2.conf" "$TMP/homes/nodir/ccd2.conf" "$TMP/homes/a:b/ccd2.conf"
assert_eq "home: home dir"                 "$TMP/homes/app" "$(resolve_home "$TMP/homes/app")"
assert_eq "home: relative, trailing /"     "$TMP/homes/app" "$(cd "$TMP/homes" && resolve_home app/)"
assert_eq "home: its project dir"          "$TMP/homes/app" "$(resolve_home "$TMP/homes/app/app")"
assert_eq "home: project dir, trailing /"  "$TMP/homes/app" "$(cd "$TMP/homes/app" && resolve_home app/)"
assert_fails "home: other subdir"    "'$TMP/homes/app/other' is not a ccd project home" \
    resolve_home "$TMP/homes/app/other"
assert_fails "home: subdir of project" "is not a ccd project home" resolve_home "$TMP/homes/app/app/src"
assert_fails "home: old-style dir"   "'$TMP/homes/old-style' is not a ccd project home (no ccd2.conf)" \
    resolve_home "$TMP/homes/old-style"
assert_fails "home: init hint"       "ccd init <dir>" resolve_home "$TMP/homes/old-style"
assert_fails "home: convert hint"    "ccd init --help" resolve_home "$TMP/homes/old-style"
assert_fails "home: project dir without home" "is not a ccd project home" resolve_home "$TMP/homes/plain/plain"
assert_fails "home: no project dir"  "project home '$TMP/homes/nodir' has no nodir/ directory" \
    resolve_home "$TMP/homes/nodir"
assert_fails "home: no project dir hint" "mkdir '$TMP/homes/nodir/nodir'" resolve_home "$TMP/homes/nodir"
assert_fails "home: ':' refused"     "contains ':'" resolve_home "$TMP/homes/a:b"
assert_eq "project dir name: literal"      "My App" "$(project_dir_name "/x/My App")"
assert_fails "home: missing"         "is not a directory" resolve_home "$TMP/homes/nope"

# dir= names the project directory
mkdir -p "$TMP/homes/100_foo/foo/src" "$TMP/homes/100_foo/100_foo" "$TMP/homes/dirgone/dirgone" \
    "$TMP/homes/dirempty/dirempty" "$TMP/homes/c:d/foo" "$TMP/homes/baddir"
printf '%s\n' 'dir = foo' > "$TMP/homes/100_foo/ccd2.conf"
printf '%s\n' 'dir=foo' > "$TMP/homes/dirgone/ccd2.conf"
printf '%s\n' 'dir=' > "$TMP/homes/dirempty/ccd2.conf"
printf '%s\n' 'dir=foo' > "$TMP/homes/c:d/ccd2.conf"
assert_eq "dir: from ccd2.conf"            "foo" "$(project_dir_name "$TMP/homes/100_foo")"
assert_eq "dir: empty is not set"          "dirempty" "$(project_dir_name "$TMP/homes/dirempty")"
assert_eq "dir: home dir"                  "$TMP/homes/100_foo" "$(resolve_home "$TMP/homes/100_foo")"
assert_eq "dir: its project dir"           "$TMP/homes/100_foo" "$(resolve_home "$TMP/homes/100_foo/foo/")"
assert_eq "dir: . in the project dir"      "$TMP/homes/100_foo" "$(cd "$TMP/homes/100_foo/foo" && resolve_home .)"
assert_fails "dir: subdir named like home" "is not a ccd project home" resolve_home "$TMP/homes/100_foo/100_foo"
assert_fails "dir: no project dir"   "project home '$TMP/homes/dirgone' has no foo/ directory" \
    resolve_home "$TMP/homes/dirgone"
assert_fails "dir: ':' in home name still refused" "contains ':'" resolve_home "$TMP/homes/c:d"
for d in a/b /abs . .. a:b ccd2.conf; do
    printf 'dir=%s\n' "$d" > "$TMP/homes/baddir/ccd2.conf"
    assert_fails "dir: '$d' refused" "$TMP/homes/baddir/ccd2.conf: dir: '$d' is not usable" \
        resolve_home "$TMP/homes/baddir"
done
printf '%s\n' 'nope=1' > "$TMP/homes/baddir/ccd2.conf"
assert_fails "dir: invalid conf"     "unknown key 'nope'" resolve_home "$TMP/homes/baddir"

assert_eq "path: absolute"                 "/x/y" "$(expand_path /x/y /base)"
assert_eq "path: relative"                 "/base/x/y" "$(expand_path x/y /base)"
# shellcheck disable=SC2088  # the literal ~ is what expand_path gets
assert_eq "path: ~/"                       "$HOME/x" "$(expand_path '~/x' /base)"
assert_eq "path: ~"                        "$HOME" "$(expand_path '~' /base)"
assert_eq "path: ~user untouched"          "/base/~bob/x" "$(expand_path '~bob/x' /base)"

reset_conf
apply_conf $'name=My Name\nports=8000\nmount=../lib\nmount=/abs/lib:rw\nmount=~/x:ro' home.conf /h/app
assert_eq "home conf: scalars"             "My Name|8000" "$cfg_name|$cfg_ports"
assert_eq "home conf: mounts appended, expanded" "/h/app/../lib:ro|/abs/lib:rw|$HOME/x:ro" \
    "${cfg_mounts[0]}|${cfg_mounts[1]}|${cfg_mounts[2]}"
assert_fails "home conf: mount path with :" "home.conf: mount path 'a:b' contains ':'" apply_conf 'mount=a:b:rw' home.conf /h/app
assert_fails "home conf: mount empty"     "home.conf: mount expects <dir>[:ro|:rw], got ':rw'" apply_conf 'mount=:rw' home.conf /h/app

split_mount_spec 'a b'
assert_eq "mount spec: default ro"         "a b|ro" "$mount_path|$mount_mode"
split_mount_spec 'a:rw'
assert_eq "mount spec: rw"                 "a|rw" "$mount_path|$mount_mode"
split_mount_spec 'a:ro'
assert_eq "mount spec: ro"                 "a|ro" "$mount_path|$mount_mode"
assert_fails "mount spec: other mode"     "--mount: mount path 'a:x' contains ':'" split_mount_spec 'a:x' --mount

# ---------------------------------------------------------------------------
# set_conf_profile
# ---------------------------------------------------------------------------
printf '%s\n' '# c' '  profile = old' 'ports=1' 'profile=second' > "$TMP/p.conf"
set_conf_profile "$TMP/p.conf" claude-minimal
assert_eq "set profile: first line replaced" $'# c\nprofile=claude-minimal\nports=1\nprofile=second' "$(cat "$TMP/p.conf")"
printf '%s' 'ports=1' > "$TMP/p2.conf"
set_conf_profile "$TMP/p2.conf" claude-minimal
assert_eq "set profile: appended"          $'ports=1\nprofile=claude-minimal' "$(cat "$TMP/p2.conf")"
printf '%s\n' '#profile=commented' > "$TMP/p3.conf"
set_conf_profile "$TMP/p3.conf" claude-minimal
assert_eq "set profile: comment kept"      $'#profile=commented\nprofile=claude-minimal' "$(cat "$TMP/p3.conf")"
chmod 640 "$TMP/p3.conf"
set_conf_profile "$TMP/p3.conf" python
assert_eq "set profile: mode kept"         "640" "$(stat -c %a "$TMP/p3.conf" 2>/dev/null || stat -f %Lp "$TMP/p3.conf")"
{ printf '\xef\xbb\xbf'; printf '%s\n' 'profile=old' 'ports=1'; } > "$TMP/p4.conf"
set_conf_profile "$TMP/p4.conf" python
assert_eq "set profile: BOM dropped, line found" $'profile=python\nports=1' "$(cat "$TMP/p4.conf")"

# ---------------------------------------------------------------------------
# init_home (real profiles)
# ---------------------------------------------------------------------------
out="$(init_home "$TMP/init/new home" python)"
assert_contains "init: message"            "Created project home $TMP/init/new home (profile python)" "$out"
assert_eq "init: project dir created"      "yes" "$([[ -d "$TMP/init/new home/new home" ]] && echo yes)"
assert_contains "init: message names project dir" "Put the project into $TMP/init/new home/new home" "$out"
assert_eq "init: conf valid, profile set"  "python" \
    "$(conf_value "$(conf_read "$TMP/init/new home/ccd2.conf" "$HOME_KEYS")" profile)"
assert_eq "init: conf only sets profile"   "profile=python" "$(conf_read "$TMP/init/new home/ccd2.conf" "$HOME_KEYS")"
# Every key is in the new file, the optional ones as comments
out="$(cat "$TMP/init/new home/ccd2.conf")"
for k in $HOME_KEYS; do
    assert_contains "init: conf shows key $k=" "
$k=" "${out//$'\n#'/$'\n'}"
done
assert_fails "init: twice"           "already is a ccd project home" init_home "$TMP/init/new home" python
mkdir -p "$TMP/init/moved/moved/src"
init_home "$TMP/init/moved" python > /dev/null
assert_eq "init: existing project dir kept" "yes" "$([[ -d "$TMP/init/moved/moved/src" ]] && echo yes)"
mkdir -p "$TMP/init/project/src"
assert_fails "init: inside a project" "holds more than project/" init_home "$TMP/init/project" python
mkdir -p "$TMP/init/dotfile" && touch "$TMP/init/dotfile/.git"
assert_fails "init: dotfile counts"   "holds more than dotfile/" init_home "$TMP/init/dotfile" python
mkdir -p "$TMP/init/pkg/pkg" && touch "$TMP/init/pkg/pyproject.toml"
assert_fails "init: package named like project" "holds more than pkg/" init_home "$TMP/init/pkg" python
assert_fails "init: ':' refused"     "contains ':'" init_home "$TMP/init/a:b" python
assert_eq "init: ':' creates nothing"      "no" "$([[ -e "$TMP/init/a:b" ]] && echo yes || echo no)"
assert_eq "init: refused leaves no conf"   "no" "$([[ -e "$TMP/init/project/ccd2.conf" ]] && echo yes || echo no)"
assert_fails "init: unknown profile" "unknown profile 'nope'" init_home "$TMP/init/other" nope
assert_eq "init: unknown profile creates nothing" "no" "$([[ -e "$TMP/init/other" ]] && echo yes || echo no)"
mkdir -p "$TMP/init/100_foo/foo/src"
assert_fails "init: other subdir without --dir" "ccd init --dir <name of subdirectory> <home>" \
    init_home "$TMP/init/100_foo" python
out="$(cd "$TMP/init/100_foo" && init_home . python foo/)"
assert_contains "init --dir: message"      "Using the existing project directory $TMP/init/100_foo/foo, run: ccd ." "$out"
assert_eq "init --dir: conf"               $'profile=python\ndir=foo' \
    "$(conf_read "$TMP/init/100_foo/ccd2.conf" "$HOME_KEYS")"
assert_eq "init --dir: project dir kept"   "yes" "$([[ -d "$TMP/init/100_foo/foo/src" ]] && echo yes)"
assert_eq "init --dir: no dir named like home" "no" "$([[ -e "$TMP/init/100_foo/100_foo" ]] && echo yes || echo no)"
assert_eq "init --dir: home resolves"      "$TMP/init/100_foo" "$(resolve_home "$TMP/init/100_foo/foo")"
init_home "$TMP/init/200 foo" python "My Foo" > /dev/null
assert_eq "init --dir: created, literal"   "My Foo" "$([[ -d "$TMP/init/200 foo/My Foo" ]] && project_dir_name "$TMP/init/200 foo")"
mkdir -p "$TMP/init/sib/bla" "$TMP/init/sib/blubb" && echo note > "$TMP/init/sib/notes.txt" && touch "$TMP/init/sib/.hidden"
out="$(init_home "$TMP/init/sib" python bla)"
assert_contains "init --dir: other entries allowed" "Using the existing project directory $TMP/init/sib/bla" "$out"
assert_eq "init --dir: other entries untouched" ".hidden bla blubb ccd2.conf notes.txt note" \
    "$(cd "$TMP/init/sib" && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ')$(cat "$TMP/init/sib/notes.txt")"
assert_fails "init --dir: twice"     "already is a ccd project home" init_home "$TMP/init/sib" python blubb
mkdir -p "$TMP/init/sibnew/blubb"
out="$(init_home "$TMP/init/sibnew" python bla)"
assert_contains "init --dir: created next to others" "Put the project into $TMP/init/sibnew/bla, then" "$out"
assert_eq "init --dir: dir created next to others" "yes" "$([[ -d "$TMP/init/sibnew/bla" ]] && echo yes)"
mkdir -p "$TMP/init/same/same" "$TMP/init/same/helpers"
init_home "$TMP/init/same" python same > /dev/null
assert_eq "init --dir: named like home, other entries" "$TMP/init/same" "$(resolve_home "$TMP/init/same/same")"
for d in a/b / . .. a:b ccd2.conf ' a' 'a ' $'a\nb'; do
    assert_fails "init --dir: '$d' refused" "--dir: '$d' is not usable" init_home "$TMP/init/300" python "$d"
done
assert_eq "init --dir: refused creates nothing" "no" "$([[ -e "$TMP/init/300" ]] && echo yes || echo no)"

# ---------------------------------------------------------------------------
# needs_rebuild (podman stubbed as a function)
# ---------------------------------------------------------------------------
# shellcheck disable=SC2317  # called indirectly by needs_rebuild
podman() {
    case "$1 $2" in
        "image exists") return "$STUB_RC" ;;
        "image inspect") echo 456 ;;  # an older ccd2.src-hash label
    esac
}
STUB_RC=0;   needs_rebuild img:123; assert_eq "rebuild: image exists, old label -> no" "1" "$?"
STUB_RC=1;   needs_rebuild img:123; assert_eq "rebuild: no image -> yes"     "0" "$?"
STUB_RC=125; needs_rebuild img:123; assert_eq "rebuild: podman error -> yes" "0" "$?"
unset -f podman
unset STUB_RC

# ---------------------------------------------------------------------------
# main: smoke tests with a stub podman executable
# ---------------------------------------------------------------------------
mkdir -p "$TMP/bin" "$TMP/home/.claude" "$TMP/work/My App/My App" "$TMP/work/ref lib" "$TMP/work/old"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"
cat > "$TMP/bin/podman" <<'EOF'
#!/usr/bin/env bash
{ printf 'podman'; printf ' [%s]' "$@"; printf '\n'; } >> "$PODMAN_LOG"
# STUB_ENV_COPY: gets the podman commands that see the API token's value
if [[ -n "${STUB_ENV_COPY:-}" && -n "${ANTHROPIC_AUTH_TOKEN:-}" ]]; then
    echo "$1" >> "$STUB_ENV_COPY"
fi
# STUB_IMAGES: space-separated images that exist
if [[ "$1 $2" == "image exists" ]]; then
    [[ " ${STUB_IMAGES:-} " == *" $3 "* ]]
    exit
fi
if [[ "$1 $2" == "image inspect" ]]; then
    # The label names (check_requires): STUB_LABELS, default all capabilities
    if [[ "$4" == *range* ]]; then
        printf '%s \n' "${STUB_LABELS-ccd2.src-hash ccd2.provides.zsh ccd2.provides.uv ccd2.provides.venv ccd2.provides.firewall ccd2.provides.playwright ccd2.provides.claude}"
        exit 0
    fi
    # User and working dir (check_contract): STUB_CONTRACT
    if [[ "$4" == *Config.User* ]]; then
        printf '%s\n' "${STUB_CONTRACT-node|/workspace}"
        exit 0
    fi
    exit 125
fi
# podman images: STUB_LIST (one image per line); podman rmi fails for STUB_RMI_FAIL
if [[ "$1" == images ]]; then
    printf '%s\n' "${STUB_LIST:-}"
    exit 0
fi
if [[ "$1" == rmi && " ${STUB_RMI_FAIL:-} " == *" $2 "* ]]; then
    exit 2
fi
# podman run of prepare_image (--entrypoint /bin/true): exits with STUB_PREPARE_RC
if [[ "$1" == run && " $* " == *" --entrypoint /bin/true "* ]]; then
    exit "${STUB_PREPARE_RC:-0}"
fi
# podman run: appends a command to the file STUB_APPEND_TO, exits with STUB_RUN_RC;
# copies the mounted firewall policy to STUB_FIREWALL_COPY (and writes
# STUB_FIREWALL_COPY.auto if the auto marker is mounted and exists)
if [[ "$1" == run ]]; then
    if [[ -n "${STUB_FIREWALL_COPY:-}" ]]; then
        for a in "$@"; do
            case "$a" in
                *:/etc/ccd2/firewall.conf:ro) cp "${a%:/etc/ccd2/firewall.conf:ro}" "$STUB_FIREWALL_COPY" ;;
                *:/etc/ccd2/firewall-auto:ro)
                    if [[ -f "${a%:/etc/ccd2/firewall-auto:ro}" ]]; then
                        echo marker > "$STUB_FIREWALL_COPY.auto"
                    fi
                    ;;
            esac
        done
    fi
    if [[ -n "${STUB_APPEND_TO:-}" ]]; then
        echo 'echo REREAD-MARKER' >> "$STUB_APPEND_TO"
    fi
    exit "${STUB_RUN_RC:-0}"
fi
EOF
chmod +x "$TMP/bin/podman"

# run_ccd [env assignments...] -- [ccd args...]: runs ccd as a process,
# prints its podman log; stdout/stderr go to $TMP/out / $TMP/err
run_ccd() {
    local envs=()
    while [[ "$1" != "--" ]]; do envs+=("$1"); shift; done
    shift
    : > "$TMP/podman.log"
    (cd "$TMP/work" && env -u ANTHROPIC_AUTH_TOKEN -u CCD2_SKIP_KEY_CHECK \
        PATH="$TMP/bin:$PATH" HOME="$TMP/home" USER=tester \
        CCD2_CACHE="" CCD2_CACHE_UV="$TMP/uv-main" PODMAN_LOG="$TMP/podman.log" \
        ${envs[@]+"${envs[@]}"} "$BASH" "$CCD" "$@") < /dev/null > "$TMP/out" 2> "$TMP/err"
    echo "rc=$?"
    cat "$TMP/podman.log"
}

# built_tags <podman log>: the -t images of the builds, without the tags
built_tags() {
    grep -F '[build]' <<< "$1" | sed 's/^podman \[build\] \[-t\] \[\([^]:]*\):[^]]*\].*/\1/' | tr '\n' ' ' | sed 's/ $//'
}

# The real profiles' steps
expand_steps "$(profile_chain bach-current)"
step_images_of
BC_STEP_IMAGES=("${step_images[@]}")
BC_RUN="$run_image"
BC_UP_TO_DATE="${step_images[*]}"
DEV_IMAGE="${step_images[0]}"
expand_steps "$(profile_chain python)"
step_images_of
PY_RUN="$run_image"
PY_UP_TO_DATE="${step_images[*]}"
expand_steps "$(profile_chain claude-minimal)"
step_images_of
CLAUDE_MINIMAL_RUN="$run_image"
CLAUDE_MINIMAL_UP_TO_DATE="${step_images[*]}"
expand_steps "$(profile_chain minimal)"
step_images_of
MINIMAL_RUN="$run_image"
MINIMAL_UP_TO_DATE="${step_images[*]}"
BC_ALIAS="localhost/ccd2-profile-bach-current:latest"
# main runs a copy of ccd next to copies of the real contract, cores, kits and
# profiles: the site settings of this checkout (site/) belong to the developer
# and would change the results
REPO_DIR="$TMP/real"
mkdir -p "$REPO_DIR/bin" "$REPO_DIR/lib"
cp "$CCD" "$REPO_DIR/bin/ccd"
cp -R "$REAL_CONTRACT_DIR" "$REAL_CORES_DIR" "$REAL_KITS_DIR" "$REAL_PROFILES_DIR" "$REPO_DIR/lib/"
CCD="$REPO_DIR/bin/ccd"

log="$(run_ccd -- "My App")"
assert_contains "main: exit 0"             "rc=0" "$log"
assert_eq "main: builds core, kits, then bach-current's Dockerfile" \
    "localhost/ccd2-core-core-dev localhost/ccd2-kit-agent-essentials localhost/ccd2-kit-git localhost/ccd2-kit-zsh localhost/ccd2-kit-uvpython localhost/ccd2-kit-markdown localhost/ccd2-kit-firewall localhost/ccd2-kit-claude localhost/ccd2-kit-playwright localhost/ccd2-kit-media localhost/ccd2-profile-bach-current" \
    "$(built_tags "$log")"
assert_contains "main: core tag is fingerprinted" "[build] [-t] [$DEV_IMAGE]" "$log"
assert_contains "main: core FROM node" \
    "[build] [-t] [$DEV_IMAGE] [--build-arg] [CCD2_FROM=docker.io/library/node:24-trixie] [--build-arg] [TZ=" "$log"
assert_eq "main: only the claude kit gets the host user" "localhost/ccd2-kit-claude" \
    "$(built_tags "$(grep -F '[HOST_USER=tester]' <<< "$log")")"
assert_contains "main: core context contract/" "[$REPO_DIR/lib/contract]" "$log"
assert_contains "main: first kit FROM core" \
    "[build] [-t] [${BC_STEP_IMAGES[1]}] [--build-arg] [CCD2_BASE_IMAGE=$DEV_IMAGE] [--label] [ccd2.provides.agent-essentials=1] [--label] [ccd2.kits=agent-essentials]" "$log"
assert_contains "main: uvpython labels" \
    "[--label] [ccd2.provides.uvpython=1] [--label] [ccd2.provides.uv=1] [--label] [ccd2.provides.venv=1] [--label] [ccd2.kits=agent-essentials git zsh uvpython]" "$log"
assert_contains "main: kit context"        "[$REPO_DIR/lib/kits/zsh]" "$log"
assert_contains "main: bach-current FROM last kit" \
    "[build] [-t] [$BC_RUN] [--build-arg] [CCD2_BASE_IMAGE=${BC_STEP_IMAGES[9]}] [--build-arg] [CCD2_SRC_HASH=" "$log"
assert_contains "main: build context"      "[$REPO_DIR/lib/profiles/bach-current]" "$log"
assert_contains "main: contract checked"   "[image] [inspect] [--format] [{{.Config.User}}|{{.Config.WorkingDir}}] [$BC_RUN]" "$log"
assert_contains "main: alias tagged"       "[tag] [$BC_RUN] [$BC_ALIAS]" "$log"
assert_eq "main: built image prepared, then the container" "[/bin/true] [$BC_RUN]|[-i]" \
    "$(grep -F '[run]' <<< "$log" | sed -n '1s/.*\(\[\/bin\/true\] \[[^]]*\]\).*/\1/p; 2s/.*\(\[-i\]\).*/\1/p' | paste -sd '|')"
assert_contains "main: prepare shown"      "Preparing image $BC_RUN for your user" "$(cat "$TMP/out")"
assert_contains "main: labels checked"     "[image] [inspect] [--format] [{{ range" "$log"
assert_contains "main: container name"     "[--name] [ccd2-my-app-" "$log"
assert_contains "main: project mount"      "[-v] [$TMP/work/My App/My App:/workspace/My App]" "$log"
assert_contains "main: working dir"        "[-w] [/workspace/My App]" "$log"
assert_contains "main: CCD2_PROJECT_DIR"    "[-e] [CCD2_PROJECT_DIR=/workspace/My App]" "$log"
assert_contains "main: CCD2_PROFILE"       "[-e] [CCD2_PROFILE=bach-current]" "$log"
assert_contains "main: banner project dir" "Project dir      : $TMP/work/My App/My App (at /workspace/My App)" "$(cat "$TMP/out")"
assert_contains "main: claude mount"       "[-v] [$TMP/home/.claude:/home/node/.claude]" "$log"
assert_contains "main: uv mount"           "[-v] [$TMP/uv-main:/home/node/.cache/uv]" "$log"
assert_contains "main: venv volume"        "[-v] [ccd2-my-app-venv:/workspace/My App/.venv]" "$log"
assert_contains "main: playwright volume"  "[-v] [ccd2-playwright:/ms-playwright]" "$log"
assert_contains "main: firewall caps"      "[--cap-add] [NET_ADMIN] [--cap-add] [NET_RAW]" "$log"
assert_contains "main: userns"             "[--userns=keep-id:uid=1000,gid=1000]" "$log"
assert_contains "main: runs fingerprinted image, shell" "[$BC_RUN] [/bin/zsh]" "$log"
assert_not_contains "main: no -p by default" "[-p]" "$log"
assert_not_contains "main: no gitconfig when absent" ".gitconfig" "$log"
assert_not_contains "main: no update by default" "CCD2_UPDATE_CLAUDE" "$log"
assert_contains "main: banner profile"     "Profile          : bach-current" "$(cat "$TMP/out")"
assert_contains "main: banner profile description" \
    "Profile          : bach-current"$'\n'"                   $(conf_value "$(conf_of profile bach-current)" description)" \
    "$(cat "$TMP/out")"
assert_contains "main: banner firewall"    "Firewall hint    : firewall=<name> in site/site.conf or ccd2.conf" "$(cat "$TMP/out")"
assert_contains "main: banner= of the claude kit" \
    "Skip permissions : ccy (alias of claude --dangerously-skip-permissions)"$'\n'"Firewall " "$(cat "$TMP/out")"
for l in "Image   " "UV cache" "Ports" "Persistent" "Playwright"; do
    assert_not_contains "main: short banner without '$l'" "$l" "$(cat "$TMP/out")"
done

log="$(run_ccd -- --verbose "My App")"
assert_contains "main: verbose banner image" "Image            : $BC_ALIAS (rebuilding core core-dev, kit agent-essentials," "$(cat "$TMP/out")"
assert_contains "main: verbose banner rebuild list" "kit media, profile bach-current - source files changed)" "$(cat "$TMP/out")"
assert_contains "main: verbose banner uv"  "UV cache         : $TMP/uv-main" "$(cat "$TMP/out")"
assert_contains "main: verbose banner ports" "Ports            : none (use --ports to forward)" "$(cat "$TMP/out")"
assert_contains "main: verbose banner persistent" "Persistent       : /persistent" "$(cat "$TMP/out")"
assert_contains "main: verbose banner playwright" "Playwright       : /ms-playwright" "$(cat "$TMP/out")"
log="$(run_ccd CCD2_VERBOSE=1 -- "My App")"
assert_contains "main: CCD2_VERBOSE banner" "Image            : $BC_ALIAS" "$(cat "$TMP/out")"

log="$(run_ccd -- --verbose --rebuild --update-claude --ports 8000 --mount "ref lib" "My App")"
assert_contains "main: --rebuild no cache" "[build] [-t] [$BC_RUN] [--no-cache]" "$log"
assert_contains "main: --rebuild core too" "[build] [-t] [$DEV_IMAGE] [--no-cache]" "$log"
assert_contains "main: --rebuild banner"   "(full rebuild - no cache)" "$(cat "$TMP/out")"
assert_contains "main: mount ro"           "[-v] [$TMP/work/ref lib:/workspace/ref lib:ro]" "$log"
assert_contains "main: ports, update"      "[-p] [127.0.0.1:8000-8009:8000-8009] [-e] [CCD2_UPDATE_CLAUDE=1]" "$log"
assert_contains "main: banner ports"       "Ports            : 8000-8009 (only from this computer)" "$(cat "$TMP/out")"
assert_contains "main: banner mount"       "Mount            : $TMP/work/ref lib (at /workspace/ref lib, read-only)" "$(cat "$TMP/out")"
assert_contains "main: banner bind note"   "must bind to 0.0.0.0" "$(cat "$TMP/out")"

log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" -- "My App")"
assert_not_contains "main: no build when all images exist" "[build]" "$log"
assert_contains "main: up to date still tags" "[tag] [$BC_RUN] [$BC_ALIAS]" "$log"
assert_contains "main: still runs"         "[run] [--rm]" "$log"
assert_not_contains "main: up to date -> no prepare" "[/bin/true]" "$log"
log="$(run_ccd STUB_IMAGES="${BC_UP_TO_DATE/$DEV_IMAGE/}" -- "My App")"
assert_contains "main: missing core built" "[build] [-t] [$DEV_IMAGE]" "$log"
assert_not_contains "main: later steps up to date" "[build] [-t] [${BC_STEP_IMAGES[1]}]" "$log"

log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" STUB_CONTRACT="root|/workspace" -- "My App")"
assert_contains "main: broken contract exits 1" "rc=1" "$log"
assert_contains "main: broken contract message" "breaks the ccd contract" "$(cat "$TMP/err")"
assert_not_contains "main: broken contract runs no container" "[run]" "$log"

log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" STUB_LABELS="ccd2.src-hash ccd2.provides.uv" -- "My App")"
assert_contains "main: missing capability exits 1" "rc=1" "$log"
assert_contains "main: missing capability message" "the image of profile 'bach-current' ($BC_RUN) lacks" "$(cat "$TMP/err")"
assert_contains "main: missing feature listed" "feature 'playwright' needs label ccd2.provides.playwright" "$(cat "$TMP/err")"
assert_not_contains "main: missing capability runs no container" "[run]" "$log"

log="$(run_ccd CCD2_CACHE_UV= STUB_IMAGES="$CLAUDE_MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash ccd2.provides.firewall ccd2.provides.claude" -- --profile claude-minimal "My App")"
assert_contains "claude-minimal: exit 0"             "rc=0" "$log"
assert_not_contains "claude-minimal: no build"       "[build]" "$log"
assert_contains "claude-minimal: last kit image, claude without prompts" "[$CLAUDE_MINIMAL_RUN] [claude] [--dangerously-skip-permissions]" "$log"
assert_contains "claude-minimal: run image is the kit's" "localhost/ccd2-kit-claude:" "$CLAUDE_MINIMAL_RUN"
assert_contains "claude-minimal: claude mount" "[-v] [$TMP/home/.claude:/home/node/.claude]" "$log"
assert_contains "claude-minimal: alias"              "[tag] [$CLAUDE_MINIMAL_RUN] [localhost/ccd2-profile-claude-minimal:latest]" "$log"
assert_not_contains "claude-minimal: no venv"        "venv" "$log"
assert_not_contains "claude-minimal: no playwright"  "playwright" "$log"
assert_contains "claude-minimal: firewall caps" "[--cap-add] [NET_ADMIN]" "$log"
assert_contains "claude-minimal: saved"              "profile=claude-minimal" "$(cat "$TMP/work/My App/ccd2.conf")"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

# Firewall policy in main: python has the firewall kit; site settings from the
# mirror install's site/
FW_STATE="$TMP/home/.local/state/ccd2/firewall"
printf '%s\n' 'profile=python' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" STUB_FIREWALL_COPY="$TMP/fwcopy" -- "My App")"
assert_contains "fw main: exit 0"           "rc=0" "$log"
assert_contains "fw main: policy mounted read-only" ":/etc/ccd2/firewall.conf:ro]" "$log"
assert_not_contains "fw main: no selection, no auto marker" "firewall-auto" "$log"
assert_eq "fw main: no selection, empty policy" "" "$(cat "$TMP/fwcopy")"
assert_contains "fw main: banner network open" "Firewall         : off - network open, no profile selected" "$(cat "$TMP/out")"
assert_contains "fw main: banner hint" "Firewall hint    : firewall=<name> in site/site.conf or ccd2.conf" "$(cat "$TMP/out")"
assert_not_contains "fw main: no reminder without a profile" "Firewall reminder" "$(cat "$TMP/out")"
assert_eq "fw main: files removed after the run" "" "$(ls -A "$FW_STATE")"
rm -f "$TMP/fwcopy"*

mkdir -p "$REPO_DIR/site/firewall"
cp "$INSTALLED_DIR/site.examples/home/firewall/home.conf" "$REPO_DIR/site/firewall/"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" STUB_FIREWALL_COPY="$TMP/fwcopy" -- --firewall home "My App")"
assert_contains "fw main: --firewall home, exit 0" "rc=0" "$log"
assert_contains "fw main: policy file per container" "[-v] [$FW_STATE/ccd2-my-app-" "$log"
assert_contains "fw main: auto marker mounted" ":/etc/ccd2/firewall-auto:ro]" "$log"
assert_eq "fw main: auto marker existed during the run" "marker" "$(cat "$TMP/fwcopy.auto")"
assert_contains "fw main: policy header" "# Firewall policy 'home' of ccd2-my-app-" "$(cat "$TMP/fwcopy")"
assert_contains "fw main: policy lines" $'description=home: Anthropic, npm, GitHub, VS Code, SSH\nallow=api.anthropic.com' "$(cat "$TMP/fwcopy")"
assert_contains "fw main: banner on" "Firewall         : home - home: Anthropic, npm, GitHub, VS Code, SSH" "$(cat "$TMP/out")"
assert_not_contains "fw main: no reminder when on" "Firewall reminder" "$(cat "$TMP/out")"
assert_not_contains "fw main: resolved lines only with --verbose" "allow=api.anthropic.com" "$(cat "$TMP/out")"
assert_eq "fw main: both files removed" "" "$(ls -A "$FW_STATE")"
assert_not_contains "fw main: not saved" "firewall" "$(cat "$TMP/work/My App/ccd2.conf")"
rm -f "$TMP/fwcopy"*

# Site settings: env= before the project's, the site firewall default, a site
# profile with the gateway of ANTHROPIC_BASE_URL
mkdir -p "$REPO_DIR/site/firewall"
printf '%s\n' 'env=ANTHROPIC_BASE_URL=https://gw.example.com/v1' 'env=SITE_ONLY=1' 'firewall=corp' \
    'firewall-allow=pkg.example.com' 'token-env=MY_TOKEN' > "$REPO_DIR/site/site.conf"
printf '%s\n' 'description=Corporate gateway' 'allow-gateway=yes' 'dns=resolver' > "$REPO_DIR/site/firewall/corp.conf"
printf '%s\n' 'profile=python' 'env=SITE_ONLY=2' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" STUB_FIREWALL_COPY="$TMP/fwcopy" -- --verbose "My App")"
assert_contains "fw site: exit 0"           "rc=0" "$log"
assert_contains "fw site: site env, then the project's" "[-e] [ANTHROPIC_BASE_URL=https://gw.example.com/v1] [-e] [SITE_ONLY=1] [-e] [SITE_ONLY=2]" "$log"
assert_contains "fw site: gateway and firewall-allow resolved" $'description=Corporate gateway\nallow=gw.example.com:443\ndns=resolver\nallow=pkg.example.com' "$(cat "$TMP/fwcopy")"
assert_contains "fw site: written from the site profile" "written by ccd from $REPO_DIR/site/firewall/corp.conf" "$(cat "$TMP/fwcopy")"
assert_contains "fw site: banner"           "Firewall         : corp - Corporate gateway" "$(cat "$TMP/out")"
assert_contains "fw site: verbose profile file" "Firewall profile : $REPO_DIR/site/firewall/corp.conf" "$(cat "$TMP/out")"
assert_contains "fw site: verbose resolved lines" "                   allow=gw.example.com:443" "$(cat "$TMP/out")"
assert_contains "fw site: token variable not set, no terminal: warned" \
    "Warning: no API token for https://gw.example.com/v1: MY_TOKEN is not set" "$(cat "$TMP/err")"
assert_not_contains "fw site: no token passed" "ANTHROPIC_AUTH_TOKEN" "$log"
rm -f "$TMP/fwcopy"*

log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" STUB_FIREWALL_COPY="$TMP/fwcopy" -- --firewall off "My App")"
assert_contains "fw site: --firewall off, exit 0" "rc=0" "$log"
assert_not_contains "fw site: --firewall off, no marker" "firewall-auto" "$log"
assert_contains "fw site: --firewall off keeps the policy" "allow=gw.example.com:443" "$(cat "$TMP/fwcopy")"
assert_contains "fw site: --firewall off banner" "Firewall         : off (manual profile: corp - Corporate gateway)" "$(cat "$TMP/out")"
assert_contains "fw site: --firewall off reminder" "Firewall reminder: sudo /usr/local/bin/init-firewall.sh" "$(cat "$TMP/out")"
rm -f "$TMP/fwcopy"*

# The API token of the gateway: by name only, checked with curl (a stub: answers
# STUB_HTTP, logs its arguments and stdin)
mkdir -p "$TMP/curl-bin"
cat > "$TMP/curl-bin/curl" <<'EOF'
#!/usr/bin/env bash
{ printf 'curl'; printf ' [%s]' "$@"; printf '\n'; } >> "$CURL_LOG"
cat >> "$CURL_LOG.stdin"
[[ -n "${STUB_HTTP:-}" ]] || exit 6
printf '%s' "$STUB_HTTP"
EOF
chmod +x "$TMP/curl-bin/curl"
# run_token [env assignments...] -- [ccd args...]: run_ccd with that curl
run_token() {
    rm -f "$TMP/curl.log" "$TMP/curl.log.stdin"
    touch "$TMP/curl.log" "$TMP/curl.log.stdin"
    run_ccd PATH="$TMP/curl-bin:$TMP/bin:$PATH" CURL_LOG="$TMP/curl.log" STUB_IMAGES="$PY_UP_TO_DATE" "$@"
}
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=200 -- "My App")"
assert_contains "token: exit 0"            "rc=0" "$log"
assert_contains "token: passed by name"    "[-e] [ANTHROPIC_AUTH_TOKEN]" "$log"
assert_contains "token: checked at the gateway" "[https://gw.example.com/v1/v1/models]" "$(cat "$TMP/curl.log")"
assert_eq "token: header on curl's stdin"  'header = "Authorization: Bearer s3cret"' "$(cat "$TMP/curl.log.stdin")"
assert_not_contains "token: on no command line, in no output" "s3cret" \
    "$log$(cat "$TMP/curl.log" "$TMP/out" "$TMP/err")"
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=200 STUB_IMAGES= STUB_ENV_COPY="$TMP/envcopy" -- "My App")"
assert_eq "token: only podman run gets the value" "run" "$(cat "$TMP/envcopy")"
for status in 401 403; do
    log="$(run_token MY_TOKEN=s3cret STUB_HTTP=$status -- "My App")"
    assert_contains "token: HTTP $status exits 1" "rc=1" "$log"
    assert_contains "token: HTTP $status message" "the gateway rejected the API token (HTTP $status)" "$(cat "$TMP/err")"
    assert_not_contains "token: HTTP $status starts nothing" "[run]" "$log"
done
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=404 -- "My App")"
assert_contains "token: another status is no rejection" "rc=0" "$log"
assert_not_contains "token: another status, no warning" "API token" "$(cat "$TMP/err")"
log="$(run_token MY_TOKEN=s3cret -- "My App")"
assert_contains "token: no answer, starts" "[-e] [ANTHROPIC_AUTH_TOKEN]" "$log"
assert_contains "token: no answer, warned" "could not check the API token" "$(cat "$TMP/err")"
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=401 -- --no-key-check "My App")"
assert_contains "token: --no-key-check"    "rc=0" "$log"
assert_eq "token: --no-key-check, no request" "" "$(cat "$TMP/curl.log")"
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=401 CCD2_SKIP_KEY_CHECK=1 -- "My App")"
assert_contains "token: CCD2_SKIP_KEY_CHECK=1" "rc=0" "$log"
log="$(run_token MY_TOKEN='a"b' STUB_HTTP=200 -- "My App")"
assert_contains "token: with a quote refused" "the API token contains" "$(cat "$TMP/err")"
assert_not_contains "token: with a quote, not shown" 'a"b' "$(cat "$TMP/err")"
printf '%s\n' 'profile=python' 'env=ANTHROPIC_API_KEY=k' > "$TMP/work/My App/ccd2.conf"
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=200 -- "My App")"
assert_not_contains "token: a key in env= wins" "[ANTHROPIC_AUTH_TOKEN]" "$log"
log="$(run_token MY_TOKEN=s3cret STUB_HTTP=200 -- fetch playwright)"
assert_not_contains "token: not for ccd fetch" "ANTHROPIC_AUTH_TOKEN" "$log"
# The gateway of a project, the default variable, no site settings
mv "$REPO_DIR/site/site.conf" "$TMP/site.conf.gw"
printf '%s\n' 'profile=python' > "$TMP/work/My App/ccd2.conf"
log="$(run_token ANTHROPIC_AUTH_TOKEN=s3cret STUB_HTTP=200 -- "My App")"
assert_not_contains "token: no gateway, the variable stays on the host" "ANTHROPIC_AUTH_TOKEN" "$log"
printf '%s\n' 'profile=python' 'env=ANTHROPIC_BASE_URL=http://gw2:8080/' > "$TMP/work/My App/ccd2.conf"
log="$(run_token ANTHROPIC_AUTH_TOKEN=s3cret STUB_HTTP=200 -- "My App")"
assert_contains "token: gateway in ccd2.conf, default variable" "[-e] [ANTHROPIC_AUTH_TOKEN]" "$log"
assert_contains "token: slash at the end of the URL" "[http://gw2:8080/v1/models]" "$(cat "$TMP/curl.log")"
mv "$TMP/site.conf.gw" "$REPO_DIR/site/site.conf"

# get_api_token by itself: the prompt needs a terminal, which python3 provides
assert_fails "token: bad token-env=" "token-env expects a variable name, got 'a b'" get_api_token https://gw "a b"
assert_eq "token: token-env= without a gateway" "t0" "$(export T_VAR=t0; get_api_token "" T_VAR; echo "$api_token")"
if command -v python3 > /dev/null; then
    # prompt_token <input line>: what ccd takes from the terminal
    prompt_token() {
        # shellcheck disable=SC2016  # expanded by the inner bash
        python3 - "$1" "$BASH" -c 'source "$1"; unset ANTHROPIC_AUTH_TOKEN
            get_api_token https://gw ""; echo "token=<$api_token>"' _ "$REPO_DIR/bin/ccd" <<'EOF'
import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
out = b""
sent = False
while True:
    try:
        data = os.read(fd, 1024)
    except OSError:
        break
    if not data:
        break
    out += data
    if not sent and b"): " in out:
        os.write(fd, sys.argv[1].encode() + b"\n")
        sent = True
os.waitpid(pid, 0)
sys.stdout.write(out.decode())
EOF
    }
    out="$(prompt_token typed1)"
    assert_contains "token prompt: asks"   "API token for https://gw (input hidden" "$out"
    assert_contains "token prompt: taken"  "token=<typed1>" "$out"
    assert_eq "token prompt: not echoed"   "1" "$(grep -c typed1 <<< "$out")"
    assert_contains "token prompt: Enter = none" "token=<>" "$(prompt_token "")"
else
    echo "skipped: token prompt (no python3)"
fi

printf '%s\n' 'profile=python' 'firewall=off' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" STUB_FIREWALL_COPY="$TMP/fwcopy" -- "My App")"
assert_contains "fw site: firewall=off wins over the site" "Firewall         : off - network open, no profile selected" "$(cat "$TMP/out")"
assert_eq "fw site: firewall=off, empty policy" "" "$(cat "$TMP/fwcopy")"
rm -f "$TMP/fwcopy"*

printf '%s\n' 'profile=python' 'env=ANTHROPIC_BASE_URL=' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" -- "My App")"
assert_contains "fw site: gateway without URL exits 1" "rc=1" "$log"
assert_contains "fw site: gateway without URL message" "corp.conf: allow-gateway=yes needs ANTHROPIC_BASE_URL" "$(cat "$TMP/err")"
assert_not_contains "fw site: refused before podman" "podman" "$log"
printf '%s\n' 'profile=python' > "$TMP/work/My App/ccd2.conf"

log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- --profile minimal "My App")"
assert_contains "fw site: profile without the kit exits 1" "rc=1" "$log"
assert_contains "fw site: profile without the kit message" "firewall profile 'corp' needs the firewall kit, which profile 'minimal' does not have" "$(cat "$TMP/err")"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- --firewall off --profile minimal "My App")"
assert_contains "fw site: --firewall off without the kit, exit 0" "rc=0" "$log"
assert_not_contains "fw site: no policy without the kit" "firewall.conf" "$log"
assert_not_contains "fw site: no firewall banner without the kit" "Firewall" "$(cat "$TMP/out")"

rm -r "$REPO_DIR/site"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

log="$(run_ccd CCD2_CACHE_UV= STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- --profile minimal "My App")"
assert_contains "minimal: exit 0"          "rc=0" "$log"
assert_not_contains "minimal: no build"    "[build]" "$log"
assert_contains "minimal: core image, bash" "[$MINIMAL_RUN] [/bin/bash]" "$log"
assert_contains "minimal: run image is the core's" "localhost/ccd2-core-core-slim:" "$MINIMAL_RUN"
assert_contains "minimal: alias"           "[tag] [$MINIMAL_RUN] [localhost/ccd2-profile-minimal:latest]" "$log"
assert_not_contains "minimal: no venv"     "venv" "$log"
assert_not_contains "minimal: no playwright" "playwright" "$log"
assert_not_contains "minimal: no firewall caps" "NET_ADMIN" "$log"
assert_not_contains "minimal: /proc stays masked" "unmask" "$log"
assert_not_contains "minimal: no tun device" "/dev/net/tun" "$log"
assert_not_contains "minimal: no ~/.claude, claude volumes" "claude" "$(tr '[:upper:]' '[:lower:]' <<< "$log")"
assert_contains "minimal: saved"           "profile=minimal" "$(cat "$TMP/work/My App/ccd2.conf")"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" -- --update-claude --profile minimal "My App")"
assert_contains "minimal: --update-claude exits 1" "rc=1" "$log"
assert_contains "minimal: --update-claude message" "--update-claude needs the claude feature, which profile 'minimal' does not have" "$(cat "$TMP/err")"
assert_not_contains "minimal: --update-claude runs no podman" "podman" "$log"
printf '%s\n' 'profile=minimal' 'features=claude' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- "My App")"
assert_contains "minimal: features=claude refused" "feature 'claude' needs label ccd2.provides.claude" "$(cat "$TMP/err")"
assert_not_contains "minimal: features=claude runs no container" "[run]" "$log"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

touch "$TMP/home/.gitconfig"
log="$(run_ccd -- "My App")"
assert_contains "main: gitconfig mount"    "[-v] [$TMP/home/.gitconfig:/home/node/.gitconfig:ro] [-i]" "$log"
rm "$TMP/home/.gitconfig"

log="$(run_ccd -- "$TMP/work/My App/.")"
assert_contains "main: name from normalized path" "[--name] [ccd2-my-app-" "$log"
assert_contains "main: normalized project mount" "[-v] [$TMP/work/My App/My App:/workspace/My App]" "$log"

log="$(run_ccd -- nope)"
assert_contains "main: bad project exits 1" "rc=1" "$log"
assert_not_contains "main: bad project runs no podman" "podman" "$log"

log="$(run_ccd -- old)"
assert_contains "main: old-style dir exits 1" "rc=1" "$log"
assert_contains "main: old-style dir message" "is not a ccd project home" "$(cat "$TMP/err")"
assert_not_contains "main: old-style dir runs no podman" "podman" "$log"

log="$(run_ccd -- "My App/My App")"
assert_contains "main: project dir arg -> home" "[-v] [$TMP/work/My App/My App:/workspace/My App]" "$log"
assert_contains "main: project dir arg name" "[--name] [ccd2-my-app-" "$log"
assert_contains "main: banner home"        "Project home     : $TMP/work/My App" "$(cat "$TMP/out")"

log="$(run_ccd -- --profile nope "My App")"
assert_contains "main: unknown profile exits 1" "rc=1" "$log"
assert_contains "main: unknown profile message" "unknown profile 'nope'" "$(cat "$TMP/err")"
assert_not_contains "main: unknown profile runs no podman" "podman" "$log"
assert_eq "main: unknown profile not saved" "profile=bach-current" "$(cat "$TMP/work/My App/ccd2.conf")"

printf '%s\n' '# no profile' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "main: default profile"    "[$CLAUDE_MINIMAL_RUN] [claude] [--dangerously-skip-permissions]" "$log"
assert_eq "main: default not saved"        "# no profile" "$(cat "$TMP/work/My App/ccd2.conf")"
log="$(run_ccd -- --profile python "My App")"
assert_eq "main: --profile saved"          $'# no profile\nprofile=python' "$(cat "$TMP/work/My App/ccd2.conf")"
assert_contains "main: python runs its last kit" "[$PY_RUN] [/bin/zsh]" "$log"
assert_contains "main: python last kit is claude" "localhost/ccd2-kit-claude:" "$PY_RUN"

printf '%s\n' 'profile=bach-current' 'name=Other Name' 'ports=9000-9001' 'mount=../ref lib' \
    'env=FOO=bar' 'volume={project}-data:/data' 'cmd=claude --x' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "conf: exit 0"             "rc=0" "$log"
assert_contains "conf: name"               "[--name] [ccd2-other-name-" "$log"
assert_contains "conf: name in volumes"    "[ccd2-other-name-venv:/workspace/My App/.venv]" "$log"
assert_contains "conf: name keeps mount path" "[-v] [$TMP/work/My App/My App:/workspace/My App]" "$log"
assert_contains "conf: ports"              "[-p] [127.0.0.1:9000-9001:9000-9001]" "$log"
assert_contains "conf: mount relative to home" "[-v] [$TMP/work/ref lib:/workspace/ref lib:ro]" "$log"
assert_contains "conf: env"                "[-e] [FOO=bar]" "$log"
assert_contains "conf: volume"             "[-v] [ccd2-other-name-data:/data]" "$log"
assert_contains "conf: cmd split"          "[$BC_RUN] [claude] [--x]" "$log"
log="$(run_ccd -- --ports 7000 --cache-uv "$TMP/uv-flag2" --mount "$TMP/dirs:rw" "My App")"
assert_contains "conf: --ports wins"       "[-p] [127.0.0.1:7000-7009:7000-7009]" "$log"
assert_contains "main: --cache-uv wins"    "[-v] [$TMP/uv-flag2:/home/node/.cache/uv]" "$log"
assert_contains "conf: --mount adds, rw"   "[$TMP/work/ref lib:/workspace/ref lib:ro] [-v] [$TMP/dirs:/workspace/dirs]" "$log"
assert_contains "conf: banner rw mount"    "Mount            : $TMP/dirs (at /workspace/dirs, writable)" "$(cat "$TMP/out")"
log="$(run_ccd -- --ports 7000:lan "My App")"
assert_contains "ports: --ports :lan"      "[-p] [7000-7009:7000-7009]" "$log"
assert_contains "ports: banner :lan"       "Ports            : 7000-7009 (open to your network)" "$(cat "$TMP/out")"
printf '%s\n' 'profile=bach-current' 'ports=9000-9001:lan' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "ports: ports= :lan"       "[-p] [9000-9001:9000-9001]" "$log"
log="$(run_ccd -- --ports 7000 "My App")"
assert_contains "ports: --ports replaces ports= with :lan" "[-p] [127.0.0.1:7000-7009:7000-7009]" "$log"
printf '%s\n' 'profile=bach-current' 'mount=missing' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "conf: missing mount"      "'$TMP/work/My App/missing' is not a directory" "$(cat "$TMP/err")"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"
mkdir -p "$TMP/work/dup/ref lib"
ln -s "$TMP/work" "$TMP/work-link"
log="$(run_ccd -- --mount "ref lib" --mount "dup/ref lib" "My App")"
assert_contains "mount: duplicate name"    "at /workspace/ref lib: another mount is there" "$(cat "$TMP/err")"
assert_not_contains "mount: duplicate no run" "[run]" "$log"
log="$(run_ccd -- --mount "My App/My App" "My App")"
assert_contains "mount: project dir name"  "at /workspace/My App: that is the project directory" "$(cat "$TMP/err")"
log="$(run_ccd -- --mount / "My App")"
assert_contains "mount: root refused"      "cannot mount '/'" "$(cat "$TMP/err")"
log="$(run_ccd -- --mount "My App:rw" "My App")"
assert_contains "mount: rw home refused"   "cannot mount '$TMP/work/My App' writable" "$(cat "$TMP/err")"
log="$(run_ccd -- --mount "$TMP/work-link:rw" "My App")"
assert_contains "mount: rw ancestor via link refused" "cannot mount '$TMP/work-link' writable" "$(cat "$TMP/err")"
log="$(run_ccd -- --mount "$TMP/work" --mount "dup:rw" "My App")"
assert_contains "mount: ro ancestor ok"    "[-v] [$TMP/work:/workspace/work:ro]" "$log"
assert_contains "mount: rw elsewhere ok"   "[-v] [$TMP/work/dup:/workspace/dup]" "$log"
printf '%s\n' 'profile=bach-current' 'description=x' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "conf: profile-only key refused" "unknown key 'description'" "$(cat "$TMP/err")"
printf '%s\n' 'profile=bach-current' 'kits=media' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "conf: no kits= in ccd2.conf" "unknown key 'kits'" "$(cat "$TMP/err")"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

# Where the uv cache comes from (docs/adr/0011): --cache-uv > uv/ in --cache >
# CCD2_CACHE_UV > uv/ in CCD2_CACHE > the default. All four settings are given
# first; each step takes the winner away.
uv_mount() { grep -oE '\[[^]]*:/home/node/\.cache/uv\]' <<< "$1"; }
env_both=(CCD2_CACHE="$TMP/c-env" CCD2_CACHE_UV="$TMP/u-env")
log="$(run_ccd "${env_both[@]}" -- --cache "$TMP/c-flag" --cache-uv "$TMP/u-flag" "My App")"
assert_eq "cache order: --cache-uv"        "[$TMP/u-flag:/home/node/.cache/uv]" "$(uv_mount "$log")"
log="$(run_ccd "${env_both[@]}" -- --cache "$TMP/c-flag" "My App")"
assert_eq "cache order: --cache"           "[$TMP/c-flag/uv:/home/node/.cache/uv]" "$(uv_mount "$log")"
log="$(run_ccd "${env_both[@]}" -- "My App")"
assert_eq "cache order: CCD2_CACHE_UV"     "[$TMP/u-env:/home/node/.cache/uv]" "$(uv_mount "$log")"
log="$(run_ccd CCD2_CACHE="$TMP/c-env" CCD2_CACHE_UV= -- "My App")"
assert_eq "cache order: CCD2_CACHE"        "[$TMP/c-env/uv:/home/node/.cache/uv]" "$(uv_mount "$log")"
assert_eq "cache order: default unused so far" "no" "$([[ -e "$TMP/home/.cache" ]] && echo yes || echo no)"
log="$(run_ccd CCD2_CACHE_UV= -- --verbose "My App")"
assert_eq "cache order: default"           "[$TMP/home/.cache/ccd2/uv:/home/node/.cache/uv]" "$(uv_mount "$log")"
assert_contains "cache default: exit 0"    "rc=0" "$log"
assert_contains "cache default: notice"    "Created cache directory $TMP/home/.cache/ccd2/uv" "$(cat "$TMP/err")"
assert_contains "cache default: banner"    "UV cache         : $TMP/home/.cache/ccd2/uv (default)" "$(cat "$TMP/out")"
log="$(run_ccd CCD2_CACHE_UV= CCD_UV_CACHE="$TMP/uv-old" -- "My App")"
assert_eq "main: old CCD_UV_CACHE ignored" "[$TMP/home/.cache/ccd2/uv:/home/node/.cache/uv]" "$(uv_mount "$log")"
assert_not_contains "cache default: notice only once" "Created cache directory" "$(cat "$TMP/err")"
log="$(run_ccd -- --verbose "My App")"
assert_not_contains "cache set: banner without default" "(default)" "$(grep -F 'UV cache' "$TMP/out")"

# Extra CA certificates from the cache root (docs/adr/0013)
log="$(run_ccd -- "My App")"
assert_not_contains "extra CA: none, no mount" "/etc/ccd2/extra-ca.pem" "$log"
log="$(run_ccd CCD2_CACHE="$TMP/ca-root" -- "My App")"
assert_contains "extra CA: exit 0"         "rc=0" "$log"
assert_contains "extra CA: mounted"        "[-v] [$TMP/ca-root/ca/extra-ca.pem:/etc/ccd2/extra-ca.pem:ro]" "$log"
assert_contains "extra CA: variables"      "[-e] [SSL_CERT_FILE=/etc/ccd2/ca/bundle.pem]" "$log"
assert_contains "extra CA: banner"         "Extra CA         : $TMP/ca-root/ca/extra-ca.pem" "$(cat "$TMP/out")"
log="$(run_ccd CCD2_CACHE="$TMP/ca-root" -- --cache "$TMP/ca-none" "My App")"
assert_not_contains "extra CA: --cache wins" "/etc/ccd2/extra-ca.pem" "$log"
log="$(run_ccd -- --verbose "My App")"
assert_contains "extra CA: verbose names the file" "Extra CA         : none (ca/extra-ca.pem in the cache root)" "$(cat "$TMP/out")"
printf '%s\n' profile=bach-current env=SSL_CERT_FILE=/mine.pem > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd CCD2_CACHE="$TMP/ca-root" -- "My App")"
assert_contains "extra CA: env= comes later, so it wins" "[SSL_CERT_FILE=/etc/ccd2/ca/bundle.pem]" \
    "$(sed 's/\[SSL_CERT_FILE=\/mine.pem\].*//' <<< "$log")"
assert_contains "extra CA: env= passed" "[-e] [SSL_CERT_FILE=/mine.pem]" "$log"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd CCD2_CACHE="$TMP/ca-bad" -- "My App")"
assert_contains "extra CA: bad file exits 1" "rc=1" "$log"
assert_contains "extra CA: bad file named" "no PEM certificate in '$TMP/ca-bad/ca/extra-ca.pem'" "$(cat "$TMP/err")"
assert_not_contains "extra CA: bad file, no podman run" "[run]" "$log"

# What prepare-offline downloaded, from the cache root (docs/adr/0012)
assert_not_contains "offline cache: none, no mount" "/opt/ccd2/cache" "$(run_ccd -- "My App")"
mkdir -p "$TMP/off/claude-code" "$TMP/off/kits/git" "$TMP/off/kits/other"
log="$(run_ccd CCD2_CACHE="$TMP/off" -- "My App")"
assert_contains "offline cache: exit 0"    "rc=0" "$log"
assert_contains "offline cache: Claude Code for the start hook" \
    "[-v] [$TMP/off/claude-code:/opt/ccd2/cache/claude-code:ro]" "$(grep -F '[-i]' <<< "$log")"
assert_eq "offline cache: kit files only for the build of that kit" "localhost/ccd2-kit-git" \
    "$(built_tags "$(grep -F "[-v] [$TMP/off/kits/git:/opt/ccd2/cache/kits/git:ro]" <<< "$log")")"
assert_eq "offline cache: no other kit mount" "1" "$(grep -c '/opt/ccd2/cache/kits' <<< "$log")"
assert_contains "offline cache: --cache" "[$TMP/off/claude-code:" "$(run_ccd -- --cache "$TMP/off" "My App")"
printf '%s\n' 'profile=minimal' > "$TMP/work/My App/ccd2.conf"
assert_not_contains "offline cache: no claude feature, no mount" "claude-code" "$(run_ccd CCD2_CACHE="$TMP/off" -- "My App")"

# No cache keys in ccd2.conf, also not empty ones
for key in cache cache-uv; do
    for value in "$TMP/c-conf" ""; do
        printf '%s\n' profile=bach-current "$key=$value" > "$TMP/work/My App/ccd2.conf"
        log="$(run_ccd -- "My App")"
        assert_contains "conf: $key=$value exits 1" "rc=1" "$log"
        assert_contains "conf: $key=$value refused" "ccd2.conf:2: unknown key '$key'" "$(cat "$TMP/err")"
        assert_contains "conf: $key=$value hint"    "set CCD2_CACHE or CCD2_CACHE_<NAME>" "$(cat "$TMP/err")"
    done
done
printf '%s\n' profile=bach-current uv-cache=/x > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd -- "My App")"
assert_contains "conf: old uv-cache key refused" "unknown key 'uv-cache'" "$(cat "$TMP/err")"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

# The system's tools without podman, which may be installed there (ccd2dev)
mkdir "$TMP/no-podman"
ln -s /usr/bin/* "$TMP/no-podman/"
ln -s /bin/* "$TMP/no-podman/" 2> /dev/null || true   # there already if /bin is /usr/bin
rm -f "$TMP/no-podman/podman"
log="$(run_ccd PATH="$TMP/no-podman" -- "My App")"
assert_contains "main: no podman exits 1"  "rc=1" "$log"
assert_contains "main: no podman message"  "podman not found in PATH" "$(cat "$TMP/err")"
assert_contains "main: no podman hint"     "podman machine init && podman machine start" "$(cat "$TMP/err")"

rmdir "$TMP/home/.claude"
log="$(run_ccd -- "My App")"
assert_contains "main: no ~/.claude exits 1" "rc=1" "$log"
assert_contains "main: no ~/.claude message" "/.claude' not found" "$(cat "$TMP/err")"
assert_contains "main: no ~/.claude hint"  "mkdir -p ~/.claude" "$(cat "$TMP/err")"
printf '%s\n' 'profile=minimal' > "$TMP/work/My App/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- "My App")"
assert_contains "minimal: runs without ~/.claude" "rc=0" "$log"
printf '%s\n' 'profile=bach-current' > "$TMP/work/My App/ccd2.conf"

# ccd build: no project home and no ~/.claude needed
log="$(run_ccd -- build python)"
assert_contains "build: exit 0"            "rc=0" "$log"
assert_eq "build: python's steps" \
    "localhost/ccd2-core-core-dev localhost/ccd2-kit-agent-essentials localhost/ccd2-kit-git localhost/ccd2-kit-zsh localhost/ccd2-kit-uvpython localhost/ccd2-kit-markdown localhost/ccd2-kit-firewall localhost/ccd2-kit-claude" \
    "$(built_tags "$log")"
assert_contains "build: alias tagged"      "[tag] [$PY_RUN] [localhost/ccd2-profile-python:latest]" "$log"
assert_contains "build: summary"           "Profile python: localhost/ccd2-profile-python:latest ($PY_RUN)" "$(cat "$TMP/out")"
PREPARE_ARGS="[run] [--rm] [--userns=keep-id:uid=1000,gid=1000] [--security-opt] [label=disable] [--entrypoint] [/bin/true]"
assert_eq "build: only the prepare container" "podman $PREPARE_ARGS [$PY_RUN]" "$(grep -F '[run]' <<< "$log")"
assert_contains "build: prepare after the alias tag" "[localhost/ccd2-profile-python:latest]
podman $PREPARE_ARGS" "$log"
assert_contains "build: prepare shown"     "Preparing image $PY_RUN for your user (once per image, can take minutes) ... done (" "$(cat "$TMP/out")"
log="$(run_ccd STUB_PREPARE_RC=1 -- build python)"
assert_contains "build: failed prepare, exit 0" "rc=0" "$log"
assert_contains "build: failed prepare shown" "can take minutes) ... failed" "$(cat "$TMP/out")"
assert_contains "build: failed prepare warns" "Warning: preparing image $PY_RUN failed" "$(cat "$TMP/err")"
log="$(run_ccd CCD2_VERBOSE=1 -- build python)"
assert_contains "build --verbose: prepare named" "Preparing image $PY_RUN for your user" "$(cat "$TMP/out")"
assert_contains "build --verbose: prepare run" "podman $PREPARE_ARGS [$PY_RUN]" "$log"
log="$(run_ccd -- build minimal)"
assert_eq "build: minimal is only the core" "localhost/ccd2-core-core-slim" "$(built_tags "$log")"
mkdir "$TMP/home/.claude"
log="$(run_ccd -- build --all)"
assert_contains "build --all: exit 0"      "rc=0" "$log"
assert_eq "build --all: shared steps built once" "1" "$(grep -cF "[build] [-t] [$DEV_IMAGE]" <<< "$log")"
assert_contains "build --all: claude-minimal's core" "[build] [-t] [localhost/ccd2-core-core-slim:" "$log"
for p in bach-current claude-minimal minimal python; do
    assert_contains "build --all: $p tagged" "[localhost/ccd2-profile-$p:latest]" "$log"
done
for img in "$BC_RUN" "$PY_RUN" "$CLAUDE_MINIMAL_RUN" "$MINIMAL_RUN"; do
    assert_eq "build --all: prepared once: $img" "1" "$(grep -cF "$PREPARE_ARGS [$img]" <<< "$log")"
done
log="$(run_ccd -- build --rebuild --all)"
assert_eq "build --all --rebuild: shared steps once" "1" "$(grep -cF "[build] [-t] [$DEV_IMAGE] [--no-cache]" <<< "$log")"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" -- build python)"
assert_not_contains "build: up to date -> no build" "[build]" "$log"
assert_not_contains "build: up to date -> no prepare" "[run]" "$log"
log="$(run_ccd -- build nope)"
assert_contains "build: unknown profile"   "unknown profile 'nope'" "$(cat "$TMP/err")"
assert_not_contains "build: unknown profile runs no podman" "podman" "$log"
log="$(run_ccd -- build)"
assert_contains "build: needs names or --all" "Usage: ccd build" "$(cat "$TMP/err")"
log="$(run_ccd -- build --all python)"
assert_contains "build: not both"          "profile names or --all, not both" "$(cat "$TMP/err")"
log="$(run_ccd -- build --x python)"
assert_contains "build: unknown flag"      "'ccd build' only takes --rebuild, --verbose and --all, got '--x'" "$(cat "$TMP/err")"

# ccd fetch: a kit's download step in a throwaway container of a profile
mkdir -p "$REPO_DIR/site"
printf '%s\n' 'profiles=bach-current python' > "$REPO_DIR/site/site.conf"
log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" -- fetch playwright 1.58.2 --only-shell chromium)"
rm "$REPO_DIR/site/site.conf"
assert_contains "fetch: exit 0"            "rc=0" "$log"
fetch_run="$(grep -F '[run]' <<< "$log")"
assert_contains "fetch: the site's default profile's image, the kit's command, its args" \
    "[--entrypoint] [/usr/local/bin/ccd2-playwright-fetch] [$BC_RUN] [1.58.2] [--only-shell] [chromium]" "$fetch_run"
assert_contains "fetch: the playwright volume" "[-v] [ccd2-playwright:/ms-playwright]" "$fetch_run"
assert_contains "fetch: container name"    "[--name] [ccd2-fetch-playwright-" "$fetch_run"
assert_contains "fetch: userns"            "[--userns=keep-id:uid=1000,gid=1000] [--security-opt] [label=disable]" "$fetch_run"
for l in /workspace .claude ccd2-persistent commandhistory firewall --cap-add CONTAINER_NAME CCD2_PROJECT_DIR .gitconfig "[-p]" /opt/ccd2/cache/ca extra-ca; do
    assert_not_contains "fetch: nothing of a session: $l" "$l" "$fetch_run"
done
assert_fails "fetch: default profile without the kit" \
    "the default profile 'claude-minimal' has no kit 'web'; choose a profile with --profile" \
    fetch_profile web ""
assert_eq "fetch: profiles with a kit" "web" "$(profiles_with_kit web)"
assert_contains "fetch: alias tagged"      "[tag] [$BC_RUN] [$BC_ALIAS]" "$log"
assert_contains "fetch: contract checked"  "[{{.Config.User}}|{{.Config.WorkingDir}}] [$BC_RUN]" "$log"
assert_contains "fetch: banner"            "Fetch            : kit playwright (/usr/local/bin/ccd2-playwright-fetch 1.58.2 --only-shell chromium)" "$(cat "$TMP/out")"
assert_contains "fetch: banner network"    "Network          : open - no firewall, no project, no ~/.claude, no agent" "$(cat "$TMP/out")"
assert_not_contains "fetch: mounts only with --verbose" "Mount" "$(cat "$TMP/out")"
log="$(run_ccd -- fetch --profile bach-current playwright)"
assert_contains "fetch: builds the profile first" "[build] [-t] [$DEV_IMAGE]" "$log"
assert_contains "fetch: prepares the built image" "[--entrypoint] [/bin/true] [$BC_RUN]" "$log"
assert_contains "fetch: without args"      "[/usr/local/bin/ccd2-playwright-fetch] [$BC_RUN]" "$(grep -F '[run]' <<< "$log" | tail -1)"
mkdir -p "$TMP/fetch-cache/ca"
printf '%s\n' '-----BEGIN CERTIFICATE-----' 'MIIB' '-----END CERTIFICATE-----' > "$TMP/fetch-cache/ca/extra-ca.pem"
if [[ -f "$REPO_DIR/site/site.conf" ]]; then
    mv "$REPO_DIR/site/site.conf" "$REPO_DIR/site/site.conf.saved"
fi
mkdir -p "$REPO_DIR/site"
printf '%s\n' 'env=HTTPS_PROXY=http://proxy.example.com:3128' 'firewall=corp' > "$REPO_DIR/site/site.conf"
log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" -- fetch --verbose --profile bach-current --cache "$TMP/fetch-cache" playwright)"
fetch_run="$(grep -F '[run]' <<< "$log")"
assert_contains "fetch: CA dir as for builds" "[-v] [$TMP/fetch-cache/ca:/opt/ccd2/cache/ca:ro]" "$fetch_run"
assert_contains "fetch: site env"          "[-e] [HTTPS_PROXY=http://proxy.example.com:3128]" "$fetch_run"
assert_not_contains "fetch: no firewall even with a site default" "firewall" "$fetch_run"
assert_contains "fetch: verbose image"     "Image            : $BC_RUN" "$(cat "$TMP/out")"
assert_contains "fetch: verbose mounts"    "Mount            : ccd2-playwright:/ms-playwright" "$(cat "$TMP/out")"
assert_contains "fetch: banner CA"         "Extra CA         : $TMP/fetch-cache/ca/extra-ca.pem" "$(cat "$TMP/out")"
rm "$REPO_DIR/site/site.conf"
if [[ -f "$REPO_DIR/site/site.conf.saved" ]]; then
    mv "$REPO_DIR/site/site.conf.saved" "$REPO_DIR/site/site.conf"
fi
log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" STUB_RUN_RC=5 -- fetch --profile bach-current playwright)"
assert_contains "fetch: the command's exit status" "rc=5" "$log"
log="$(run_ccd STUB_IMAGES="$BC_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- fetch --profile bach-current playwright)"
assert_contains "fetch: image without the kit's label" "lacks label ccd2.provides.playwright" "$(cat "$TMP/err")"
assert_not_contains "fetch: unlabeled image, no run" "[ccd2-fetch-" "$log"
log="$(run_ccd -- fetch git)"
assert_contains "fetch: kit without fetch=" "kit 'git' has no fetch command (fetch= in its kit.conf)" "$(cat "$TMP/err")"
assert_contains "fetch: kits with one"     "Kits with one: playwright" "$(cat "$TMP/err")"
assert_not_contains "fetch: refused before podman" "podman" "$log"
log="$(run_ccd -- fetch nope)"
assert_contains "fetch: unknown kit"       "unknown kit 'nope'" "$(cat "$TMP/err")"
log="$(run_ccd -- fetch --profile python playwright)"
assert_contains "fetch: profile without the kit" "profile 'python' has no kit 'playwright'" "$(cat "$TMP/err")"
assert_contains "fetch: profiles with it"  "Profiles with it: bach-current web" "$(cat "$TMP/err")"
assert_not_contains "fetch: profile without the kit, no podman" "podman" "$log"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" -- fetch --profile web playwright)"
assert_contains "fetch: --profile web"     "[localhost/ccd2-profile-web:latest]" "$log"

# ccd prune: keeps every current step image and alias
KEEP_PY="${PY_RUN} localhost/ccd2-profile-python:latest $DEV_IMAGE"
# shellcheck disable=SC2086  # one image per line
STUB_LIST="$(printf '%s\n' $KEEP_PY localhost/ccd2-profile-core-dev:latest localhost/ccd2-kit-git:123 \
    docker.io/library/node:24-trixie localhost/other:1 localhost/ccd2-kit-zsh:456)"
log="$(run_ccd STUB_LIST="$STUB_LIST" STUB_RMI_FAIL="localhost/ccd2-kit-zsh:456" -- prune)"
assert_contains "prune: exit 0"            "rc=0" "$log"
assert_contains "prune: old core image"    "[rmi] [localhost/ccd2-profile-core-dev:latest]" "$log"
assert_contains "prune: old fingerprint"   "[rmi] [localhost/ccd2-kit-git:123]" "$log"
assert_contains "prune: removed listed"    "Removed localhost/ccd2-kit-git:123" "$(cat "$TMP/out")"
assert_contains "prune: failed rmi kept"   "Kept localhost/ccd2-kit-zsh:456 (podman rmi failed" "$(cat "$TMP/out")"
assert_not_contains "prune: keeps run image" "[rmi] [$PY_RUN]" "$log"
assert_not_contains "prune: keeps alias"   "[rmi] [localhost/ccd2-profile-python:latest]" "$log"
assert_not_contains "prune: keeps core"    "[rmi] [$DEV_IMAGE]" "$log"
assert_not_contains "prune: other images untouched" "node:24-trixie] " "$(grep -F '[rmi]' <<< "$log")"
assert_not_contains "prune: only localhost/ccd2-*" "localhost/other" "$(grep -F '[rmi]' <<< "$log")"
log="$(run_ccd STUB_LIST="$STUB_LIST" -- prune --dry-run)"
assert_not_contains "prune --dry-run: no rmi" "[rmi]" "$log"
assert_contains "prune --dry-run: lists"   "Would remove localhost/ccd2-kit-git:123" "$(cat "$TMP/out")"
# shellcheck disable=SC2086  # one image per line
log="$(run_ccd STUB_LIST="$(printf '%s\n' $KEEP_PY)" -- prune)"
assert_contains "prune: nothing to do"     "No unused ccd images." "$(cat "$TMP/out")"
log="$(run_ccd -- prune --x)"
assert_contains "prune: unknown flag"      "'ccd prune' only takes --dry-run" "$(cat "$TMP/err")"

log="$(run_ccd -- init "New One")"
assert_contains "main: init exits 0"       "rc=0" "$log"
assert_contains "main: init conf"          "profile=claude-minimal" "$(cat "$TMP/work/New One/ccd2.conf")"
assert_contains "main: init names other profiles" "ccd --profile <name> New One" "$(cat "$TMP/out")"
run_ccd -- init --profile python "New Two" > /dev/null
assert_not_contains "main: init --profile: no hint" "Other profiles" "$(cat "$TMP/out")"

# Default profile: --profile > ccd2.conf > the first of the site's profiles= >
# DEFAULT_PROFILE; behind the home site's firewall it starts as it is
mkdir -p "$TMP/work/plain/plain" "$REPO_DIR/site"
touch "$TMP/work/plain/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$CLAUDE_MINIMAL_UP_TO_DATE" -- plain)"
assert_contains "default: without a site"  "[-e] [CCD2_PROFILE=claude-minimal]" "$log"
cp -R "$INSTALLED_DIR/site.examples/home/." "$REPO_DIR/site/"
log="$(run_ccd STUB_IMAGES="$CLAUDE_MINIMAL_UP_TO_DATE" -- plain)"
assert_contains "default: home site, exit 0" "rc=0" "$log"
assert_contains "default: home site, firewall applied" "/etc/ccd2/firewall-auto:ro]" "$log"
assert_contains "default: home site, starts claude" "[$CLAUDE_MINIMAL_RUN] [claude] [--dangerously-skip-permissions]" "$log"
printf '%s\n' 'cmd=claude' > "$TMP/work/plain/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$CLAUDE_MINIMAL_UP_TO_DATE" -- plain)"
assert_contains "default: cmd=claude brings the prompts back, exit 0" "rc=0" "$log"
assert_contains "default: cmd=claude starts claude" "[$CLAUDE_MINIMAL_RUN] [claude]" "$log"
assert_not_contains "default: cmd=claude, no flag" "dangerously" "$log"
: > "$TMP/work/plain/ccd2.conf"
printf '%s\n' 'profiles=python web' > "$REPO_DIR/site/site.conf"
log="$(run_ccd STUB_IMAGES="$PY_UP_TO_DATE" -- plain)"
assert_contains "default: first of the site's profiles=" "[-e] [CCD2_PROFILE=python]" "$log"
assert_eq "default: not saved" "" "$(cat "$TMP/work/plain/ccd2.conf")"
run_ccd -- init "New Three" > /dev/null
assert_contains "default: init uses the site's" "profile=python" "$(cat "$TMP/work/New Three/ccd2.conf")"
run_ccd -- profiles > /dev/null
assert_contains "default: marked in ccd profiles" "Claude Code (default)" "$(grep -A1 '^  python ' "$TMP/out")"
assert_eq "default: only one marked" "1" "$(grep -c '(default)' "$TMP/out")"
printf '%s\n' 'profile=minimal' > "$TMP/work/plain/ccd2.conf"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- plain)"
assert_contains "default: ccd2.conf wins"  "[-e] [CCD2_PROFILE=minimal]" "$log"
printf '%s\n' 'profiles=nope python' > "$REPO_DIR/site/site.conf"
log="$(run_ccd STUB_IMAGES="$MINIMAL_UP_TO_DATE" STUB_LABELS="ccd2.src-hash" -- plain)"
assert_contains "default: unknown name does not matter with profile=" "rc=0" "$log"
log="$(run_ccd -- init "New Four")"
assert_contains "default: unknown name, exit 1" "rc=1" "$log"
assert_contains "default: unknown name, says where" "$REPO_DIR/site/site.conf: profiles=: unknown profile 'nope'" "$(cat "$TMP/err")"
assert_eq "default: unknown name creates nothing" "no" "$([[ -e "$TMP/work/New Four" ]] && echo yes || echo no)"
log="$(run_ccd -- profiles)"
assert_contains "default: ccd profiles works with an unknown name" "rc=0" "$log"
rm -r "$REPO_DIR/site"

mkdir -p "$TMP/work/100_foo/foo"
log="$(run_ccd -- init --dir foo --profile claude-minimal 100_foo)"
assert_contains "main: init --dir exits 0" "rc=0" "$log"
log="$(run_ccd -- 100_foo)"
assert_contains "main: dir= exits 0"       "rc=0" "$log"
assert_contains "main: dir= mount"         "[-v] [$TMP/work/100_foo/foo:/workspace/foo]" "$log"
assert_contains "main: dir= working dir"   "[-w] [/workspace/foo]" "$log"
assert_contains "main: dir= CCD2_PROJECT_DIR" "[-e] [CCD2_PROJECT_DIR=/workspace/foo]" "$log"
assert_contains "main: dir= container name" "[--name] [ccd2-foo-" "$log"
assert_contains "main: dir= volume name"   "[-v] [ccd2-foo-commandhistory:/commandhistory]" "$log"
printf '%s\n' 'name=bar' >> "$TMP/work/100_foo/ccd2.conf"
log="$(run_ccd -- 100_foo/foo)"
assert_contains "main: name= wins over dir=" "[-v] [ccd2-bar-commandhistory:/commandhistory]" "$log"
assert_contains "main: name= keeps dir= mount" "[-v] [$TMP/work/100_foo/foo:/workspace/foo]" "$log"

log="$(run_ccd -- profiles)"
assert_contains "main: profiles exits 0"   "rc=0" "$log"
assert_contains "main: profiles lists python" "python" "$(cat "$TMP/out")"
assert_contains "main: profiles marks default" "(default)" "$(cat "$TMP/out")"
assert_contains "main: profiles shows the command" "starts: claude" "$(cat "$TMP/out")"
assert_not_contains "main: profiles lists no kits" "agent-essentials" "$(cat "$TMP/out")"
log="$(run_ccd -- profiles --details)"
assert_contains "main: profiles --details exits 0" "rc=0" "$log"
assert_contains "main: profiles --details lists kits" "agent-essentials" "$(cat "$TMP/out")"
assert_contains "main: profiles --details lists cores" "core-slim" "$(cat "$TMP/out")"
assert_contains "main: profiles --details stack" "core-dev, kits: agent-essentials git zsh uvpython markdown
                     firewall claude playwright media, Dockerfile: bach-current" \
    "$(cat "$TMP/out")"
assert_fits "main: profiles --details fits" "$(cat "$TMP/out")"
run_ccd -- profiles >/dev/null
assert_fits "main: profiles fits" "$(cat "$TMP/out")"


# A copy of ccd with fixture cores/kits/profiles: a profile without uv (no
# uv cache used), without Dockerfile or kits (parent image) and cmd=claude
mkdir -p "$TMP/inst/bin" "$TMP/inst/lib/profiles" "$TMP/inst/lib/kits" "$TMP/inst/lib/cores"
cp "$CCD" "$TMP/inst/bin/ccd"
cp -r "$TMP/contract" "$TMP/inst/lib/contract"
cp -r "$TMP/cores/c1" "$TMP/inst/lib/cores/"
cp -r "$TMP/kits/k1" "$TMP/inst/lib/kits/"
mkdir -p "$TMP/inst/lib/profiles/root" "$TMP/inst/lib/profiles/leaf"
printf '%s\n' 'core=c1' 'kits=k1' > "$TMP/inst/lib/profiles/root/profile.conf"
printf '%s\n' 'features=firewall' > "$TMP/inst/lib/kits/k1/kit.conf"
printf '%s\n' 'base=root' 'cmd=claude' > "$TMP/inst/lib/profiles/leaf/profile.conf"
log="$(CCD="$TMP/inst/bin/ccd" run_ccd CCD2_CACHE_UV= -- --verbose --profile leaf "My App")"
assert_contains "chain main: exit 0"       "rc=0" "$log"
assert_eq "chain main: builds core, then kit" "localhost/ccd2-core-c1 localhost/ccd2-kit-k1" "$(built_tags "$log")"
assert_contains "chain main: core from contract/" "[CCD2_FROM=$FROM_IMG]" "$log"
assert_contains "chain main: core context"  "[$TMP/inst/lib/contract]" "$log"
assert_contains "chain main: kit FROM core" "[--build-arg] [CCD2_BASE_IMAGE=localhost/ccd2-core-c1:" "$log"
assert_contains "chain main: kit image, cmd" "] [claude]" "$(grep -F '[run]' <<< "$log")"
assert_contains "chain main: alias of leaf" "[localhost/ccd2-profile-leaf:latest]" "$log"
assert_contains "chain main: kit feature"  "[--cap-add] [NET_ADMIN]" "$log"
assert_not_contains "chain main: no uv"    ".cache/uv" "$log"
assert_contains "chain main: rebuild note" "(rebuilding core c1, kit k1 - source files changed)" "$(cat "$TMP/out")"
assert_eq "chain main: profile saved"      "profile=leaf" "$(cat "$TMP/work/My App/ccd2.conf")"
log="$(CCD="$TMP/inst/bin/ccd" run_ccd CCD2_CACHE_UV= -- "My App")"
assert_contains "chain main: saved profile used" "] [claude]" "$(grep -F '[run]' <<< "$log")"

# bash reads scripts piece by piece: ccd must not go on reading a file that was
# edited in place while the container ran
log="$(CCD="$TMP/inst/bin/ccd" run_ccd CCD2_CACHE_UV= STUB_APPEND_TO="$TMP/inst/bin/ccd" -- "My App")"
assert_contains "ccd changed during run: exit 0" "rc=0" "$log"
assert_contains "ccd changed during run: was changed" "REREAD-MARKER" "$(tail -1 "$TMP/inst/bin/ccd")"
assert_not_contains "ccd changed during run: not read on" "REREAD-MARKER" "$(cat "$TMP/out")"
cp "$CCD" "$TMP/inst/bin/ccd"
log="$(CCD="$TMP/inst/bin/ccd" run_ccd CCD2_CACHE_UV= STUB_RUN_RC=7 -- "My App")"
assert_contains "main: container exit status" "rc=7" "$log"

# ---------------------------------------------------------------------------
echo "bash tested: $BASH_VERSION"
echo "passed: $passed, failed: $failed"
[[ $failed -eq 0 ]]
