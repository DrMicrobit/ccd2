---
keywords: core, kit, profile, contract, capability
status: accepted
---

# Cores, kits and profiles: a composable container setup

Different uses need different containers: a small one that only runs an agent, a development one
with compilers and docs. A setup is composed of:

- a **core**, `lib/cores/<name>/core.conf`: an alias for an upstream image (`from=`);
- **kits**, `lib/kits/<name>/` (`kit.conf`, `Dockerfile`): reusable tool packages;
- a **profile**, `lib/profiles/<name>/profile.conf`: picks a core (`core=`) or another profile
  (`base=`), appends kits (`kits=`), sets run options, and may have a Dockerfile of its own that is
  applied last.

ccd applies the **contract** (`lib/contract/`) to every core. It makes an image runnable by ccd and
nothing more; it is not something you choose. Tools and agents go into kits.

All four live in `lib/` of the ccd2 directory, not at its top: a new user who opens a checkout or
zip should see only what gets `ccd` running (`bin/` with the command, `README.md`, `docs/`,
`site.examples/`). A fingerprint hashes a step directory's name and the paths inside it, never where
it lies, so the place of `lib/` does not change any image tag.

Rejected names: "adapter" and "shim" for the contract; "module", "layer" (clashes with image layers)
and "feature" (taken by run options) for kits.

## Cores and contract

**Several cores, one contract** (chosen): `core-slim` (`debian:trixie-slim`) and `core-dev`
(`node:24-trixie`: buildpack-deps, docs and man pages, Node 24). One base cannot fit all uses.
Rejected:

- one core on full `debian:trixie`: no dev tools, and small profiles get bigger;
- a slim core that re-includes paths per profile: every profile has to rediscover which files
  Debian's slim images drop (`/usr/share/doc`, man pages);
- a Dockerfile per core, or self-contained Dockerfiles: copies of the contract drift apart;
- one multi-stage Dockerfile with `--target`: new profiles would edit the shared file.

**A core is configuration only** (chosen): `from=`, fully qualified and pinned (tag or digest), no
Dockerfile. Extra steps go into a kit.

**The contract provides**: user `node` 1000:1000 (kept if the image has it; any other uid-1000 user
is refused) for `--userns=keep-id` (0006), the entrypoint, mount points owned by `node`, bash
history. It installs no packages, so both cores build without network; the entrypoint needs only
`bash`. It expects a Debian-based image.

**The contract is checked**: every Dockerfile in the chain must end with `USER node` and
`WORKDIR /workspace`. Before `podman run`, ccd refuses an image whose user or working directory
differs.

**Drop-in directories** (chosen): the entrypoint runs `/etc/ccd2/entrypoint.d/*.sh` as `node` for
any command; a failing hook only warns. The zsh kit sources `/etc/ccd2/zshrc.d/*.zsh`. Start-time
actions such as the `.venv` chown are hooks, so they also run with `cmd=claude` or bash. Rejected:
kits appending to each other's files (depends on order); start-time actions in shell rc files.

**Each shell sets its own `HISTFILE`, not exported** (chosen): bash in `/etc/bash.bashrc` (contract,
so it works without kits; only uid 1000), zsh in the zsh kit's drop-in. An `env=HISTFILE=...` is
overridden in interactive shells. zsh writes after each command without live sharing between
parallel sessions (`inc_append_history`, no `share_history`); bash writes on exit, its default.
Rejected: `HISTFILE` as a container variable (bash and zsh would write different formats to one
file); symlinks in `/home/node` (a shell may replace its history file by rename);
`PROMPT_COMMAND='history -a'`.

## Building

**One image per step, chained** (chosen): the core, then for every profile of the `base=` chain,
root first, its kits in order and its own Dockerfile. Each step is one `podman build`
`FROM ${CCD2_BASE_IMAGE}`, the previous step's image. Images are
`localhost/ccd2-{core,kit,profile}-<name>:<fingerprint>`. The fingerprint is chained, so it
identifies the whole prefix: a change rebuilds everything after it, and profiles with the same start
share images, as do all projects. The last image is also tagged
`localhost/ccd2-profile-<profile>:latest` for people; ccd runs the fingerprinted reference.
Rejected:

