# ccd kit agent-essentials: tools AI agents use in any
# project, a UTF-8 locale, an editor and tmux (e.g. for a server next to the
# agent). Works on every core.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

RUN apt-get update && apt-get install -y --no-install-recommends \
    shellcheck jq locales nano procps tmux \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && shellcheck --version >/dev/null && jq --version >/dev/null && ps --version >/dev/null \
    && tmux -V >/dev/null

# UTF-8 locale (the contract only sets C.UTF-8)
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen && \
    locale -a | grep -qx 'en_US.utf8'

ENV LANG=en_US.UTF-8
ENV LC_ALL=en_US.UTF-8
ENV LESSCHARSET=utf-8
ENV EDITOR=nano
ENV VISUAL=nano

COPY --chmod=644 tmux.conf /etc/tmux.conf

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
