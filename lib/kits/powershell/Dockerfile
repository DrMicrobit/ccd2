# ccd kit powershell: PowerShell 7 (pwsh) with the modules Pester and
# PSScriptAnalyzer, e.g. to lint and test PowerShell scripts.
#
# The files are pinned in downloads.conf (not by ARG: the host's offline
# preparation reads the same list). install.sh takes each from the offline
# cache if the launcher mounted it at /opt/ccd2/cache/kits/powershell, else
# downloads it, and checks its sha256; it installs apt packages only if the
# image lacks them (none on the node:* images).
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# No telemetry, no update check (also for the check run in install.sh)
ENV POWERSHELL_TELEMETRY_OPTOUT=1
ENV POWERSHELL_UPDATECHECK=Off

COPY downloads.conf install.sh /tmp/ccd2-powershell/
# Through the contract's ccd2-with-ca: trusts the extra CA certificates of a
# TLS-inspecting proxy, if the launcher mounted them
RUN ccd2-with-ca sh /tmp/ccd2-powershell/install.sh && rm -rf /tmp/ccd2-powershell

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
