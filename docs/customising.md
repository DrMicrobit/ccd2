# Customising ccd

How the containers are put together, and how to change them or add your own kits and profiles.
For running projects see the [README](../README.md) and the [guide](guide.md).

- [Cores, Kits and Profiles](#cores-kits-and-profiles), [Keys](#keys), [Features](#features),
  [Images](#images), [Capabilities](#capabilities)
- [A New Kit](#a-new-kit), [A New Profile or Core](#a-new-profile-or-core)
- [Automatic Rebuilds](#automatic-rebuilds)
- [Build Arguments](#build-arguments)

## Cores, Kits and Profiles

A container setup has three parts (see
[ADR 0010](adr/0010_cores-kits-profiles.md)):

- a **core**, `lib/cores/<name>/core.conf`: an alias for an upstream image (`from=`). ccd
  applies the **contract** in `lib/contract/` to it: user `node` 1000, the
  entrypoint that runs the kits' start hooks, mount points, bash history, the
  [extra CA certificates](guide.md#extra-ca-certificates) bundle. The contract only
  makes an image runnable by ccd and installs no packages; tools and agents go into kits.
- **kits**, `lib/kits/<name>/` (`kit.conf` and a `Dockerfile`): reusable tool packages.
- a **profile**, `lib/profiles/<name>/profile.conf`: a core (`core=`) or another profile
  (`base=`, inheriting its core and kits), the kits to append (`kits=`), run options, and
  optionally a `Dockerfile` of its own, applied after all kits.

`ccd profiles --details` lists all three, with what each profile is made of.

| Core | Image | Contents |
|------|-------|----------|
| `core-slim` | `debian:trixie-slim` | bash; no docs or man pages, no curl or CA certificates |
| `core-dev` | `node:24-trixie` | buildpack-deps (compilers, common `-dev` libraries, git, curl, wget, CA certificates, ssh, procps, docs, man pages) and Node.js 24 |

| Kit | Contents | Features |
|-----|----------|----------|
| `agent-essentials` | shellcheck, jq, procps, `en_US.UTF-8` locale, nano as `EDITOR`, tmux | |
| `git` | git, less, git-delta, gh | |
| `zsh` | zsh with oh-my-zsh, powerlevel10k, fzf; prompt and window title show `ccd2-<name>` | |
| `uvpython` | uv, Python 3.13 (uv-managed), ruff, mypy, pyright, pre-commit | `uv`, `venv` |
| `markdown` | rumdl (Markdown linter and formatter), pinned by version and sha256 | |
| `firewall` | nftables firewall profiles; `init-firewall.sh` is its no-argument sudo helper, see [Firewall (Optional)](guide.md#firewall-optional) | `firewall` |
| `claude` | Claude Code, see [Updating Claude Code](guide.md#updating-claude-code): start hook (also installs from an offline tarball), host-user `.claude` symlink, curl, procps (only if missing); `ccy` alias (bash, zsh), named in the banner | `claude` |
| `playwright` | Chromium system libraries; `fetch=` for `ccd fetch playwright`, which installs the browsers; start hook and `ccd2-playwright-check` report a missing one, see [Headless Browser](guide.md#headless-browser-playwright); needs Node.js (`core-dev`) | `playwright` |
| `media` | ffmpeg | |
| `web` | pnpm, TypeScript with typescript-language-server (for Claude Code's TypeScript plugin), sqlite3, jq (only if missing), `ccd2-web-init` (copies an example project setup); volume `ccd2-node-cache`, see [Web Development](guide.md#web-development); needs Node.js (`core-dev`) | |
| `powershell` | PowerShell 7 (`pwsh`) with the modules Pester and PSScriptAnalyzer; files pinned in `downloads.conf`, taken from the [offline cache](admin/company-network.md#offline-preparation) if there | |
| `bash32` | bash 3.2 as `bash-3.2`, to test scripts for macOS; built from Apple's source, pinned by commit | |
| `podman` | rootless podman inside the container; volume `ccd2-<name>-podman`, start hook that allows one container per project, see [Podman Inside the Container](guide.md#podman-inside-the-container) | `podman` |

| Profile | Made of | Command |
|---------|---------|---------|
| `minimal` | `core-slim`, no kits (so no Claude Code, git, curl, less, ps or editor) | `bash` |
| `claude-minimal` (default) | `core-slim` + agent-essentials, git, markdown, firewall, claude | `claude --dangerously-skip-permissions` |
| `python` | `core-dev` + agent-essentials, git, zsh, uvpython, markdown, firewall, claude | `zsh` |
| `psdev` | `core-dev` + agent-essentials, git, zsh, powershell, markdown, firewall, claude; needs Debian and GitHub while building ([ccd on Windows](windows.md)) | `zsh` |
| `scriptdev` | `psdev` + bash32 | `zsh` |
| `ccd2dev` | `scriptdev` + podman | `zsh` |
| `bach-current` | `python` + playwright, media, then its Dockerfile (vim, man-db, gnupg2, sqlite3, xsltproc) | `zsh` |
| `web` | `core-dev` + agent-essentials, git, zsh, markdown, web, playwright, firewall, claude | `zsh` |

### Keys

Same syntax as [`ccd2.conf`](guide.md#ccd2conf); unknown keys are errors.

| File | Key | Meaning |
|------|-----|---------|
| `core.conf` | `from=docker.io/library/debian:trixie-slim` | Upstream image: fully qualified, with tag or digest. A core has no Dockerfile |
| `core.conf`, `profile.conf` | `cmd=/bin/zsh` | Container command (whitespace-split); the profile's wins |
| all | `description=...` | Shown by `ccd profiles`: for a profile, what it is for |
| `profile.conf` | `core=core-dev` | The core the profile starts at; excludes `base=` |
| `profile.conf` | `base=python` | Parent profile: its core and kits come first; excludes `core=` |
| `profile.conf` | `kits=agent-essentials git` | Kits, built in this order after those of the parent; each kit at most once per chain |
| `kit.conf` | `requires=uv` | Capabilities that kits *before* this one must provide (a kit provides its name and its features); checked before any build |
| `kit.conf`, `profile.conf` | `features=uv venv playwright firewall claude` | Run options ccd adds (below), appended in build order |
| `profile.conf` | `requires=zsh` | Capabilities the final image must have (checked against its labels) |
| `kit.conf`, `profile.conf` | `banner=Tool: run x` | One line `<label>: <text>` in the startup banner of both launchers, in build order; the label (at most 17 characters) lines up with the banner's own labels |
| `kit.conf`, `profile.conf` | `memory=4g` | Memory the container should have, `<n>g` or `<n>m`; the highest in the chain counts. See [Memory](#memory) |
| `kit.conf`, `profile.conf` | `volume=...`, `env=...` | As in `ccd2.conf` |
| `kit.conf` | `fetch=/usr/local/bin/ccd2-x-fetch` | Absolute path of the command `ccd fetch <kit>` runs, see [Downloads past the firewall](#a-new-kit) |

### Features

| Feature | What `ccd` adds |
|---------|-----------------|
| `uv` | Host uv cache at `/home/node/.cache/uv`, `UV_LINK_MODE=symlink`, see [Caches](guide.md#caches) |
| `venv` | Volume `ccd2-<name>-venv` at `/workspace/<dir>/.venv` (given to `node` at start by a hook of the uvpython kit) |
| `playwright` | Volume `ccd2-playwright` at `/ms-playwright` |
| `firewall` | Capabilities `NET_ADMIN`, `NET_RAW` for root's `init-firewall.sh`; the contract drops them for `node`, so an agent cannot alter rules |
| `podman` | `--security-opt unmask=ALL` and `--device /dev/net/tun`, which podman inside the container needs |
| `claude` | Host `~/.claude` (must exist) at `/home/node/.claude`, `CLAUDE_CONFIG_DIR`, volumes `ccd2-claude-install` and `ccd2-claude-state` |

### Images

Every step (the core, each kit, a profile's own Dockerfile) is one image, built
`FROM` the previous one: `localhost/ccd2-core-<name>:<fingerprint>`,
`localhost/ccd2-kit-<name>:<fingerprint>`, `localhost/ccd2-profile-<name>:<fingerprint>`.
The fingerprint is chained (see [Automatic Rebuilds](#automatic-rebuilds)), so profiles
that start the same way share those images: `bach-current` reuses all of `python`'s. The
last image is also tagged `localhost/ccd2-profile-<profile>:latest`.

### Capabilities

ccd labels each kit image with `ccd2.provides.<kit>`, `ccd2.provides.<feature>`
for each of its features, and `ccd2.kits=<kits so far>`; labels are inherited by later images.
Before starting the container, `ccd` checks that the image has `ccd2.provides.<f>` for every
feature `<f>` (from the kits, profiles or `ccd2.conf`) and `ccd2.provides.<c>` for every
`requires=<c>`, and stops with the list of what is missing otherwise. E.g. `features=uv` in
the `ccd2.conf` of a `claude-minimal` project is refused. It also refuses an image that does
not end as user `node` in `/workspace`.

### Memory

A kit or profile whose tools need much memory says so with `memory=` (e.g. `memory=4g`).
Before starting the container, both launchers compare the highest `memory=` of the profile
chain with the memory podman has (`podman info`: the podman machine's on macOS and Windows, the
host's on Linux) and warn if podman has less, with 10% slack. They still start the container. A
profile cannot size the podman machine: all containers share it, and it can only be resized
while stopped, which stops every running container:

```bash
podman machine stop && podman machine set --memory 4096 && podman machine start
```

`ccd profiles --details` shows `memory=` per kit and profile. `ccd2.conf` has no `memory=`.

## A New Kit

A kit is `lib/kits/<name>/kit.conf` and a `Dockerfile`:

- start with `ARG CCD2_BASE_IMAGE`, `FROM ${CCD2_BASE_IMAGE}`, `USER root`; end with
  `USER node`, `WORKDIR /workspace` and the `CCD2_SRC_HASH` lines (copy them from any kit);
- install every apt package the kit uses, even ones another kit installs, so kit order hides
  no dependencies;
- pin downloads by `ARG` and fetch them for `$(dpkg --print-architecture)`; or, so the kit
  also builds where the build has no network, list them in a `downloads.conf` (below);
- run HTTPS downloads through `ccd2-with-ca` (from the contract, so in every image):
  `RUN ccd2-with-ca curl -fsSLO https://...`, or `ccd2-with-ca sh -c '...'` for several
  commands. Behind a TLS-inspecting proxy it makes them trust the
  [extra CA certificates](admin/company-network.md#extra-ca-certificates) the launcher mounts
  into the build; elsewhere it just runs the command. Save a script before running it (`curl -o`,
  then `sh`): `curl ... | sh` hides a failed download;
- check in the `RUN` what you rely on (`x --version`, `test -f`), so a kit that does not work
  on a core fails to build instead of degrading silently (kits do not declare which cores they
  support; `ccd build --all` tries them all);
- start-time actions go into `/etc/ccd2/entrypoint.d/*.sh` (run by the entrypoint as `node`
  without launcher-added capabilities for any command); name a setup that must prevent the command
  when it fails `*.required.sh` (as the firewall kit does). Interactive zsh setup goes into
  `/etc/ccd2/zshrc.d/*.zsh`;
- no heredocs (buildah < 1.33), fully qualified image names, no `ccd2.provides` labels (ccd
  sets them).

**Downloads from the offline cache.** A kit can list its downloads in
`lib/kits/<name>/downloads.conf`, one per line: `download=<name> <arch> <file> <sha256> <url>`
(`arch` as `dpkg --print-architecture`, or `all`). `prepare-offline`
([Offline Preparation](admin/company-network.md#offline-preparation)) puts them into
`kits/<name>/` of the cache root, and `ccd` mounts that directory into the kit's build at
`/opt/ccd2/cache/kits/<name>` (read-only, only if it exists). The kit takes each file from there,
else downloads it, and checks its sha256 either way: see `lib/kits/powershell/install.sh`. The list
is part of the fingerprint, so new pins rebuild the kit; the cache is not.

**Downloads past the firewall.** What a container downloads at run time but a firewall profile
cannot allow (hosts behind CDNs whose addresses change, such as Playwright's browsers) goes into
a command of the kit, named by `fetch=` in `kit.conf`. `ccd fetch <kit> [<args>...]` runs it on
the host user's request in a throwaway container without firewall, project or agent (see
[Commands](guide.md#commands-and-options)): with `--entrypoint`, so no start hook runs, as `node`,
with the arguments after `<kit>`. It gets the shared volumes of the kit's features and its
`volume=` lines without `{project}`, the site's and the kit's `env=`, and the extra CA directory
at `/opt/ccd2/cache/ca`, so run its downloads through `ccd2-with-ca`. It should check its
arguments, write only into those volumes and be safe to run again. Example:
`lib/kits/playwright/ccd2-playwright-fetch`.

## A New Profile or Core

A profile is `lib/profiles/<name>/profile.conf` with `core=` or `base=` and `kits=`; a
`Dockerfile` only for one-off steps (same rules as a kit). A core is
`lib/cores/<name>/core.conf` with `from=` (a Debian-based image whose uid 1000, if any, is `node`).

## Automatic Rebuilds

The `ccd` script automatically detects when an image needs rebuilding. For each step
(e.g. `core-dev`, the kits `agent-essentials` … `media`, then `bach-current`'s Dockerfile)
it computes a checksum (`cksum`) of every file in the step's directory (`lib/cores/<name>/`,
`lib/kits/<name>/` or `lib/profiles/<name>/`; names and content; dotfiles such as `.DS_Store`
skipped; for a core also every file in `lib/contract/`) plus the previous step's checksum. The
checksum is the image tag, and a step is built if no image with its tag exists. So a change
in `lib/contract/` rebuilds both cores and everything built on them, and a change in a kit
rebuilds that kit and every step after it.

Only content counts (not modification times), so this works the same on Linux,
macOS and Windows. Both launchers refuse a step file with a CR (Windows line endings, e.g.
after `git config core.autocrlf true`): it breaks shell scripts in the image and changes the
tags. A change that leaves the layers as they are (e.g. a comment in a
`kit.conf`) is built once, from cache, in a few seconds. Changes to `ccd`
itself or to `ccd2.conf` (run options) need no rebuild.

Builds are quiet: one line per image
(`Building image localhost/ccd2-kit-uvpython:1234567890 ... done (34s)`), the `podman build` output
goes to a log file in `$TMPDIR` (default `/tmp`). If a build fails, ccd shows the last 40 lines and
the path of the log, which it keeps. Use `--verbose` (or `CCD2_VERBOSE=1`) to see the full build
output as it runs. After building, ccd prepares the profile's image for your user, once per image
(`Preparing image ... done (2m 41s)`, see [User Mapping](guide.md#user-mapping)), so the first start
isn't silent for minutes.

```bash
ccd --rebuild ~/projects/myapp    # Force a full rebuild without cache
ccd build --all                   # Build every profile, e.g. to check a new kit
ccd prune --dry-run               # List images no current profile uses (without --dry-run: remove)
podman images --filter 'reference=localhost/ccd2-*' --format "{{.Repository}}  {{.CreatedAt}}"  # Image ages
```

## Build Arguments

| Argument | Default | Description |
|----------|---------|-------------|
| `PYTHON_VERSION` | `3.13` | Python version to install via uv (`lib/kits/uvpython`) |
| `UV_VERSION` | `0.13.10` | uv release version (`lib/kits/uvpython`) |
| `GIT_DELTA_VERSION` | `0.22.0` | git-delta release version (`lib/kits/git`) |
| `RUMDL_VERSION` | `0.4.2` | rumdl release version (`lib/kits/markdown`); change `RUMDL_SHA256_AMD64` and `RUMDL_SHA256_ARM64` with it (the `.sha256` files of the release) |
| `BASH32_COMMIT` | `51bf3fc6…` | Commit of Apple's bash repository, here its tag `bash-144` with bash 3.2.57 (`lib/kits/bash32`) |
| `ZSH_IN_DOCKER_VERSION` | `1.2.1` | zsh-in-docker installer version (`lib/kits/zsh`) |
| `PLAYWRIGHT_VERSION` | `1.64.1` | Playwright version whose `install-deps chromium` provides the browser system libraries (`lib/kits/playwright`). The browsers do not depend on it: `ccd fetch playwright` gets the newest stable version, or the one you name |
| `PNPM_VERSION` | `12.29.0` | pnpm version (`lib/kits/web`) |
| `TYPESCRIPT_VERSION` | `6.0.3` | Global TypeScript for typescript-language-server, which needs TypeScript's `tsserver` (6.x; TypeScript 7 has none) (`lib/kits/web`) |
| `TYPESCRIPT_LANGUAGE_SERVER_VERSION` | `6.1.0` | typescript-language-server version (`lib/kits/web`) |

The powershell kit pins PowerShell (7.6 LTS), Pester and PSScriptAnalyzer in
`lib/kits/powershell/downloads.conf` instead (file, sha256 and URL change together).

Change them as `ARG` defaults in the kit's `Dockerfile`; `ccd` only passes `CCD2_FROM` and `TZ`
(to cores), `CCD2_BASE_IMAGE` (to kits and profile Dockerfiles), `HOST_USER` (to kits with
`features=claude`) and `CCD2_SRC_HASH`. Node.js comes with the `core-dev` image: change `from=` in
`lib/cores/core-dev/core.conf` for another version.

E.g. for a different Python version, change the `PYTHON_VERSION` default in
`lib/kits/uvpython/Dockerfile`. `ccd` sees the changed content and rebuilds automatically.
