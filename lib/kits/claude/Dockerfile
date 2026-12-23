# ccd kit claude: runs Claude Code. The install itself is not in
# the image: it lives in the global volume ccd2-claude-install, shared by all
# containers with this kit. The start hook 10-claude.sh links or
# first-time installs it; the claude feature (kit.conf) adds the mounts.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step) and, as this kit
# has the claude feature, HOST_USER.
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# curl and ca-certificates for the installer, ps is called by Claude Code.
# Only the packages the image lacks are installed: on a core that has them all
# (e.g. the node:* images) this step needs no network. tar and gzip (essential)
# unpack an offline Claude Code tarball in the start hook.
RUN missing=""; \
    for p in bash curl ca-certificates procps; do \
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' \
            || missing="$missing $p"; \
    done; \
    if [ -n "$missing" ]; then \
        apt-get update && apt-get install -y --no-install-recommends $missing \
        && apt-get clean && rm -rf /var/lib/apt/lists/*; \
    fi \
    && curl --version >/dev/null && ps --version >/dev/null && command -v flock >/dev/null \
    && command -v tar >/dev/null && command -v gzip >/dev/null

COPY 10-claude.sh /etc/ccd2/entrypoint.d/
COPY 20-claude.zsh /etc/ccd2/zshrc.d/
RUN chmod 0644 /etc/ccd2/entrypoint.d/10-claude.sh /etc/ccd2/zshrc.d/20-claude.zsh

# ccy (kit.conf names it in ccd's banner) for bash too, not only in zsh
# (20-claude.zsh): profiles without the zsh kit get it as well. bash.bashrc is
# read by interactive bash.
RUN printf '%s\n' '' \
    '# ccd2 claude kit: Claude Code without permission prompts' \
    "alias ccy='claude --dangerously-skip-permissions'" \
    >> /etc/bash.bashrc

# Compatibility symlink for host paths hardcoded in Claude config files
# (e.g., plugin installLocation paths contain /home/<user>/.claude/...).
# Skipped when no host user is known (empty) or it is `node` (path already exists).
ARG HOST_USER
RUN if [ -n "${HOST_USER}" ] && [ "${HOST_USER}" != "node" ]; then \
        mkdir -p "/home/${HOST_USER}" && \
        chown node:node "/home/${HOST_USER}" && \
        ln -sfn /home/node/.claude "/home/${HOST_USER}/.claude"; \
    fi

USER node
# Mount points owned by node: a fresh named volume takes over the ownership of
# the directory it is mounted on. ~/.local/share/claude and ~/.local/state/claude
# are the volumes ccd2-claude-install and ccd2-claude-state.
RUN mkdir -p /home/node/.claude \
    /home/node/.local/share/claude /home/node/.local/state/claude
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
