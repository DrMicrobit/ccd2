# ccd kit podman: rootless podman inside the rootless ccd container, without
# --privileged, added capabilities or the host's podman socket. Storage is native
# overlay in the volume of kit.conf (overlay on the container's own overlay does
# not work), networks are pasta's.
#
# ccd passes CCD2_BASE_IMAGE (the image of the previous step).
ARG CCD2_BASE_IMAGE
FROM ${CCD2_BASE_IMAGE}
USER root

# uidmap: newuidmap; passt: pasta; nftables: port and network rules of netavark;
# libcap2-bin: setcap; util-linux: flock and setsid of the start hook
RUN apt-get update && apt-get install -y --no-install-recommends \
    podman crun uidmap passt netavark aardvark-dns nftables ca-certificates \
    libcap2-bin util-linux \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && podman --version && command -v crun pasta nft flock setsid

# Debian's setuid newuidmap writes the user mapping as root, for which the kernel
# wants CAP_SYS_ADMIN. With a file capability it stays node, who owns the new
# user namespace, and needs nothing else.
RUN chmod u-s /usr/bin/newuidmap /usr/bin/newgidmap && \
    setcap cap_setuid+ep /usr/bin/newuidmap && \
    setcap cap_setgid+ep /usr/bin/newgidmap && \
    getcap /usr/bin/newuidmap | grep -q cap_setuid && \
    getcap /usr/bin/newgidmap | grep -q cap_setgid

# IDs for the inner containers: all of this container's but root and node itself.
# Replaces useradd's 100000:65536, which this container does not have on a host
# that gives its user the usual 65536 IDs. One range list only: podman adds up all
# lines of a user.
RUN printf 'node:1:999\nnode:1001:64535\n' > /etc/subuid && cp /etc/subuid /etc/subgid

COPY --chmod=644 containers.conf /etc/containers/containers.conf.d/50-ccd2.conf
COPY --chmod=755 40-podman-lock.required.sh /etc/ccd2/entrypoint.d/

USER node
# A fresh volume takes over the owner of this directory
RUN mkdir -p /home/node/.local/share/containers
WORKDIR /workspace

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
