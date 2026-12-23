# ccd kit web: what web projects need beyond Node.js. Needs Node.js/npm in
# the image (core-dev has them). Frameworks, linters and test runners are not
# here: each project pins them in its package.json.
#
# - pnpm, the package manager (strict: code cannot import undeclared packages)
# - typescript-language-server with TypeScript, for Claude Code's TypeScript
#   plugin (diagnostics after its tools Edit and Write)
# - sqlite3, the SQLite command line (one container, so databases are files)
# - jq, used by the hook of ccd2-web-init
# - ccd2-web-init: copies starter/ (agent rules, a Claude Code hook) into a
#   project
#
# npm's and pnpm's caches live in the global named volume ccd2-node-cache at
# /home/node/.cache/ccd2-node (kit.conf), shared by all containers.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). Every download
# below is pinned by an ARG (offline preparation).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# Only the packages the image lacks are installed: on a core that has them all
# this step needs no network.
RUN command -v npm >/dev/null || { echo "kit web needs Node.js/npm in the image (e.g. core-dev)" >&2; exit 1; } && \
    missing=""; \
    for p in sqlite3 jq; do \
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' \
            || missing="$missing $p"; \
    done; \
    if [ -n "$missing" ]; then \
        apt-get update && apt-get install -y --no-install-recommends $missing \
        && apt-get clean && rm -rf /var/lib/apt/lists/*; \
    fi \
    && sqlite3 --version >/dev/null && jq --version >/dev/null

# Global npm prefix owned by node, as in the playwright kit (same path, so the
# order of both kits does not matter): node may add global tools itself.
RUN mkdir -p /usr/local/share/npm-global/lib && chown -R node:node /usr/local/share/npm-global
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH="$PATH:/usr/local/share/npm-global/bin"

COPY ccd2-web-init /usr/local/bin/
COPY starter/ /usr/local/share/ccd2/web-starter/
RUN chmod 0755 /usr/local/bin/ccd2-web-init && \
    chmod -R a+rX,go-w /usr/local/share/ccd2/web-starter && \
    chmod 0755 /usr/local/share/ccd2/web-starter/claude/hooks/*.sh

USER node

# Global tools from the npm registry, via the contract's ccd2-with-ca (trusts
# the extra CA certificates of a TLS-inspecting proxy, if mounted into the
# build). TypeScript stays at 6: typescript-language-server drives tsserver,
# which TypeScript 7 (the native compiler) no longer has. Projects pin their own
# TypeScript; the language server prefers the project's.
ARG PNPM_VERSION=12.29.0
ARG TYPESCRIPT_VERSION=6.0.3
ARG TYPESCRIPT_LANGUAGE_SERVER_VERSION=6.1.0
RUN npm_config_cache=/tmp/npm-cache ccd2-with-ca npm install -g --no-fund --no-audit \
        "pnpm@${PNPM_VERSION}" \
        "typescript@${TYPESCRIPT_VERSION}" \
        "typescript-language-server@${TYPESCRIPT_LANGUAGE_SERVER_VERSION}" && \
    rm -rf /tmp/npm-cache && \
    test "$(pnpm --version)" = "${PNPM_VERSION}" && \
    test "$(tsc --version)" = "Version ${TYPESCRIPT_VERSION}" && \
    typescript-language-server --version >/dev/null

# Caches in the volume's mount point, owned by node (a fresh named volume takes
# over the ownership of the directory it is mounted on). pnpm's settings go to
# its global config file, checked by reading them back.
ENV npm_config_cache=/home/node/.cache/ccd2-node/npm
RUN mkdir -p /home/node/.cache/ccd2-node && \
    pnpm config set --global store-dir /home/node/.cache/ccd2-node/pnpm-store && \
    pnpm config set --global cache-dir /home/node/.cache/ccd2-node/pnpm-cache && \
    test "$(pnpm config get store-dir)" = /home/node/.cache/ccd2-node/pnpm-store && \
    test "$(pnpm config get cache-dir)" = /home/node/.cache/ccd2-node/pnpm-cache

WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
