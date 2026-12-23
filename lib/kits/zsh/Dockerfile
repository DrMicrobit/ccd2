# ccd kit zsh: zsh with oh-my-zsh, powerlevel10k and fzf.
# ~/.zshrc sources /etc/ccd2/zshrc.d/*.zsh (zshrc-ccd2.zsh), where kits drop
# their interactive setup; 10-ccd2.zsh has the prompt, window title and history.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). The download is
# pinned by an ARG (offline preparation).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# zsh-in-docker clones oh-my-zsh and its plugins: git, curl
RUN apt-get update && apt-get install -y --no-install-recommends \
    zsh fzf git curl ca-certificates \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && fzf --zsh >/dev/null

COPY 10-ccd2.zsh /etc/ccd2/zshrc.d/
RUN chmod 0644 /etc/ccd2/zshrc.d/10-ccd2.zsh

USER node
ENV SHELL=/bin/zsh

# oh-my-zsh and powerlevel10k. The fzf plugin finds fzf's key bindings and
# completion itself: from Debian's docs where they exist (not on core-slim),
# else via `fzf --zsh` (fzf >= 0.48, checked above). The script is saved first,
# so a failed download stops here with curl's message; it and its git clones go
# through the contract's ccd2-with-ca (trusts the extra CA certificates of a
# TLS-inspecting proxy, if the launcher mounted them into the build).
ARG ZSH_IN_DOCKER_VERSION=1.2.1
RUN ccd2-with-ca sh -c 'curl -fsSL -o /tmp/zsh-in-docker.sh \
        "https://github.com/deluan/zsh-in-docker/releases/download/v${ZSH_IN_DOCKER_VERSION}/zsh-in-docker.sh" && \
    sh /tmp/zsh-in-docker.sh -p git -p fzf -x' && \
    rm /tmp/zsh-in-docker.sh

# Source the drop-ins from .zshrc (see zshrc-ccd2.zsh).
# A COPY'd file instead of a Dockerfile heredoc: buildah only supports heredocs
# from 1.33 (podman 4.8), Debian 12 ships podman 4.3.
COPY --chown=node:node zshrc-ccd2.zsh /tmp/zshrc-ccd2.zsh
RUN cat /tmp/zshrc-ccd2.zsh >> /home/node/.zshrc && rm /tmp/zshrc-ccd2.zsh

WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
