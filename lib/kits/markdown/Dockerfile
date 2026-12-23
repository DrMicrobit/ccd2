# ccd kit markdown: rumdl, the Markdown linter (`rumdl check .`, with --fix
# also formats). Works on every core: the release binary is the static musl
# build.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step). Every download
# below is pinned by an ARG (offline preparation).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# Only the packages the image lacks are installed: on a core that has them all
# (e.g. the node:* images) this step needs no network.
RUN missing=""; \
    for p in curl ca-certificates; do \
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' \
            || missing="$missing $p"; \
    done; \
    if [ -n "$missing" ]; then \
        apt-get update && apt-get install -y --no-install-recommends $missing \
        && apt-get clean && rm -rf /var/lib/apt/lists/*; \
    fi \
    && curl --version >/dev/null && command -v tar >/dev/null && command -v gzip >/dev/null

# rumdl from its GitHub release, checked against the sha256 published there
# (version and both sha256 change together). The download goes through the
# contract's ccd2-with-ca: trusts the extra CA certificates of a TLS-inspecting
# proxy, if mounted into the build.
ARG RUMDL_VERSION=0.4.2
ARG RUMDL_SHA256_AMD64=0e095a6c1f26f59fb9afbd5e330ace2fb6a389f8b04faa808d562d02bd95ea35
ARG RUMDL_SHA256_ARM64=a38b39d67e650c1e8133df66a0eed2406a7ed441aec0cd12e4e1381ef8b4c810
RUN case "$(dpkg --print-architecture)" in \
        amd64) target=x86_64; sha="$RUMDL_SHA256_AMD64" ;; \
        arm64) target=aarch64; sha="$RUMDL_SHA256_ARM64" ;; \
        *) echo "markdown kit: no rumdl build for $(dpkg --print-architecture)" >&2; exit 1 ;; \
    esac && \
    file="rumdl-v${RUMDL_VERSION}-${target}-unknown-linux-musl.tar.gz" && \
    work=$(mktemp -d) && \
    ccd2-with-ca curl -fsSL -o "$work/$file" "https://github.com/rvben/rumdl/releases/download/v${RUMDL_VERSION}/$file" && \
    echo "$sha  $work/$file" | sha256sum -c --quiet - && \
    tar -xzf "$work/$file" --no-same-owner -C "$work" rumdl && \
    install -m 0755 "$work/rumdl" /usr/local/bin/rumdl && \
    rm -rf "$work" && \
    rumdl --version >/dev/null

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
