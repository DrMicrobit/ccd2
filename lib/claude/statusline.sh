#!/bin/bash
# Status line for Claude Code: reads its JSON on stdin, prints one line. Needs jq.
# Copied into the Claude home by lib/windows/ccd.ps1 and lib/easy-install-common.sh.
# Runs in the container, and in a Claude Code installed on the Mac or Linux host, so
# it must work with bash 3.2 and in every locale.

input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
    echo "status line needs jq"
    exit 0
fi

# One value per line, in the order of the reads below. A single call: starting
# jq is what takes the time.
# shellcheck disable=SC2016  # $tenths is a jq variable
FILTER='
def num: tonumber? // 0;
def thousands: (num / 100 | floor) as $tenths | "\($tenths / 10 | floor).\($tenths % 10)K";
(.model.display_name // "unknown") + (if .effort.level then " (\(.effort.level))" else "" end),
(.context_window.used_percentage | num | round),
"\(.context_window.context_window_size | num / 1000 | floor)K",
(.context_window.total_input_tokens | thousands),
(.context_window.total_output_tokens | thousands),
(.cost.total_cost_usd | num),
(.workspace.current_dir // "~")
'
fields=$(printf '%s' "$input" | jq -r "$FILTER" 2>/dev/null) || fields=""
if [ -z "$fields" ]; then
    fields=$(jq -rn "{} | $FILTER")
fi
{
    read -r model
    read -r percent
    read -r context
    read -r tokens_in
    read -r tokens_out
    read -r cost
    read -r dir
} <<< "$fields"

# LC_ALL=C: with a decimal comma, printf would refuse 0.12
cost=$(LC_ALL=C printf '%.2f' "$cost")

# The branch (also before the first commit), a detached commit, or "no git"
branch=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null \
    || git -C "$dir" rev-parse --short HEAD 2>/dev/null \
    || echo "no git")

# Colors for dark mode
CYAN=$'\033[96m'
MAGENTA=$'\033[95m'
YELLOW=$'\033[93m'
GREEN=$'\033[92m'
BLUE=$'\033[94m'
WHITE=$'\033[97m'
DGREY=$'\033[38;5;244m'
RESET=$'\033[0m'

printf '%s | %s | %s | %s | %s | %s | %s\n' \
    "${CYAN}${model}${RESET}" \
    "${MAGENTA}[${percent}% / ${context}]${RESET}" \
    "${YELLOW}${tokens_in} in / ${tokens_out} out${RESET}" \
    "${GREEN}\$${cost}${RESET}" \
    "${WHITE}$(basename "$dir")${RESET}" \
    "${BLUE}${branch}${RESET}" \
    "${DGREY}? for help${RESET}"
