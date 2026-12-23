# ccd kit uvpython: Python development with uv-managed
# Python versions; ruff, mypy, pyright and pre-commit as uv tools.
# Features uv and venv (kit.conf); the .venv volume is given to node by the
# start hook 50-venv-chown.sh (via the sudo helper ccd2-chown-venv).
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). Every download
# below is pinned by an ARG (offline preparation).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# sudo for the .venv helper; pkg-config for building Python packages with C
# extensions (the compilers come from the core, e.g. core-dev)
RUN apt-get update && apt-get install -y --no-install-recommends \
    sudo pkg-config curl ca-certificates \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# uv system-wide (binaries go directly into UV_INSTALL_DIR). The installer is
# saved first, so a failed download stops here with curl's message. Downloads
# go through ccd2-with-ca (the contract's: trusts the extra CA certificates of a
# TLS-inspecting proxy, if the launcher mounted them into the build).
ARG UV_VERSION=0.13.10
RUN ccd2-with-ca curl -fsSL -o /tmp/uv-install.sh "https://astral.sh/uv/${UV_VERSION}/install.sh" && \
    ccd2-with-ca env UV_INSTALL_DIR=/usr/local/bin sh /tmp/uv-install.sh && \
    rm /tmp/uv-install.sh && \
    uv --version >/dev/null

# .venv volume ownership (venv feature): the project dir is /workspace/<dir>,
# so the sudoers rule names a helper without arguments, not a chown pattern
# (sudoers wildcards also match spaces and '/').
COPY ccd2-chown-venv /usr/local/bin/
COPY 50-venv-chown.sh /etc/ccd2/entrypoint.d/
RUN chmod 0755 /usr/local/bin/ccd2-chown-venv && \
    chmod 0644 /etc/ccd2/entrypoint.d/50-venv-chown.sh && \
    echo "node ALL=(root) NOPASSWD: /usr/local/bin/ccd2-chown-venv" > /etc/sudoers.d/node-venv && \
    chmod 0440 /etc/sudoers.d/node-venv

USER node

# Python via uv, with python / python3 links
ARG PYTHON_VERSION=3.13
RUN ccd2-with-ca uv python install "$PYTHON_VERSION" && \
    mkdir -p /home/node/.local/bin && \
    ln -s "$(uv python find "$PYTHON_VERSION")" /home/node/.local/bin/python && \
    ln -s "$(uv python find "$PYTHON_VERSION")" /home/node/.local/bin/python3 && \
    /home/node/.local/bin/python --version >/dev/null

# Linting, type checking, pre-commit for git
RUN ccd2-with-ca sh -c 'uv tool install ruff && uv tool install mypy && uv tool install pyright && \
    uv tool install pre-commit'

WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
