#!/usr/bin/env bash
#
# make-dist.sh - Pack a ccd2 zip to hand out (docs/maintainer/development.md, "Packaging"):
#   the files of a commit (default HEAD) without what only developing ccd2 needs
#   (export-ignore in .gitattributes), plus git-ignored site files named with
#   --site / --add. Runs on Linux and macOS and needs only git: the files go into
#   a throwaway index and object store, git archive writes the zip. Nothing in
#   the clone changes but the zip in dist/.
#
# Must run on bash 3.2 (macOS): no namerefs, mapfile, ${x,,}, assoc. arrays;
# empty arrays are expanded as ${a[@]+"${a[@]}"} under set -u.
#
# The file can be sourced: main only runs when executed.
#

set -euo pipefail

# The clone to pack: this script is its lib/make-dist.sh
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_DIR

# Top-level directories of ccd2 itself, never a site package (as in
# lib/windows/easy-install.ps1)
readonly RESERVED_NAMES="bin lib docs site site.examples"
# A site directory with this file is an example to copy, not to hand out
readonly TEMPLATE_MARKER=TEMPLATE
readonly PLACEHOLDER_HOST=example.com
readonly SHIM_SUFFIX=_easyinstall.cmd
readonly MAC_SHIM_SUFFIX=_easyinstall.command
readonly LINUX_SHIM_SUFFIX=_easyinstall.sh
# Top directory of everything in the zip
readonly ZIP_PREFIX=ccd2/
# The version in the zip, for ccd --version (bin/ccd: VERSION_FILE); never
# committed, outside the fingerprinted directories (no image rebuild)
readonly VERSION_FILE=lib/VERSION
# Release tags v<major>.<minor>.<patch> (docs/maintainer/development.md, "Releases"): the
# glob for git describe (bin/ccd: RELEASE_TAG_GLOB), the exact form for --release
readonly RELEASE_TAG_GLOB='v[0-9]*.[0-9]*.[0-9]*'
readonly RELEASE_TAG_RE='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
# Releases are made from commits of this branch
readonly RELEASE_BRANCH=main

