# ccd kit firewall: init-firewall.sh restricts outbound traffic to a firewall
# profile (nftables), run as root via sudo. The required start hook runs it when
# the launcher mounted its separate firewall-auto marker; the profile file is
# always preserved for a later manual application, including --firewall off.
# The firewall feature
# (kit.conf) gives the container NET_ADMIN/NET_RAW; the contract's entrypoint
# takes them away from node, so only root can change the rules.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# What init-firewall.sh uses: nft, curl and jq (GitHub's ranges), getent (libc-bin)
RUN apt-get update && apt-get install -y --no-install-recommends \
    sudo nftables curl jq ca-certificates \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && command -v nft && command -v getent && command -v sudo

COPY init-firewall.sh /usr/local/bin/
COPY 90-firewall.required.sh /etc/ccd2/entrypoint.d/
# The sudoers rule allows the script only without arguments (""): its one input
# is the profile file, which node cannot change
RUN chmod 755 /usr/local/bin/init-firewall.sh /etc/ccd2/entrypoint.d/90-firewall.required.sh && \
    echo 'node ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh ""' > /etc/sudoers.d/node-firewall && \
    chmod 0440 /etc/sudoers.d/node-firewall && \
    visudo -cf /etc/sudoers.d/node-firewall

USER node
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