- one generated Dockerfile per profile: ccd writes Dockerfiles, the build context becomes the whole
  repo, failures are harder to attribute to a kit;
- install scripts plus metadata (devcontainer features): the scripts lose `ENV` and `LABEL`, which
  ccd would have to rebuild;
- tool managers (mise, aqua, Nix): no answer for apt libraries (Playwright), and a second ecosystem.

**A step is built if no image with its tag exists** (chosen): the tag is the fingerprint. Rejected:
comparing a label set from a build arg (`LABEL ccd2.src-hash="${CCD2_SRC_HASH}"`): podman's layer
cache compares `LABEL` by its unexpanded text and `ARG` by name, so after a change that leaves the
layers as they are (a comment in `kit.conf`) the new tag is put on the image with the old label, and
every start builds again. The Dockerfiles still set that label; nothing reads it. Labels that ccd
needs are passed as `--label`, whose literal values the cache does compare.

**Profiles only append kits** (chosen): reordering would change every later fingerprint and defeat
image sharing.

**Strict, explicit order** (chosen): a kit's `requires=` names capabilities that kits earlier in the
chain must provide (a kit provides its name and its features). Checked before anything is built. A
kit listed twice in a chain is an error. No automatic sorting, no fallbacks.

**Kits don't declare supported cores** (chosen): the build succeeds or fails. To make "fails"
reliable, kits check in their `RUN` what they rely on (`test -f`, `x --version`).

**Kits are self-sufficient** (chosen): each installs all apt packages it uses, even ones another kit
installs, so kit order hides no dependencies. The cost is one `apt-get update` per such kit.

**`ccd build` and `ccd prune`** (chosen): `ccd build` builds without a project home or `~/.claude`,
which is how an author finds out whether a combination works. `ccd prune` removes `localhost/ccd2-*`
images of no current profile, as fingerprinted tags would otherwise pile up.

**`ccd2.conf` has no `kits=`**: homes pick a profile. A home that needs more gets a small profile of
its own; kits per home would mean images per home.

## Run options and capabilities

**Named features plus generic volume/env** (chosen): a feature (`uv`, `venv`, `playwright`,
`firewall`, `claude`) keeps host-side logic in ccd, e.g. resolving the uv cache or adding
capabilities. Run options belong to kits (`kit.conf`: `features env volume`). `memory=` (kit,
profile; the highest in the chain counts) only makes ccd warn before start when podman has less
memory: the podman machine is shared by all containers and can only be resized while stopped, so ccd
does not resize it. `banner=` (kit, profile) only adds a line to the startup banner, e.g. the claude
kit's hint at its `ccy` alias. `cmd=` is only for cores, profiles and `ccd2.conf`: among several
kits, the last one would silently win. `fetch=` (kit only) names a command of the kit's image that
`ccd fetch <kit>` runs in a throwaway container without firewall (0015).

**Capabilities are image labels, checked strictly** (chosen): ccd labels every kit image
`ccd2.provides.<kit>`, `ccd2.provides.<feature>` per feature of the kit, and `ccd2.kits`; labels
inherit through `FROM`. A kit's Dockerfile sets no such labels; a profile's own Dockerfile may.
Before `podman run`, every feature and every `requires=` entry of the profile chain must have its
label, including features from `ccd2.conf`; all missing ones are listed. So a setup fails at start,
not halfway through a session. Rejected:

- probing the image (`command -v zsh`): always truthful, but a container start on every run;
- soft preferences ("zsh if possible, else bash"): need a probe and more code paths.

## Offline readiness (prepared, not solved)

Company laptops may block download sites.

- An upstream image loaded with `podman load` satisfies `from=` without a pull (podman's default
  pull policy is "missing").
- Build-time downloads of binaries are pinned by `ARG`s, so they can later point at local files or a
  mirror. Kits with apt packages need network at build time.
- Run-time downloads, candidates for a "bake in" option: Claude Code (0003), Playwright browsers
  (0005), gitstatusd (powerlevel10k, every start, as the home directory is not a volume).

## Consequences

- `minimal` (no kits) has no curl, CA certificates, git, less or ps on `core-slim`.
- Images with another uid-1000 user, or of other distributions, need a contract change first.
