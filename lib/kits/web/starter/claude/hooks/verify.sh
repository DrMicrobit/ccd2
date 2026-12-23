#!/bin/bash
# Claude Code Stop hook (from ccd2-web-init): before Claude ends its turn, runs
# the project's `verify` script (type check, lint, format check, unit and
# browser tests). On failure Claude gets the end of the output and goes on
# working (exit 2); after 3 failed attempts in a row it may stop, and you are
# told. Skipped when nothing changed since the last passing run, and while
# package.json has no `verify` script.
set -uo pipefail

readonly MAX_ATTEMPTS=3
input=$(cat)
active=$(jq -r '.stop_hook_active // false' <<<"$input" 2>/dev/null) || active=false

cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
[[ -f package.json ]] || exit 0
jq -e '.scripts.verify' package.json >/dev/null 2>&1 || exit 0

state=node_modules/.cache/ccd2-web
mkdir -p "$state" 2>/dev/null || exit 0
passed=$state/verify-passed
attempts=$state/verify-attempts

# Anything changed since the last passing run? (generated files skipped)
# Directories count too: a deleted file only shows in the time of its directory.
if [[ -f $passed ]] && [[ -z $(find . \
    \( -name node_modules -o -name .git -o -name .svelte-kit -o -name dist -o -name build \
    -o -name test-results -o -name playwright-report -o -name coverage \) -prune \
    -o -newer "$passed" -print -quit) ]]; then
    exit 0
fi

# A new turn (not a continuation forced by this hook) starts counting anew
n=0
if [[ $active == true && -f $attempts ]]; then
    n=$(cat "$attempts" 2>/dev/null) || n=0
    [[ $n =~ ^[0-9]+$ ]] || n=0
fi

pm=pnpm
[[ -f package-lock.json && ! -f pnpm-lock.yaml ]] && pm=npm

if out=$("$pm" run verify 2>&1); then
    touch "$passed"
    rm -f "$attempts"
    exit 0
fi

n=$((n + 1))
echo "$n" >"$attempts"
if ((n >= MAX_ATTEMPTS)); then
    rm -f "$attempts"
    jq -n --arg m "\`$pm run verify\` still fails after $MAX_ATTEMPTS attempts; Claude stopped anyway." \
        '{systemMessage: $m}'
    exit 0
fi
{
    echo "\`$pm run verify\` failed (attempt $n of $MAX_ATTEMPTS). Fix the cause (do not weaken"
    echo "the checks or skip tests), then finish again. End of its output:"
    printf '%s\n' "$out" | tail -n 80
} >&2
exit 2
