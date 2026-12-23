#!/usr/bin/env bash
#
# easy-install-common.sh - What the easy installs of macOS and Linux share
#   (lib/macos/easy-install.sh, lib/linux/easy-install.sh; docs/adr/0016, 0017):
#   options, site packages and the rules for site/ (the same as in
#   lib/windows/easy-install.ps1), PATH, the company network, Claude Code's
#   status line, the order of the steps. Every step skips what is done, so an
#   easy install can be run again at any time.
#
# Only to be sourced. Sources lib/prepare-offline.sh for the company network,
# and through it bin/ccd for its config, profile, podman and build functions;
# follows the conventions of ccd (see the notes at its top).
#
# The script that sources it calls easy_main and defines
#   EASY_SCRIPT, EASY_DOC   its own path and its page in docs/, from the ccd2 dir
#   EASY_COMPUTER           what messages call the computer, e.g. "this Mac"
#   PATH_BEGIN, PATH_END    first and last line of its block in the startup file
#   platform_usage          prints the help
#   platform_option "$@"    sets easy_shift to the number of arguments that make
#                           up its own option $1; leaves it at 0 if it is none
#   platform_check_host     dies if this computer or the ccd2 directory will not do
#   platform_packages       installs what the other steps need
#   platform_prepare_files  makes the unpacked ccd2 files usable
#   platform_sha256 [file]  prints "<sha256>  <file>" (stdin: "-")
#   platform_startup_file   prints the startup file of the login shell, nothing
#                           for an unknown shell
#   platform_proxy_note     prints what podman does with proxy variables
#   platform_add_statusline <settings.json> <command>
#                           prints the settings with the statusLine entry added, or
#                           "present" if there is one; fails if the file is no JSON
#                           object. The contents can hold tokens: they must not
#                           become arguments (process list)
#   platform_podman         makes podman ready, ends with test_podman
#   platform_test_hints     prints what to try if test_podman fails
#   platform_after_build    checks the built images (not run with --no-build)
#   platform_summary        prints more lines at the end
#
# Must run on bash 3.2 (macOS): no namerefs, mapfile, ${x,,}, assoc. arrays;
# empty arrays/"$@" are expanded as ${a[@]+"${a[@]}"} / ${1+"$@"} under set -u.
#

# shellcheck source-path=SCRIPTDIR
# shellcheck source=prepare-offline.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/prepare-offline.sh"

# Directories next to lib/ that are never a site package, the marker of an
# example to copy, and the host its values name (as in easy-install.ps1)
readonly RESERVED_PACKAGE_NAMES="bin lib docs site site.examples"
readonly TEMPLATE_MARKER=TEMPLATE
readonly PLACEHOLDER_HOST=example.com
EXAMPLES_DIR="$INSTALLED_DIR/site.examples"
# In site/: which package was copied there, and the fingerprint of the copy
readonly SITE_RECORD=.easy-install

readonly PODMAN_MIN_MAJOR=4 PODMAN_MIN_MINOR=3

step() {
    printf '\n== %s\n' "$1"
}

parse_easy_args() {
    easy_package=""
    easy_force=false
    easy_build=true
    easy_help=false
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --force) easy_force=true ;;
            --no-build) easy_build=false ;;
            -h | --help) easy_help=true ;;
            -*)
                easy_shift=0
                platform_option "$@"
                if (( easy_shift == 0 )); then
                    die "unknown option '$1'" "See: bash $EASY_SCRIPT --help"
                fi
                shift "$easy_shift"
                continue
                ;;
            *)
                if [[ -n "$easy_package" ]]; then
                    die "only one site package can be installed, got '$easy_package' and '$1'"
                fi
                easy_package="$1"
                ;;
        esac
        shift
    done
    easy_package="${easy_package:-home}"
}

# ---------------------------------------------------------------------------
# Site package
# ---------------------------------------------------------------------------

