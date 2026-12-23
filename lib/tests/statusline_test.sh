#!/usr/bin/env bash
#
# Tests for lib/claude/statusline.sh. Plain bash; needs git and jq.
#
# Run: bash lib/tests/statusline_test.sh   (exit status 0 = all passed)
# Lint: shellcheck -x lib/claude/statusline.sh lib/tests/statusline_test.sh
# TEST_BASH=<absolute path of another bash> runs the script with that one, e.g.
# /usr/local/bin/bash-3.2 (profile scriptdev).
#
# shellcheck disable=SC2016  # the dollar signs are amounts of money

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$(cd "$TESTS_DIR/../claude" && pwd)/statusline.sh"
TEST_BASH="${TEST_BASH-$(command -v bash)}"
# No fallback to another bash: such a run would prove nothing
if [[ "$TEST_BASH" != /* || -d "$TEST_BASH" || ! -x "$TEST_BASH" ]]; then
    echo "TEST_BASH: '$TEST_BASH' is not the absolute path of a bash" >&2
    exit 2
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# No repository above the test directories, no settings of the user
export GIT_CEILING_DIRECTORIES="$TMP" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

passed=0
failed=0

# assert_eq <description> <expected> <actual>
assert_eq() {
    if [[ "$2" == "$3" ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        printf 'FAIL: %s\n      expected: %q\n      actual:   %q\n' "$1" "$2" "$3"
    fi
}

# line <input>: what the script prints, stderr included, without the colors
line() {
    printf '%s' "$1" | "$TEST_BASH" "$SCRIPT" 2>&1 | sed $'s/\033\\[[0-9;]*m//g'
}
in_dir() { line "{\"workspace\":{\"current_dir\":\"$1\"}}"; }
DEFAULTS='unknown | [0% / 0K] | 0.0K in / 0.0K out | $0.00'

git_repo() {
    git init -q "$1"
    git -C "$1" symbolic-ref HEAD refs/heads/feat/x
}
commit() {
    git -C "$1" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m "$2"
}

mkdir "$TMP/plain dir"
git_repo "$TMP/new"
git_repo "$TMP/repo"
commit "$TMP/repo" one

full='{"model":{"display_name":"Opus 5"},"effort":{"level":"high"},
"context_window":{"used_percentage":12.6,"context_window_size":200000,"total_input_tokens":15329,"total_output_tokens":120},
"cost":{"total_cost_usd":1.239},"workspace":{"current_dir":"'"$TMP"'/repo"}}'
assert_eq "all fields" 'Opus 5 (high) | [13% / 200K] | 15.3K in / 0.1K out | $1.24 | repo | feat/x | ? for help' "$(line "$full")"
assert_eq "colors" $'\033[96mOpus 5 (high)\033[0m | \033[95m[13%' \
    "$(printf '%s' "$full" | "$TEST_BASH" "$SCRIPT" | cut -d/ -f1 | sed 's/ $//')"
assert_eq "no effort" 'M | [0% / 0K]' "$(line '{"model":{"display_name":"M"}}' | cut -d'|' -f1,2 | sed 's/ $//')"

for input in '{}' '' 'not json' '[1]' 'null' \
    '{"model":null,"effort":null,"context_window":{"used_percentage":null},"cost":{"total_cost_usd":null}}'; do
    assert_eq "defaults for '$input'" "$DEFAULTS | ~ | no git | ? for help" "$(line "$input")"
done
assert_eq "very small cost" '$0.00' "$(line '{"cost":{"total_cost_usd":0.0000012}}' | cut -d'|' -f4 | tr -d ' ')"

assert_eq "directory with a space, no repository" "$DEFAULTS | plain dir | no git | ? for help" "$(in_dir "$TMP/plain dir")"
assert_eq "missing directory" "$DEFAULTS | gone | no git | ? for help" "$(in_dir "$TMP/gone")"
assert_eq "root directory" "$DEFAULTS | / | no git | ? for help" "$(in_dir /)"
assert_eq "repository without commits" "$DEFAULTS | new | feat/x | ? for help" "$(in_dir "$TMP/new")"
git -C "$TMP/repo" checkout -q --detach
assert_eq "detached commit" "$DEFAULTS | repo | $(git -C "$TMP/repo" rev-parse --short HEAD) | ? for help" "$(in_dir "$TMP/repo")"

# A locale with a decimal comma, where installed
comma="$(locale -a 2>/dev/null | grep -i -m 1 -E '^(de|fr)_.*utf-?8$')"
if [[ -n "$comma" ]]; then
    assert_eq "decimal comma locale" '$1.24' "$(LC_ALL="$comma" line "$full" | cut -d'|' -f4 | tr -d ' ')"
else
    echo "skipped: no locale with a decimal comma installed"
fi

mkdir "$TMP/bin"
ln -s "$(command -v cat)" "$TMP/bin/cat"
assert_eq "no jq" $'status line needs jq\n(0)' \
    "$(printf '%s' "$full" | PATH="$TMP/bin" "$TEST_BASH" "$SCRIPT" 2>&1; echo "(${PIPESTATUS[1]})")"

echo "bash tested: $("$TEST_BASH" --version | head -n 1)"
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
