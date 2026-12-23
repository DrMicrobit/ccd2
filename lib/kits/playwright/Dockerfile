# ccd kit playwright: headless-browser (Playwright/Chromium)
# system libraries. Needs Node.js/npx in the image (core-dev has it).
#
# Only the OS libraries are baked in (install-deps runs apt-get, hence root).
# The browser binaries live in the global named volume ccd2-playwright mounted at
# /ms-playwright, shared by all containers; each Playwright version's browser is
# installed there once, by ccd2-playwright-fetch (`ccd fetch playwright`).
# Pre-create the mount point as `node`: a fresh named volume takes over the
# ownership of the directory it is mounted on.
# Baking a browser into the image would not work: the volume hides it.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). The Playwright
# version is pinned by an ARG and only selects the system libraries: "latest"
# would be whatever was newest when each computer built the image. The browsers
# are not tied to it.
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# Global npm prefix owned by node. npx fails with ENOENT unless the prefix's
# lib/ exists, so create it even though nothing is installed globally here.
RUN command -v npx >/dev/null || { echo "kit playwright needs Node.js/npx in the image (e.g. core-dev)" >&2; exit 1; } && \
    mkdir -p /usr/local/share/npm-global/lib && chown -R node:node /usr/local/share/npm-global

ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH="$PATH:/usr/local/share/npm-global/bin"

# npx downloads from the npm registry via the contract's ccd2-with-ca (trusts the
# extra CA certificates of a TLS-inspecting proxy, if mounted into the build)
ARG PLAYWRIGHT_VERSION=1.64.1
RUN npm_config_cache=/tmp/npm-cache ccd2-with-ca npx -y playwright@${PLAYWRIGHT_VERSION} install-deps chromium && \
    rm -rf /tmp/npm-cache /var/lib/apt/lists/* && \
    mkdir -p /ms-playwright && chown node:node /ms-playwright

ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
# No browser garbage collection: an install would delete every browser no
# package registered in /ms-playwright/.links still needs, and the packages of
# other containers (and of ccd fetch, removed after it) are not there. The
# volume is shared, so no single container may clean it up; ccd fetch
# playwright --remove <version> does.
ENV PLAYWRIGHT_SKIP_BROWSER_GC=1
# The command of `ccd fetch playwright`: installs the browsers of a Playwright
# version (default: the newest stable one) into the volume, in a container
# without firewall
COPY ccd2-playwright-fetch /usr/local/bin/
# At start, the hook says when the project's browser is missing (and how to
# fetch it); ccd2-playwright-check does the same on demand
COPY ccd2-playwright-check /usr/local/bin/
COPY 60-playwright.sh /etc/ccd2/entrypoint.d/
RUN chmod 0755 /usr/local/bin/ccd2-playwright-fetch /usr/local/bin/ccd2-playwright-check && \
    chmod 0644 /etc/ccd2/entrypoint.d/60-playwright.sh
USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
