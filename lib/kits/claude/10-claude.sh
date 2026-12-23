#!/bin/bash
# Start hook of the claude kit (claude feature), run by the
# entrypoint as node for any container command: link (or first-time install)
# the shared Claude Code install.
#
# Claude Code lives in the global named volume ccd2-claude-install, mounted at
# ~/.local/share/claude and shared by all ccd containers with the claude kit.
# Only the ~/.local/bin/claude symlink lives in the (ephemeral) container layer,
# so it is recreated here on every start.
#
# Offline install: the host may mount a directory of Claude Code release
# tarballs (the npm packages claude-code-linux-<arch>-<version>.tgz, holding the
# binary as package/claude) at CCD2_CLAUDE_OFFLINE_DIR. The newest one for this
# architecture is put into the shared volume if that version is not there yet;
# the online installer only runs when the volume is still empty after that.

set -uo pipefail

CLAUDE_VERSIONS_DIR="$HOME/.local/share/claude/versions"
CLAUDE_LINK="$HOME/.local/bin/claude"
# Lives in the shared ccd2-claude-state volume, so concurrent container starts
# don't both run the installer.
LOCK_FILE="$HOME/.local/state/claude/ccd2-entrypoint.lock"
OFFLINE_DIR="${CCD2_CLAUDE_OFFLINE_DIR:-/opt/ccd2/cache/claude-code}"

latest_version() {
    find "$CLAUDE_VERSIONS_DIR" -mindepth 1 -maxdepth 1 -type f -executable \
        -printf '%f\n' 2>/dev/null | sort -V | tail -n 1
}

# npm architecture name of this machine (x64, arm64), empty if unknown
claude_arch() {
    case "$(uname -m)" in
        x86_64 | amd64) echo x64 ;;
        aarch64 | arm64) echo arm64 ;;
    esac
}

# Put the newest offline tarball's version into the shared volume, unless it
# is there already. Unpacked next to its final place and renamed, so a
# half-written binary is never linked. Failure only warns.
install_offline() {
    local arch tgz version tmp
    arch="$(claude_arch)"
    [[ -n "$arch" && -d "$OFFLINE_DIR" ]] || return 0
    tgz="$(find "$OFFLINE_DIR" -maxdepth 1 -type f -name "claude-code-linux-${arch}-*.tgz" \
        -printf '%f\n' 2>/dev/null | sort -V | tail -n 1)"
    [[ -n "$tgz" ]] || return 0
    version="${tgz#"claude-code-linux-${arch}-"}"
    version="${version%.tgz}"
    if [[ ! "$version" =~ ^[0-9][0-9A-Za-z.+-]*$ ]]; then
        echo "Warning: ignoring $OFFLINE_DIR/$tgz (no version in its name)" >&2
        return 1
    fi
    [[ -x "$CLAUDE_VERSIONS_DIR/$version" ]] && return 0
    echo "Installing Claude Code $version from the offline cache (one-time, for all projects)..."
    mkdir -p "$CLAUDE_VERSIONS_DIR" || return 1
    tmp="$(mktemp -d "$CLAUDE_VERSIONS_DIR/.offline.XXXXXX")" || return 1
    if tar -xzf "$OFFLINE_DIR/$tgz" -C "$tmp" package/claude \
        && chmod 0755 "$tmp/package/claude" \
        && mv -f "$tmp/package/claude" "$CLAUDE_VERSIONS_DIR/$version"; then
        rm -rf "$tmp"
    else
        rm -rf "$tmp"
        echo "Warning: cannot install Claude Code from $OFFLINE_DIR/$tgz" >&2
        return 1
    fi
}

setup_claude() {
    local latest
    install_offline
    latest="$(latest_version)"
    if [[ -z "$latest" ]]; then
        echo "Claude Code not found in shared volume, installing (one-time, for all projects)..."
        curl -fsSL https://claude.ai/install.sh | bash || return 1
        latest="$(latest_version)"
        [[ -n "$latest" ]] || return 1
    fi
    mkdir -p "$(dirname "$CLAUDE_LINK")" && ln -sfn "$CLAUDE_VERSIONS_DIR/$latest" "$CLAUDE_LINK"
}

# A failure (e.g. offline) never blocks the container: the entrypoint only warns.
mkdir -p "$(dirname "$LOCK_FILE")"
exec 9>"$LOCK_FILE"
flock 9
if ! setup_claude; then
    echo "Warning: Claude Code setup failed; 'claude' may be unavailable" >&2
    exit 1
fi
if [[ "${CCD2_UPDATE_CLAUDE:-}" == "1" ]]; then
    echo "Updating Claude Code (shared by all projects)..."
    if ! { "$CLAUDE_LINK" update && setup_claude; }; then
        echo "Warning: Claude Code update failed" >&2
        exit 1
    fi
fi
