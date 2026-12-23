# ccd kit media: audio/video tools.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

RUN apt-get update && apt-get install -y --no-install-recommends \
    ffmpeg \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && ffmpeg -version >/dev/null

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