# Print the directory with site.conf of package $1: <NAME>/site/ next to lib/, or
# an example. Dies if there is none, or both.
package_dir() {
    local name="$1" n lower top example known="" d
    if [[ ! "$name" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
        die "a site package has a name of letters, digits, '_' and '-', got '$name'"
    fi
    # Without case: macOS file systems usually ignore it
    lower="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"
    for n in $RESERVED_PACKAGE_NAMES; do
        if [[ "$lower" == "$n" ]]; then
            die "'$name' is a directory of ccd2 itself, not a site package"
        fi
    done
    top="$INSTALLED_DIR/$name"
    example="$EXAMPLES_DIR/$name"
    if [[ -d "$top" && -d "$example" ]]; then
        die "site package '$name' is ambiguous: both $top and $example exist" "Rename $top."
    fi
    if [[ -d "$top" ]]; then
        if [[ ! -d "$top/site" ]]; then
            die "$top is no site package: it has no site/ directory" \
                "A site package holds site/site.conf and site/firewall/*.conf."
        fi
        printf '%s\n' "$top/site"
        return
    fi
    if [[ -d "$example" ]]; then
        printf '%s\n' "$example"
        return
    fi
    for d in "$INSTALLED_DIR"/*/site/site.conf "$EXAMPLES_DIR"/*/site.conf; do
        [[ -f "$d" ]] || continue
        d="$(dirname "$d")"
        if [[ "$(basename "$d")" == site ]]; then
            d="$(dirname "$d")"
        fi
        known="$known $(basename "$d")"
    done
    die "no site package '$name'" "Site packages:${known:- none}"
}

# Dies unless directory $1 of package $2 can be installed (the rules of
# Test-SitePackage in easy-install.ps1). Sets
#   site_lines     normalized lines of its site.conf
#   site_profiles  profiles to build, space-separated
#   site_gateway   ANTHROPIC_BASE_URL, or ""
#   site_proxy, site_ca_host   proxy=, ca-host=, or ""
#   site_company   true if one of these three is set: only then the steps for a
#                  company network run
check_package() {
    local dir="$1" name="$2" conf="$1/site.conf" fw names f line found
    if [[ -f "$dir/$TEMPLATE_MARKER" ]]; then
        die "site package '$name' is a template: its values are examples, not yours" \
            "Copy $dir to $INSTALLED_DIR/<NAME>/site, fill in the values and remove" \
            "$TEMPLATE_MARKER there, then install <NAME>."
    fi
    if [[ ! -f "$conf" ]]; then
        die "site package '$name' has no $conf"
    fi
    names="$(firewall_names "$dir/firewall" | tr '\n' ' ')"
    if [[ -z "$names" ]]; then
        die "site package '$name' has no firewall profiles ($dir/firewall/*.conf)" \
            "Examples: site.examples/home/firewall/, site.examples/company/firewall/."
    fi
    found="$(find "$dir" -type f ! -name '.*' -exec grep -l -F $'\r' {} + 2>/dev/null || true)"
    if [[ -n "$found" ]]; then
        die "site package '$name' has files with Windows line endings (CR)" "$found" "Convert them to LF."
    fi
    site_lines="$(conf_read "$conf" "$SITE_KEYS")"
    for f in "$dir"/firewall/*.conf; do
        read_firewall_profile "$f"
    done
    site_gateway=""
    while IFS= read -r line; do
        if [[ "$line" == env=ANTHROPIC_BASE_URL=* ]]; then
            site_gateway="${line#env=ANTHROPIC_BASE_URL=}"
        fi
    done <<< "$site_lines"
    site_proxy="$(conf_value "$site_lines" proxy)"
    site_ca_host="$(conf_value "$site_lines" ca-host)"
    site_company=false
    if [[ -n "$site_gateway$site_proxy$site_ca_host" ]]; then
        site_company=true
    fi
    fw="$(conf_value "$site_lines" firewall)"
    if [[ -n "$fw" && "$fw" != off ]]; then
        if [[ " $names" != *" $fw "* ]]; then
            die "$conf: firewall=$fw names no profile of $dir/firewall" "Profiles there: $names"
        fi
        read_firewall_profile "$dir/firewall/$fw.conf"
        for line in ${fwp_lines[@]+"${fwp_lines[@]}"}; do
            if [[ "$line" == allow-gateway=yes && -z "$site_gateway" ]]; then
                die "$conf: firewall profile '$fw' allows the LLM gateway (allow-gateway=yes), but no env=ANTHROPIC_BASE_URL=<url> is set"
            fi
        done
    fi
    site_profiles="$(conf_list "$site_lines" profiles)"
    site_profiles="${site_profiles:-$DEFAULT_PROFILE}"
    for f in $site_profiles; do
        require_profile "$f"
    done
    # Comment and empty lines may name the placeholder
    found="$(find "$dir" -type f -name '*.conf' -exec grep -H -n -i -F "$PLACEHOLDER_HOST" {} + 2>/dev/null \
        | grep -v -E '^[^:]*:[0-9]+:[[:space:]]*(#|$)' || true)"
    if [[ -n "$found" ]]; then
        die "site package '$name' still names the placeholder host $PLACEHOLDER_HOST" "$found" \
            "Fill in the values of your site."
    fi
}

# Print a fingerprint of the files of site directory $1: their relative paths and
# contents, without the record and what Finder adds. The same on all platforms,
# and as in earlier versions: else an untouched site/ counts as changed by hand
site_fingerprint() {
    (
        cd "$1" || exit 1
        find . -type f ! -name "$SITE_RECORD" ! -name .DS_Store | LC_ALL=C sort \
            | while IFS= read -r f; do platform_sha256 "$f"; done \
            | platform_sha256 | cut -d' ' -f1
    )
}

write_site_record() {
    local fingerprint
    fingerprint="$(site_fingerprint "$SITE_DIR")"
    printf '%s\n' \
        "# Written by $EASY_SCRIPT: the site package copied here and the fingerprint" \
        '# of what it copied. A later easy install of the same package replaces this directory only' \
        '# while its files still have that fingerprint (not changed by hand). version: of ccd2.' \
        "package=$1" "fingerprint=$fingerprint" "version=$(ccd2_version "$INSTALLED_DIR")" \
        > "$SITE_DIR/$SITE_RECORD"
}

# Copies package $2 (directory $1) to site/. A different site/ is replaced if it
# is the untouched copy of the same package (an update) or with $3 = true
# (--force), which deletes changes made by hand; otherwise dies.
install_site() {
    local src="$1" name="$2" force="$3" diffs="" record="" old_package="" old_fingerprint="" why
    if [[ -e "$SITE_DIR" ]]; then
        diffs="$(diff -rq -x "$SITE_RECORD" -x .DS_Store "$src" "$SITE_DIR" || true)"
        if [[ -z "$diffs" ]]; then
            write_site_record "$name"
            echo "$SITE_DIR is up to date."
            return
        fi
        if [[ -f "$SITE_DIR/$SITE_RECORD" ]]; then
            record="$(grep -E '^(package|fingerprint)=' "$SITE_DIR/$SITE_RECORD" || true)"
            old_package="$(conf_value "$record" package)"
            old_fingerprint="$(conf_value "$record" fingerprint)"
        fi
        if [[ "$force" == true ]] \
            || [[ "$old_package" == "$name" && "$old_fingerprint" == "$(site_fingerprint "$SITE_DIR")" ]]; then
            rm -rf "${SITE_DIR:?}"
        else
            if [[ -z "$old_package" ]]; then
                why="site/ was not copied there by the easy install."
            elif [[ "$old_package" != "$name" ]]; then
                why="site/ is a copy of the package '$old_package'."
            else
                why="site/ was changed since the easy install copied it."
            fi
            die "$SITE_DIR holds other site settings than the package '$name'" "$diffs" "$why" \
                "Keep yours: stop here. Replace them by the package (yours are deleted):" \
                "  bash $INSTALLED_DIR/$EASY_SCRIPT $name --force"
        fi
    fi
    cp -R "$src" "$SITE_DIR"
    write_site_record "$name"
    echo "Copied $src to $SITE_DIR."
}

# ---------------------------------------------------------------------------
# PATH
# ---------------------------------------------------------------------------

# Puts bin/ on the user's PATH, unless ccd already starts this copy: one marked
# block in the startup file, replaced when ccd2 has moved
install_path() {
    local bin="$INSTALLED_DIR/bin" found file line begins ends rest=""
    found="$(command -v ccd || true)"
    if [[ -n "$found" && "$(realpath "$found" 2>/dev/null || true)" == "$bin/ccd" ]]; then
        echo "ccd is on your PATH already ($found)."
        return
    fi
    if [[ "$bin" == *:* ]]; then
        die "the path of ccd2 contains ':', so it cannot be on PATH ($bin)" "Move ccd2 to another folder."
    fi
    line="export PATH=$(printf '%q' "$bin"):\"\$PATH\""
    file="$(platform_startup_file)"
    if [[ -z "$file" ]]; then
        warn "your shell (${SHELL:-}) is neither zsh nor bash: add $bin to its PATH yourself"
        return
    fi
    if [[ -f "$file" ]]; then
        begins="$(grep -c -x -F "$PATH_BEGIN" "$file" || true)"
        ends="$(grep -c -x -F "$PATH_END" "$file" || true)"
        if [[ "$begins" != "$ends" ]] || (( begins > 1 )); then
            die "$file holds an incomplete ccd2 PATH block" \
                "Remove the lines around '$PATH_BEGIN', then start the easy install again."
        fi
        if (( begins == 1 )) && grep -q -x -F "$line" "$file"; then
            echo "$bin is on the PATH of new terminals already ($file)."
            return
        fi
        rest="$(awk -v b="$PATH_BEGIN" -v e="$PATH_END" '$0 == b {skip = 1} !skip {print} $0 == e {skip = 0}' "$file")"
    fi
    # Written in place, so a symlinked file (dotfiles) stays one
    printf '%s\n' ${rest:+"$rest"} "$PATH_BEGIN" "$line" "$PATH_END" > "$file"
    echo "Added $bin to the PATH of new terminals ($file)."
}

# ---------------------------------------------------------------------------
# Company network
# ---------------------------------------------------------------------------

# Print the names of the proxy variables that are set
proxy_variables() {
    local v
    for v in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
        if [[ -n "${!v:-}" ]]; then
            printf '%s ' "$v"
        fi
    done
}

# Only warns: what would break downloads later, and whether this computer reaches the
# LLM gateway
check_network() {
    local vars status line note=()
    vars="$(proxy_variables)"
    if [[ -n "$vars" ]]; then
        while IFS= read -r line; do
            note+=("$line")
        done < <(platform_proxy_note)
        warn "set in this terminal: $vars" ${note[@]+"${note[@]}"}
    fi
    if [[ -z "$site_gateway" ]]; then
        echo "This site has no LLM gateway (ANTHROPIC_BASE_URL)."
        return 0
    fi
    # Any answer will do; without a token it is usually 401
    status="$(curl -sS -m 15 --connect-timeout 8 -o /dev/null -w '%{http_code}' "$site_gateway" 2>/dev/null)" || true
    if [[ "$status" =~ ^[1-9] ]]; then
        echo "The LLM gateway $site_gateway answers."
    else
        warn "the LLM gateway $site_gateway does not answer" \
            "Claude Code needs it. Connect $EASY_COMPUTER to the company network or VPN."
    fi
}

# Marks Claude Code's first-run setup as done, which would ask for a login that a
# gateway does not need (as Initialize-ClaudeHome in ccd.ps1). The file is that
# of the containers (CLAUDE_CONFIG_DIR): a Claude Code installed on the computer has
# its own, ~/.claude.json. Never changes an existing one.
skip_onboarding() {
    local file="$HOME/.claude/.claude.json"
    if [[ -e "$file" || -L "$file" ]]; then
        return 0
    fi
    if printf '{"hasCompletedOnboarding": true}\n' > "$file"; then
        echo "Created $file: no login, this site has an LLM gateway."
    else
        warn "cannot write $file: Claude Code may ask for a login at its first start"
    fi
}

# ---------------------------------------------------------------------------
# podman
# ---------------------------------------------------------------------------

# Print the version of podman and where it is; dies if it is too old for ccd
check_podman_version() {
    local out
    out="$(podman --version)" || die "podman does not run ($(command -v podman))"
    if [[ ! "$out" =~ ([0-9]+)\.([0-9]+) ]]; then
        die "cannot read the podman version from '$out'"
    fi
    if ! is_podman_recent "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; then
        die "$out is too old, $PODMAN_MIN_MAJOR.$PODMAN_MIN_MINOR or newer is needed" \
            "Update it the way it was installed, then start the easy install again."
    fi
    echo "$out ($(command -v podman))"
}

# True (0) if ccd can use podman $1.$2
is_podman_recent() {
    (( $1 > PODMAN_MIN_MAJOR || ($1 == PODMAN_MIN_MAJOR && $2 >= PODMAN_MIN_MINOR) ))
}

# Runs a container as ccd does, which also shows whether podman can download
test_podman() {
    local lines image hint hints=()
    lines="$(conf_of core core-slim)"
    image="$(conf_value "$lines" from)"
    echo "Testing podman with $image ..."
    if ! podman run --rm --userns=keep-id:uid=1000,gid=1000 --security-opt label=disable "$image" /bin/true; then
        while IFS= read -r hint; do
            hints+=("$hint")
        done < <(platform_test_hints)
        die "podman cannot download or run a container" ${hints[@]+"${hints[@]}"} \
            "Then start the easy install again."
    fi
    echo "podman works."
}

# ---------------------------------------------------------------------------
# Claude Code's status line
# ---------------------------------------------------------------------------

# ~ is right in the container and for a Claude Code installed on the computer
# shellcheck disable=SC2088  # expanded by the shell Claude Code starts
readonly STATUSLINE_COMMAND='bash ~/.claude/statusline.sh'

# Adds ccd2's status line to ~/.claude unless there is one. A statusline.sh
# without an entry means that the user removed the entry, or that the script is
# their own: left alone. Only warns on errors, ccd works without it.
install_statusline() {
    local settings="$HOME/.claude/settings.json" script="$HOME/.claude/statusline.sh"
    local entry="\"statusLine\": {\"type\": \"command\", \"command\": \"$STATUSLINE_COMMAND\"}"
    local new="{
  $entry
}" backup=""
    # Status 1 is a blank file; one that cannot be read must not be overwritten
    if [[ -s "$settings" ]] && { [[ ! -r "$settings" ]] || grep -q '[^[:space:]]' "$settings"; }; then
        if ! new="$(platform_add_statusline "$settings" "$STATUSLINE_COMMAND" 2>/dev/null)" \
            || [[ "$new" != present && "$new" != "{"* ]]; then
            warn "no status line added: cannot read $settings as JSON" \
                "To add it yourself, copy lib/claude/statusline.sh to ~/.claude and add:" "$entry"
            return 0
        fi
        if [[ "$new" == present ]]; then
            echo "$settings has a status line."
            return 0
        fi
        backup="$settings.bak-$(date +%Y%m%d-%H%M%S)"
    fi
    if [[ -e "$script" || -L "$script" ]]; then
        echo "No status line set up: $script exists, but settings.json does not use it."
        echo "To use it, add to $settings:"
        echo "  $entry"
        return 0
    fi
    if [[ -n "$backup" ]] && ! cp -p "$settings" "$backup"; then
        warn "no status line added: cannot write $backup"
        return 0
    fi
    if ! cp "$LIB_DIR/claude/statusline.sh" "$script"; then
        rm -f "$script"
        warn "no status line added: cannot write $script"
        return 0
    fi
    # Into the file, not replacing it: keeps its mode, and a symlink
    if ! printf '%s\n' "$new" > "$settings"; then
        rm -f "$script"
        if [[ -n "$backup" ]]; then
            cat "$backup" > "$settings" || true
        fi
        warn "no status line added: cannot write $settings" ${backup:+"Its old contents: $backup"}
        return 0
    fi
    echo "Added the status line to $settings${backup:+ (before: $backup)}"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

print_summary() {
    local fw start
    fw="$(conf_value "$site_lines" firewall)"
    step "Done"
    echo "Site package : $easy_package"
    echo "Profiles     : $site_profiles$([[ "$easy_build" == true ]] && echo ' (built)' || echo ' (not built: --no-build)')"
    echo "Firewall     : ${fw:-none selected}"
    echo "Log          : $easy_log"
    echo
    echo "Next: open a new terminal (ccd is on your PATH there), then:"
    echo "  ccd init ~/projects/myapp"
    echo "  ccd ~/projects/myapp"
    # The first of site_profiles is the default profile of ccd
    start="$(profile_cmd "${site_profiles%% *}")"
    if [[ "$start" == claude* ]]; then
        echo "Claude Code starts in the container."
    else
        echo "and run claude in the container."
    fi
    echo "Other profiles (Python, web, ...): ccd profiles"
    if [[ -n "$site_gateway" ]]; then
        echo
        echo "ccd asks for the API token of $site_gateway at every start, unless the variable"
        echo "$(conf_value "$site_lines" token-env | sed "s/^\$/$TOKEN_VAR/") holds it. See \"Company Networks\" in $EASY_DOC."
    fi
    if [[ "$easy_ca_failed" == true ]]; then
        echo
        echo "The CA certificates of $site_ca_host were not saved, see the warning above. Behind a"
        echo "TLS-inspecting proxy, containers and image builds need them."
    fi
    if [[ "$easy_downloads_failed" == true ]]; then
        echo
        echo "Not everything could be downloaded in advance, see the warnings above. Containers and"
        echo "image builds then try it themselves. To copy the files from another computer, see"
        echo "\"Company Networks\" in $EASY_DOC."
    fi
    echo
    platform_summary
    echo "Run this again after unpacking a newer ccd2: it updates what changed."
}

easy_install() {
    local dir p chain i cache arch
    step "Site package $easy_package"
    dir="$(package_dir "$easy_package")"
    check_package "$dir" "$easy_package"
    echo "$dir: ok (profiles: $site_profiles)"

    platform_packages

    step "ccd2 files"
    for p in $site_profiles; do
        chain="$(profile_chain "$p")"
        expand_steps "$chain"
        for ((i = 0; i < ${#step_kinds[@]}; i++)); do
            check_no_cr "${step_kinds[$i]}" "${step_names[$i]}"
        done
    done
    platform_prepare_files
    echo "$INSTALLED_DIR: ok (ccd2 $(ccd2_version "$INSTALLED_DIR"))"

    step "Site settings"
    install_site "$dir" "$easy_package" "$easy_force"

    step "PATH"
    install_path

    step "Claude Code settings"
    if [[ -d "$HOME/.claude" ]]; then
        echo "$HOME/.claude exists."
    else
        mkdir "$HOME/.claude"
        chmod 700 "$HOME/.claude"
        echo "Created $HOME/.claude: log in to Claude Code in your first container."
    fi
    install_statusline
    if [[ -n "$site_gateway" ]]; then
        skip_onboarding
    fi

    easy_ca_failed=false
    if [[ "$site_company" == true ]]; then
        step "Company network"
        check_network
        if [[ -n "$site_ca_host" ]]; then
            cache="$(prepare_cache_dir "")"
            prepare_ca "$cache" "$site_ca_host" || easy_ca_failed=true
        fi
    fi

    platform_podman

    easy_downloads_failed=false
    if [[ "$site_company" == true ]]; then
        # What containers and builds may not reach. No base images: the build pulls
        # them the same way
        step "Downloads (used by containers and image builds instead of the network)"
        cache="$(prepare_cache_dir "")"
        arch="$(container_arch)"
        prepare_claude "$cache" latest "$arch" "$site_proxy" || easy_downloads_failed=true
        prepare_kits "$cache" "$site_profiles" "$arch" "$site_proxy" || easy_downloads_failed=true
    fi

    if [[ "$easy_build" == true ]]; then
        step "Images ($site_profiles; the first build takes a while)"
        # shellcheck disable=SC2086  # profile names: [a-z0-9_-], split on purpose
        build_profiles false false $site_profiles
        platform_after_build
    fi
    print_summary
}

easy_main() {
    local rc state_dir="$HOME/.local/state/ccd2"
    parse_easy_args ${1+"$@"}
    if [[ "$easy_help" == true ]]; then
        platform_usage
        return 0
    fi
    platform_check_host
    mkdir -p "$state_dir"
    easy_log="$state_dir/easy-install.log"
    printf '\n---- %s\n' "$(date)" >> "$easy_log"
    # Not `easy_install | tee || rc=$?`: that would switch off set -e in it
    set +e
    (
        set -e
        easy_install
    ) 2>&1 | tee -a "$easy_log"
    rc=${PIPESTATUS[0]}
    set -e
    if [[ "$rc" != 0 ]]; then
        echo "The easy install did not finish. Log: $easy_log" >&2
    fi
    return "$rc"
}
