# ccd kit bash32: bash 3.2 as /usr/local/bin/bash-3.2, to test
# scripts that must run on macOS, whose /bin/bash is this old. Run a script
# with it: `bash-3.2 -n x.sh` only finds syntax errors, most of what 3.2 lacks
# (declare -A, ${x,,}, "${empty[@]}" under set -u) fails when it runs.
# Never installed as bash or sh: the image's own scripts need bash 5.
#
# Built from Apple's source, which has their changes and is on GitHub: the build
# needs deb.debian.org and github.com, like that of the git kit.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE

# Compiler and source stay in this stage
FROM ${CCD2_BASE_IMAGE} AS build
USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc libc6-dev make byacc autotools-dev git ca-certificates
# Pinned by commit id, which git checks (tag bash-144: bash 3.2.57). Through the
# contract's ccd2-with-ca: trusts the extra CA certificates of a TLS-inspecting
# proxy, if mounted into the build.
ARG BASH32_COMMIT=51bf3fc6f26e9517c3a2e4bc3d208f9b39b87178
COPY build.sh compat.h xlocale.h /tmp/ccd2-bash32/
RUN ccd2-with-ca sh /tmp/ccd2-bash32/build.sh "$BASH32_COMMIT" /tmp/bash-3.2

FROM ${CCD2_BASE_IMAGE}
USER root
COPY --from=build --chmod=755 /tmp/bash-3.2 /usr/local/bin/bash-3.2
# It runs here, is 3.2 and has none of bash 4's syntax
RUN bash-3.2 --version | grep -q 'version 3\.2\.57' \
    && test "$(bash-3.2 -c 'a=(x y); [[ ab =~ ^a(b)$ ]] && echo "${BASH_REMATCH[1]}${#a[@]}$(echo ok)"')" = b2ok \
    && ! bash-3.2 -c 'x=A; echo "${x,,}"' 2>/dev/null

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
