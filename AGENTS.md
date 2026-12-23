# AGENTS.md

ccd2 (the command is `ccd`) runs AI agents, currently Claude Code, in rootless podman containers on
Linux, macOS and Windows. It calls `podman build` and `podman run` itself: no compose, no docker.

- **Project home**: host directory with `ccd2.conf` and the project `<home>/<dir>`. Only the project
  is mounted (`/workspace/<dir>`), so an agent cannot change its own container settings.
- **Core**: alias for an upstream image (`lib/cores/`). ccd applies the **contract** to it
  (`lib/contract/`: user `node`, entrypoint, mount points; installs no packages).
- **Kit**: reusable tool package (`lib/kits/`), each built as one image on top of
  the previous step.
- **Profile**: a core or a base profile plus kits (`lib/profiles/`).

## Commands

Run what matches your change; these tests need neither podman nor a container.

| Changed | Run |
|---|---|
| `bin/ccd`, `lib/windows/ccd.ps1`, contract, kits, profiles | `bash lib/tests/ccd_test.sh` |
| `lib/macos/easy-install.sh`, `lib/easy-install-common.sh`, `bin/ccd` | `bash lib/tests/macos_easy_install_test.sh` |
| `lib/linux/easy-install.sh`, `lib/easy-install-common.sh`, `bin/ccd` | `bash lib/tests/linux_easy_install_test.sh` |
| `lib/prepare-offline.sh`, `bin/ccd` | `bash lib/tests/prepare_offline_test.sh` |
| `lib/make-dist.sh`, `.gitattributes`, the starters | `bash lib/tests/make-dist_test.sh` |
| `lib/claude/statusline.sh` | `bash lib/tests/statusline_test.sh` |
| Any `*.sh` or `bin/ccd` | `shellcheck -x <script> <its test>` |
| Any `*.md` | `rumdl check .`; it must report no findings |

For anything that runs on a Mac, run its suite a second time with
`TEST_BASH=/usr/local/bin/bash-3.2` (profile `scriptdev`; `make-dist_test.sh` has no such switch).
`shellcheck` misses most of what bash 3.2 lacks. If `bash-3.2` is not there, say that it was not
tested. BSD tools (`sed`, `date`, `stat`, `readlink`) differ too: only a Mac shows that.

`ccd_test.sh` also runs `lib/tests/ccd_ps1_test.ps1` if `pwsh` is installed. The rest of the Windows
scripts can only be checked on Windows: say so instead of calling such a change tested. A changed
Dockerfile is only proven by `ccd build <profile>`. If `podman` is there (profile `ccd2dev`), run
`bin/ccd build <profile>` yourself; else say that it was not built. It needs an open firewall, and
shows only how ccd works on Linux.

## Rules for Code

- **bash 3.2** (macOS) for every script that runs on the host: no namerefs, `mapfile`, `${x,,}` or
  associative arrays. The header of `bin/ccd` has the conventions, e.g. `local x; x=$(f)`, never
  `local x=$(f)`, which hides a failure. Scripts are small functions with a guarded `main`.
- **`lib/windows/*.ps1`**: Windows PowerShell 5.1, no modules, no `Add-Type`, ASCII only, no CR. An
  option, key or feature `ccd.ps1` lacks is refused with a message, never ignored.
- **Pairs**: change both or neither.
  - `bin/ccd` and `lib/windows/ccd.ps1`: names, config keys, features, fingerprints (`step_hash`)
  - `lib/prepare-offline.sh` and `lib/windows/prepare-offline.ps1`: cache layout, what is trusted
  - `lib/easy-install-common.sh` (macOS, Linux) and `lib/windows/easy-install.ps1`: site packages,
    rules for `site/`
- **Fingerprinted directories**: `lib/contract/`, `lib/cores/`, `lib/kits/`, `lib/profiles/`. Any
  change there, even in a comment, gives new image tags for that step and all after it; one in
  `lib/contract/` rebuilds everything. Never put a file there that images do not need.
