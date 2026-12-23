# ccd contract: applied by ccd to the upstream image of every core
# (cores/<name>/core.conf, from=), passed as build arg CCD2_FROM. Not a core,
# kit or profile: it only makes an image runnable by ccd.
#
# Holds the contract every ccd container relies on:
# - user `node` with uid/gid 1000: ccd runs --userns=keep-id:uid=1000,gid=1000,
#   which maps the host user to it. Upstream images that already have it (node:*)
#   keep it; any other uid-1000 user is refused.
# - the entrypoint that drops node's capabilities and runs the kits' start hooks
#   in /etc/ccd2/entrypoint.d; it needs bash and setpriv
# - mount points pre-created as `node`: a fresh named volume takes over the
#   ownership of the directory it is mounted on, otherwise it would be root's
# - bash history in the per-project volume at /commandhistory
# - extra CA certificates: when the launcher mounts /etc/ccd2/extra-ca.pem, the
#   entrypoint writes a bundle (system + extra) to /etc/ccd2/ca, which the
#   launcher's SSL_CERT_FILE & co. point at (ccd2-ca-bundle.sh); in builds, kits
#   run their HTTPS downloads through ccd2-with-ca, which does the same for the
#   certificates the launcher mounts into the build (ccd2-with-ca.sh)
# Every image built on it must end with USER node and WORKDIR /workspace
# (ccd checks this before podman run).
#
# Must work on any Debian-based upstream image: idempotent steps, and no packages
# are installed, so it builds without network.
# Keep it small: tools and agents belong in kits (kits/), never here.
# No heredocs (buildah < 1.33).

ARG CCD2_FROM
FROM ${CCD2_FROM}
# Again inside the stage, for the error message below
ARG CCD2_FROM
USER root

ARG TZ
ENV TZ="$TZ"

# All the entrypoint needs (essential packages, so in every Debian image): bash,
# and setpriv (util-linux) to drop the capabilities podman passes on to node
RUN command -v bash >/dev/null || { echo "ccd core: no bash in ${CCD2_FROM}, the entrypoint needs it" >&2; exit 1; }
RUN command -v setpriv >/dev/null || { echo "ccd core: no setpriv (util-linux) in ${CCD2_FROM}, the entrypoint needs it" >&2; exit 1; }

RUN name="$(getent passwd 1000 | cut -d: -f1)"; \
    if [ -z "$name" ]; then \
        getent group 1000 >/dev/null || groupadd --gid 1000 node; \
        useradd --uid 1000 --gid 1000 --shell /bin/bash --create-home node; \
    elif [ "$name" != node ]; then \
        echo "ccd core: uid 1000 is '$name' in ${CCD2_FROM}, not 'node' (ccd maps the host user to node, uid 1000)" >&2; \
        exit 1; \
    fi; \
    if [ "$(id -g node)" != 1000 ]; then \
        echo "ccd core: user node has gid $(id -g node), not 1000 (ccd maps the host user to node, gid 1000)" >&2; \
        exit 1; \
    fi; \
    mkdir -p /home/node && chown node:node /home/node

ENV LANG=C.UTF-8
ENV DEVCONTAINER=true

# Mount points owned by node: /workspace (parent of the project mount
# /workspace/<dir>), /persistent (volume ccd2-persistent, shared by all
# containers), /commandhistory (per-project history volume)
RUN mkdir -p /workspace /persistent /commandhistory && \
    touch /commandhistory/.bash_history && \
    chown -R node:node /workspace /persistent /commandhistory

# bash keeps its history in the volume (the zsh kit does the same for zsh). Not an
# exported variable: zsh would share the file, in another format. Only uid 1000, so
# a root shell leaves the file alone. bash.bashrc is read by interactive bash only,
# and ~/.bashrc doesn't set HISTFILE. HISTCONTROL: commands starting with a space
# (e.g. holding a secret) and repeated lines are not recorded, also without a ~/.bashrc.
RUN printf '%s\n' '' \
    '# ccd2: history in the per-project volume, without commands starting with a space' \
    'if [ "$EUID" = 1000 ]; then HISTFILE=/commandhistory/.bash_history; HISTCONTROL=ignoreboth; fi' \
    >> /etc/bash.bashrc

COPY --chmod=755 entrypoint.sh /usr/local/bin/ccd2-entrypoint.sh
COPY --chmod=755 ccd2-ca-bundle.sh /usr/local/bin/ccd2-ca-bundle
COPY --chmod=755 ccd2-with-ca.sh /usr/local/bin/ccd2-with-ca
# Start hooks of the kits (*.sh, run by the entrypoint as node, sorted).
# /etc/ccd2/ca is node's: the entrypoint writes the CA bundle there at start,
# without root (no gain for the agent: it runs as node and can set the same
# variables for its own processes anyway).
RUN mkdir -p /etc/ccd2/entrypoint.d /etc/ccd2/ca && \
    chown node:node /etc/ccd2/ca

USER node
# User-local commands of the kits (e.g. uv tools)
RUN mkdir -p /home/node/.local/bin
ENV PATH="/home/node/.local/bin:$PATH"
WORKDIR /workspace

# Replaces the upstream entrypoint (node:* has docker-entrypoint.sh) and so
# also clears the upstream CMD; ccd always passes the command.
ENTRYPOINT ["/usr/local/bin/ccd2-entrypoint.sh"]

# Fingerprint of the source files (computed by ccd), read back by ccd's
# needs_rebuild. Kept last: a new value only changes this metadata, no layers.
# Kit and profile images built on this one set their own.
ARG CCD2_SRC_HASH=
LABEL ccd2.src-hash="${CCD2_SRC_HASH}"
