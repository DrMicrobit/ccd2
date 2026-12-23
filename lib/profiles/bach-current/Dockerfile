# ccd bach-current profile: python plus the kits playwright
# and media, then this: tools used day to day (some temporarily) that are no
# kit of their own. Applied after all kits of the profile chain.
#
# ccd passes CCD2_BASE_IMAGE (the image of the last kit).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# On top of python and buildpack-deps (which already has wget, ssh, unzip,
# a C toolchain, ...)
RUN apt-get update && apt-get install -y --no-install-recommends \
    man-db gnupg2 vim \
    sqlite3 xsltproc \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
