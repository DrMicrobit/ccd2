# ccd kit git: git, its pager less, and tools around git.
# pre-commit is a uv tool and lives in the uvpython kit.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). Every download
# below is pinned by an ARG (offline preparation).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

RUN apt-get update && apt-get install -y --no-install-recommends \
    git less gh curl ca-certificates \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && git --version >/dev/null && less --version >/dev/null && gh --version >/dev/null

# git-delta for better diffs (download via the contract's ccd2-with-ca: trusts
# the extra CA certificates of a TLS-inspecting proxy, if mounted into the build)
ARG GIT_DELTA_VERSION=0.22.0
RUN ARCH=$(dpkg --print-architecture) && \
    ccd2-with-ca curl -fsSLO "https://github.com/dandavison/delta/releases/download/${GIT_DELTA_VERSION}/git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
    dpkg -i "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
    rm "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
    delta --version >/dev/null

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