die() {
    echo "Error: $1" >&2
    shift
    if [[ $# -gt 0 ]]; then
        printf '%s\n' "$@" >&2
    fi
    exit 1
}

warn() {
    echo "Warning: $1" >&2
    shift
    if [[ $# -gt 0 ]]; then
        printf '%s\n' "$@" >&2
    fi
}

usage() {
    cat <<EOF
Usage: lib/make-dist.sh [options]

Packs ccd2 into a zip to hand out: the files of a commit without what only
developing ccd2 needs (.gitattributes, export-ignore), plus git-ignored site
files named below. Uncommitted changes are not packed. The zip holds its
version (git describe) in ${VERSION_FILE}, shown by ccd --version.

Options:
  --ref <rev>      Commit to pack (default: HEAD)
  --release        Pack a release: the commit must carry exactly one annotated
                   tag vX.Y.Z and be on ${RELEASE_BRANCH}; uncommitted changes
                   are refused, not only reported
  --site <NAME>    Add the site package <NAME>/ (<NAME>/site/ with site.conf
                   and firewall/*.conf, no TEMPLATE, no ${PLACEHOLDER_HOST}) and
                   its starters <name>${SHIM_SUFFIX} (Windows),
                   <name>${MAC_SHIM_SUFFIX} (macOS) and
                   <name>${LINUX_SHIM_SUFFIX} (Linux), written if missing;
                   repeatable
  --add <path>     Add a git-ignored file or directory of the clone, e.g.
                   site (a ready site/, checked as a site package); repeatable
  --out <file.zip> Zip to write (default: dist/ccd2-<version>[-<site>...].zip)
  -h, --help       Show this help
EOF
}

# git on the clone; LF stays LF in and out
g() {
    git -C "$REPO_DIR" -c core.autocrlf=false -c core.safecrlf=false "$@"
}

# The starter of site package $1, as Get-ShimText in lib/windows/easy-install.ps1
# writes it (ASCII, LF, no labels: cmd.exe reads labels unreliably with LF)
shim_text() {
    printf '%s\n' \
        '@echo off' \
        "rem Easy install of ccd2 with the site package $1 (lib\\windows\\easy-install.ps1, docs\\windows.md)." \
        'rem Double-click it, or run it from a normal terminal (not as administrator).' \
        "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"%~dp0lib\\windows\\easy-install.ps1\" $1 %*" \
        'pause'
}

# The macOS starter of site package $1 (lib/macos/easy-install.sh);
# homemac_easyinstall.command is the one of the example home
mac_shim_text() {
    cat <<EOF
#!/bin/bash
# Easy install of ccd2 with the site package $1 (lib/macos/easy-install.sh, docs/macos.md).
# Run it in Terminal as your normal user, not with sudo: bash <this file>
bash "\$(dirname "\$0")/lib/macos/easy-install.sh" $1 \${1+"\$@"}
rc=\$?
if [[ -t 0 ]]; then
    read -r -p "Press Return to close. "
fi
exit "\$rc"
EOF
}

# The Linux starter of site package $1 (lib/linux/easy-install.sh);
# homelinux_easyinstall.sh is the one of the example home
linux_shim_text() {
    cat <<EOF
#!/bin/bash
# Easy install of ccd2 with the site package $1 (lib/linux/easy-install.sh, docs/linux.md).
# Run it in a terminal as your normal user, not with sudo: bash <this file>
exec bash "\$(dirname "\$0")/lib/linux/easy-install.sh" $1 \${1+"\$@"}
EOF
}

# The starter of site package $1 with suffix $2
shim_name() {
    printf '%s%s\n' "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" "$2"
}

# Adds starter $2 for commit $1 to the index with mode $3: the clone's file if
# there is one, else the text on stdin; prints a note on it
add_shim() {
    local commit="$1" shim="$2" mode="$3" sha
    if in_commit "$commit" "$shim"; then
        echo "$shim (committed)"
    elif [[ -f "$REPO_DIR/$shim" ]]; then
        g add -f -- "$shim"
        if [[ "$mode" == 100755 ]]; then
            g update-index --chmod=+x -- "$shim"
        fi
        echo "$shim"
    else
        sha="$(g hash-object -w --stdin)"
        g update-index --add --cacheinfo "$mode,$sha,$shim"
        echo "$shim (written)"
    fi
}

# True if the commit $1 has files at path $2
in_commit() {
    [[ -n "$(g ls-tree -r --name-only "$1" -- "$2")" ]]
}

# A relative path inside the clone, without a trailing slash; dies otherwise
check_rel_path() {
    local p="${1%/}"
    case "/$p/" in
        //) die "--add expects a path, got '$1'" ;;
    esac
    if [[ "$p" == /* ]]; then
        die "--add expects a path relative to $REPO_DIR, got '$1'"
    fi
    case "/$p/" in
        */../* | */./* | /.git/*)
            die "--add expects a path inside $REPO_DIR (no '.', '..' or .git), got '$1'" ;;
    esac
    if [[ ! -e "$REPO_DIR/$p" && ! -L "$REPO_DIR/$p" ]]; then
        die "--add: $REPO_DIR/$p does not exist"
    fi
    printf '%s\n' "$p"
}

# Checks the site directory $1 (site.conf, firewall profiles, no template, no
# placeholder values), as lib/windows/easy-install.ps1 does; $2 names it
check_site_dir() {
    local dir="$1" what="$2" f found=()
    if [[ -f "$dir/$TEMPLATE_MARKER" ]]; then
        die "$what is a template ($dir/$TEMPLATE_MARKER): its values are examples, not yours" \
            "Copy it, fill in the values, remove $TEMPLATE_MARKER and pack that."
    fi
    if [[ ! -f "$dir/site.conf" ]]; then
        die "$what has no $dir/site.conf"
    fi
    for f in "$dir"/firewall/*.conf; do
        if [[ -f "$f" ]]; then
            found+=("$f")
        fi
    done
    if [[ ${#found[@]} -eq 0 ]]; then
        die "$what has no firewall profiles ($dir/firewall/*.conf)" \
            "Examples: site.examples/home/firewall/, site.examples/company/firewall/."
    fi
    # Comment and empty lines may name the placeholder
    found=()
    while IFS= read -r f; do
        found+=("$f")
    done < <(find "$dir" -type f -name '*.conf' -exec grep -H -n -i -F "$PLACEHOLDER_HOST" {} + 2>/dev/null \
        | grep -v -E '^[^:]*:[0-9]+:[[:space:]]*(#|$)' || true)
    if [[ ${#found[@]} -gt 0 ]]; then
        die "$what still names the placeholder host $PLACEHOLDER_HOST" "${found[@]}" \
            "Fill in the values of your site."
    fi
}

# Dies unless $1 can name a site package (as Assert-PackageName in
# lib/windows/easy-install.ps1)
check_site_name() {
    local n
    if [[ ! "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
        die "--site expects a name of letters, digits, '_' and '-', got '$1'"
    fi
    for n in $RESERVED_NAMES; do
        if [[ "$1" == "$n" ]]; then
            die "'$1' is a directory of ccd2 itself, not a site package"
        fi
    done
}

# --site $1 for commit $2: checks the package and adds it with its starters
# to the index; prints a note on them
add_site() {
    local name="$1" commit="$2" win mac linux
    if [[ ! -d "$REPO_DIR/$name/site" ]]; then
        die "no site package '$name': $REPO_DIR/$name/site/ is missing" \
            "A site package is <NAME>/site/ next to lib/ (site.conf, firewall/*.conf)," \
            "e.g. a copy of site.examples/company/ without its $TEMPLATE_MARKER, filled in."
    fi
    if in_commit "$commit" "$name"; then
        die "site package '$name' is committed already: it is in the zip without --site"
    fi
    check_site_dir "$REPO_DIR/$name/site" "site package '$name'"
    g add -f -- "$name"
    win="$(shim_text "$name" | add_shim "$commit" "$(shim_name "$name" "$SHIM_SUFFIX")" 100644)" || exit 1
    mac="$(mac_shim_text "$name" | add_shim "$commit" "$(shim_name "$name" "$MAC_SHIM_SUFFIX")" 100755)" || exit 1
    linux="$(linux_shim_text "$name" | add_shim "$commit" "$(shim_name "$name" "$LINUX_SHIM_SUFFIX")" 100755)" || exit 1
    echo "$win, $mac, $linux"
}

# --add $1 for commit $2: adds the path to the index; never replaces files of
# the commit
add_path() {
    local p="$1" commit="$2"
    if in_commit "$commit" "$p"; then
        die "--add $p: it is in $commit already (only files git does not track can be added)"
    fi
    if [[ "$p" == site ]]; then
        check_site_dir "$REPO_DIR/site" "site/"
    fi
    g add -f -- "$p"
}

# The release tag of commit $1 (--release): its one annotated tag vX.Y.Z, on
# branch RELEASE_BRANCH; dies otherwise
release_tag() {
    local commit="$1" t found=()
    while IFS= read -r t; do
        if [[ "$t" =~ $RELEASE_TAG_RE ]]; then
            found+=("$t")
        fi
    done < <(g tag --points-at "$commit")
    if [[ ${#found[@]} -eq 0 ]]; then
        die "--release: commit $(g rev-parse --short "$commit") has no tag vX.Y.Z" \
            "Tag it first: git tag -a vX.Y.Z -m 'ccd2 X.Y.Z' (docs/maintainer/development.md, \"Releases\")."
    fi
    if [[ ${#found[@]} -gt 1 ]]; then
        die "--release: commit $(g rev-parse --short "$commit") has more than one release tag: ${found[*]}" \
            "Delete the wrong one (if it was never handed out): git tag -d <tag>"
    fi
    t="${found[0]}"
    if [[ "$(g cat-file -t "refs/tags/$t")" != tag ]]; then
        die "--release: $t is a lightweight tag; releases need an annotated one (tagger, date)" \
            "If it was never handed out: git tag -d $t && git tag -a $t -m 'ccd2 ${t#v}' $(g rev-parse --short "$commit")"
    fi
    if ! g merge-base --is-ancestor "$commit" "refs/heads/$RELEASE_BRANCH" 2> /dev/null; then
        die "--release: $t is not on branch $RELEASE_BRANCH" \
            "Release from $RELEASE_BRANCH: merge the commit there first."
    fi
    printf '%s\n' "$t"
}

# True if the clone's .gitattributes is not the one of commit $1 (missing,
# untracked or changed): git archive takes export-ignore from the commit
attributes_differ() {
    local in_commit="" in_tree=""
    in_commit="$(g rev-parse --verify --quiet "$1:.gitattributes" || true)"
    if [[ -f "$REPO_DIR/.gitattributes" ]]; then
        in_tree="$(g hash-object -- .gitattributes)"
    fi
    [[ "$in_commit" != "$in_tree" ]]
}

# Checks tree $1 before it is packed: LF only, bin/ccd executable
check_tree() {
    local tree="$1" cr
    cr="$(g grep -l -I -e $'\r' "$tree" -- || true)"
    if [[ -n "$cr" ]]; then
        die "files with Windows line endings (CR):" "${cr//$tree:/  }" \
            "ccd and ccd.ps1 refuse them in images, and the Windows scripts need LF." \
            "Convert them to LF (or leave them out)."
    fi
    if [[ "$(g ls-tree "$tree" -- bin/ccd)" != 100755* ]]; then
        die "bin/ccd is not executable in the commit" "Fix it: git update-index --chmod=+x bin/ccd"
    fi
}

main() {
    local ref=HEAD out="" sites=() adds=() a commit version objects tmp tree
    local notes=() name p size release=false sha

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --ref | --site | --add | --out)
                [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value" "See: lib/make-dist.sh --help"
                case "$1" in
                    --ref) ref="$2" ;;
                    --site) check_site_name "$2"; sites+=("$2") ;;
                    --add) p="$(check_rel_path "$2")" || exit 1; adds+=("$p") ;;
                    --out) out="$2" ;;
                esac
                shift 2
                ;;
            --release) release=true; shift ;;
            -h | --help) usage; return 0 ;;
            *) die "unknown argument '$1'" "See: lib/make-dist.sh --help" ;;
        esac
    done

    command -v git > /dev/null || die "git not found" "make-dist.sh packs from a git clone of ccd2."
    [[ -d "$REPO_DIR/.git" || -f "$REPO_DIR/.git" ]] \
        || die "$REPO_DIR is no git clone" "make-dist.sh packs from a git clone of ccd2."
    commit="$(g rev-parse --verify --quiet "$ref^{commit}")" || die "no commit '$ref'"
    if [[ "$release" == true ]]; then
        version="$(release_tag "$commit")" || exit 1
    else
        version="$(g describe --tags --match "$RELEASE_TAG_GLOB" --always "$commit")"
    fi
    if [[ "$commit" == "$(g rev-parse HEAD)" ]]; then
        if [[ -n "$(g status --porcelain --untracked-files=no)" ]]; then
            if [[ "$release" == true ]]; then
                die "--release: uncommitted changes" "Commit or stash them: a release is exactly its commit."
            fi
            warn "uncommitted changes are not packed (the zip is $version)"
        fi
        if attributes_differ "$commit"; then
            warn ".gitattributes differs from $version: the zip leaves out what the" \
                "commit's .gitattributes says (export-ignore); commit it first"
        fi
    fi

    if [[ -z "$out" ]]; then
        out="$REPO_DIR/dist/ccd2-$version"
        for name in ${sites[@]+"${sites[@]}"}; do
            out="$out-$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"
        done
        out="$out.zip"
        mkdir -p "$REPO_DIR/dist"
    fi
    [[ "$out" == *.zip ]] || die "--out expects a file name ending in .zip, got '$out'"
    [[ "$out" == /* ]] || out="$PWD/$out"
    [[ -d "$(dirname "$out")" ]] || die "no directory $(dirname "$out") for $out"

    # A throwaway index and object store (the clone's objects as alternate), so
    # site files never become objects of the clone
    objects="$(cd "$REPO_DIR" && cd "$(git rev-parse --git-path objects)" && pwd)"
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/ccd2-dist.XXXXXX")"
    # shellcheck disable=SC2064 # expand tmp now
    trap "rm -rf '$tmp'" EXIT
    mkdir "$tmp/objects"
    export GIT_INDEX_FILE="$tmp/index" GIT_OBJECT_DIRECTORY="$tmp/objects"
    export GIT_ALTERNATE_OBJECT_DIRECTORIES="$objects"

    g read-tree "$commit"
    for name in ${sites[@]+"${sites[@]}"}; do
        a="$(add_site "$name" "$commit")" || exit 1
        notes+=("site package $name/, $a")
    done
    for p in ${adds[@]+"${adds[@]}"}; do
        add_path "$p" "$commit"
        notes+=("added $p")
    done
    # Last, so that nothing added replaces it
    if in_commit "$commit" "$VERSION_FILE"; then
        die "$VERSION_FILE is committed in $version: only make-dist.sh writes it" \
            "Remove it: git rm --cached $VERSION_FILE"
    fi
    sha="$(printf '%s\n' "${version#v}" | g hash-object -w --stdin)"
    g update-index --add --cacheinfo "100644,$sha,$VERSION_FILE"
    tree="$(g write-tree)"
    check_tree "$tree"
    [[ ! -e "$out" ]] || die "$out exists already" "Remove it or choose another --out."

    # Attributes (export-ignore) come from the .gitattributes of the tree
    g archive --format=zip --prefix="$ZIP_PREFIX" -o "$out" "$tree"
    size="$(wc -c < "$out" | tr -d ' ')"
    if [[ "$release" == true ]]; then
        echo "Packed the release ccd2 $version into $out ($(( (size + 1023) / 1024 )) KiB)"
    else
        echo "Packed ccd2 $version into $out ($(( (size + 1023) / 1024 )) KiB)"
    fi
    for a in ${notes[@]+"${notes[@]}"}; do
        echo "  $a"
    done
    if [[ "$release" == true ]]; then
        echo "Push the tag, if not done yet: git push origin $version"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main ${1+"$@"}
    exit
fi