- **Kits**: read [A New Kit](docs/customising.md#a-new-kit) before writing or changing one. Tools
  and agents go into kits, never into the contract.
- **No fallbacks**: an unknown key or a missing capability stops ccd with a message.
- **Names**: only the command is `ccd`. Everything else (config, variables, images, volumes, labels,
  paths in images) is `ccd2` / `CCD2_`. Renaming a volume or cache directory loses users' data.
- **`bin/`** goes on the user's PATH. Never put a `ccd.ps1` there: PowerShell would run it instead
  of `ccd.cmd`, without its `-ExecutionPolicy Bypass`.
- **Top level**: only what users need to get started; everything else goes into `lib/`.
- **Site values** (gateway URLs, internal hosts) never go into tracked files. They live in the
  git-ignored `site/`; examples are in `site.examples/`.
- **podman machine**: start a stopped one, but never stop, restart or resize a running one. That
  ends the containers of every other session.
- **podman by hand** on ccd's volumes needs `--userns=keep-id:uid=1000,gid=1000`, else file owners
  do not match.
- **`HISTFILE`** is set per shell, never exported or passed with `-e`: bash and zsh formats differ.
- **API token**: passed to podman by name only (`-e ANTHROPIC_AUTH_TOKEN`), never to builds or
  `ccd fetch`.

## Where to Look

| Topic | Read |
|---|---|
| What each file is for, tests, packaging, versions and releases | [docs/maintainer/development.md](docs/maintainer/development.md) |
| Writing documentation: readers, language, what goes where, walkthroughs | [docs/maintainer/writing.md](docs/maintainer/writing.md) |
| Cores, kits, profiles: keys, features, capabilities, rebuilds | [docs/customising.md](docs/customising.md) |
| The idea, what is protected and what is not, where data goes | [docs/how-it-works.md](docs/how-it-works.md) |
| Options, `ccd2.conf`, choosing a firewall, mounts, caches | [docs/guide.md](docs/guide.md) |
| Site packages, all `site.conf` keys | [docs/admin/site-package.md](docs/admin/site-package.md) |
| LLM gateway, API token, proxy, CA certificates, offline preparation | [docs/admin/company-network.md](docs/admin/company-network.md) |
| Writing firewall profiles | [docs/admin/firewall-profiles.md](docs/admin/firewall-profiles.md) |
| A whole job from the user's side, with real output | [docs/walkthroughs/web-game.md](docs/walkthroughs/web-game.md) (writing code), [docs/walkthroughs/chess-club.md](docs/walkthroughs/chess-club.md) (web application, server, skills), [docs/walkthroughs/old-code.md](docs/walkthroughs/old-code.md) (reading it) |
| Windows; macOS; Linux | [docs/windows.md](docs/windows.md); [docs/macos.md](docs/macos.md); [docs/linux.md](docs/linux.md) |
| Why it is built this way, and what was rejected | [docs/architecture/overview.md](docs/architecture/overview.md) (list of the ADRs) |

Read the ADR of an area before changing its design. Anthropic's own container setup, for comparison:
<https://github.com/anthropics/claude-code/tree/main/.devcontainer>.

## Documentation Rules

**Before you write or change any `*.md`, `README.md` included, read
[docs/maintainer/writing.md](docs/maintainer/writing.md)**: readers, language, what goes where,
walkthroughs, names that must stay. These rules also apply when you only change code:

- Docs, ADRs and comments describe the current state, not how it came about. When a decision
  changes, edit or delete its ADR in place (no amendment or superseded sections) and update
  `docs/architecture/overview.md`. ADR numbers are never reused.
- Never reference ADRs in a fingerprinted directory: changing or removing an ADR would then rebuild
  images. Give the reason in the comment itself. Everything else may reference ADRs.
- What is protected and what is not is listed in `docs/how-it-works.md`: update it when a mount, a
  shared volume or a firewall default changes.
- A new option or key goes into `usage_all` and `docs/guide.md` (a key of `site.conf`: into
  `docs/admin/site-package.md`), and into `usage` and `README.md` only if most users need it. A
  profile's `description=` says what the profile is for.
- Commits: `feat: ...`, `fix: ...`, `docs: ...`; `feat!: ...` for a breaking change, with the
  upgrade steps in the body (there is no history file).
  [Releases](docs/maintainer/development.md#releases) says what counts as breaking.
