# ccd guide

Reference for running projects with `ccd`. To get started see the [README](../README.md); to
change what is in the containers see [Customising](customising.md). To prepare ccd2 for a company or
team see [Site Packages](admin/site-package.md). `ccd --help-all` prints all options, `ccd2.conf`
keys and environment variables.

- [Project Homes](#project-homes), [`ccd2.conf`](#ccd2conf), [Site Settings](#site-settings),
  [API Token](#api-token)
- [What's Included](#whats-included)
- [Commands and Options](#commands-and-options), [Names](#names)
- [Updating Claude Code](#updating-claude-code)
- [Headless Browser (Playwright)](#headless-browser-playwright)
- [Web Development](#web-development)
- [Firewall (Optional)](#firewall-optional)
- [Podman Inside the Container](#podman-inside-the-container)
- [Mounts and Volumes](#mounts-and-volumes): [Shell History](#shell-history), [Caches](#caches),
  [Extra CA Certificates](#extra-ca-certificates), [User Mapping](#user-mapping),
  [Persistent Storage](#persistent-storage-persistent)
- [Troubleshooting](#troubleshooting)

## Project Homes

`ccd` takes a *project home*, a host directory holding:

```text
~/projects/myapp/          <- ccd ~/projects/myapp   (never mounted)
  ccd2.conf                 <- settings: profile, ports, refs, ...
  myapp/                   <- the project itself, mounted at /workspace/myapp
```

The project directory has the home's own name, used literally (`My App/My App` is mounted
at `/workspace/My App`); a name with `:` is refused. Only it is visible in the container
(a home may hold other files and directories, e.g. notes; they are not mounted),
so an agent in it cannot change the container settings (extra mounts, profile) for the next
start. `ccd ~/projects/myapp/myapp` works too. A directory without `ccd2.conf` is refused.
Renaming a home means renaming its project directory as well.

To give the project directory another name than the home, set `dir=` in `ccd2.conf`, or let
`ccd init --dir` write it. With `ccd init --dir foo ~/projects/100_foo`, the project is in
`~/projects/100_foo/foo`, mounted at `/workspace/foo`, and its volumes are named `ccd2-foo-*`.
Setting `dir=` in an existing home therefore starts with new volumes; `name=` with the old name
keeps the old ones.

Each project has its own container path, so Claude Code keeps separate sessions and
auto-memory per project (`~/.claude/projects/-workspace-myapp`). The container sets
`CCD2_PROJECT_DIR` to that path (`/workspace/myapp`) and `CCD2_PROFILE` to the profile it was
started with.

`ccd init [--profile <name>] [--dir <name>] <dir>` creates a home: `<dir>` may be missing or
hold only its project directory. Anything else is refused, because `<dir>` may itself be a project
(which often has a package directory of its own name). `--dir` names the project directory
explicitly, so with it `<dir>` may hold other entries: `ccd init --dir myapp ~/projects/myapp`.

To convert an existing project directory and keep its volume names (shell history, `.venv`), give
the home the old directory's name:

```bash
mv ~/projects/myapp ~/projects/myapp.tmp && mkdir ~/projects/myapp
mv ~/projects/myapp.tmp ~/projects/myapp/myapp && ccd init ~/projects/myapp
```

### `ccd2.conf`

`key=value` lines; lines starting with `#` are comments (no comments after a value);
whitespace around key and value is ignored, as are Windows line endings and a UTF-8 byte order
mark. Relative paths are relative to the home,
`~/` to your home directory. Command-line flags win over the file.

| Key | Meaning |
|-----|---------|
| `profile=python` | Profile to use. `--profile` writes it here, so the next `ccd` uses it again |
| `features=playwright` | Features added to the profile's (see [Features](customising.md#features)) |
| `cmd=claude` | Container command instead of the profile's, with arguments if needed (split at whitespace, no quoting); see [Skipping Permission Prompts](../README.md#skipping-permission-prompts) for an example |
| `env=KEY=value` | Extra environment variable, repeatable |
| `dir=foo` | Name of the project directory in the home and of its mount `/workspace/<dir>` (default: the home directory's name); a plain name without `/` or `:` |
| `name=myapp` | Project name for container/volume names (default: `dir=`, else the home directory's name) |
| `ports=8000[-8100][:lan]` | Like `--ports`, which wins over it |
| `firewall=home` | Firewall profile applied at start; wins over the site default, `--firewall` wins over it. `off`: the network is open, even if the site names a profile. Needs the `firewall` kit, see [Firewall](#firewall-optional) |
| `firewall-allow=host[:port]` | Extra TCP target added to the selected firewall profile, repeatable; port 443 if omitted. If no profile is selected, `ccd` stops with an error |
| `mount=../shared-lib[:rw]` | Like `--mount`, repeatable; `--mount` adds more, see [Other Host Directories](#other-host-directories) |
| `volume={project}-data:/data` | Extra named volume (`{project}` = `ccd2-<name>`), repeatable |

Profile choice: `--profile`, else `profile=` in `ccd2.conf` (`ccd init` always writes it), else your
default: the first name in `profiles=` of the [site settings](#site-settings), else
`claude-minimal`.

### Site Settings

Settings for all your projects are in `site/site.conf`, in the ccd2 directory. The easy install
creates `site/`. Without it, copy an example:

```bash
cp -r site.examples/home site
```

The file has the format of `ccd2.conf`. What a project sets in its `ccd2.conf` wins. On a private
computer, these keys are useful:

| Key | Meaning |
|-----|---------|
| `firewall=<name>` | Default [firewall](#firewall-optional) profile |
| `firewall-allow=host[:port]` | One more address that all projects may reach, repeatable |
| `profiles=NAME ...` | The first one is your default profile. The easy install builds all of them |
| `env=KEY=value` | Environment variable for every container, repeatable |

Did your company or team give you ccd2? Then `site/` has their settings. Change your projects'
`ccd2.conf` instead, so that updates of `site/` keep working.

All keys, and how to prepare settings for others: [Site Packages](admin/site-package.md).

### API Token

You need this only if you use Claude Code through the LLM gateway of your company. `ccd` then asks
for your API token at every start, with hidden input. To enter it only once per terminal:

```bash
read -rs ANTHROPIC_AUTH_TOKEN && export ANTHROPIC_AUTH_TOKEN
```

On Windows, the command is [another one](windows.md#api-token). Your site may use a variable with
another name (`token-env=`).

The token is neither on a command line nor on disk. If the gateway rejects it, `ccd` stops at once.
To skip this check, use `--no-key-check` or `CCD2_SKIP_KEY_CHECK=1`.

The details: [LLM Gateway and API Token](admin/company-network.md#llm-gateway-and-api-token).

## What's Included

Every profile but `minimal` has **Claude Code** (claude kit): Anthropic's CLI, installed once
into a shared named volume (not into the image, see [Updating Claude Code](#updating-claude-code)),
**shellcheck**, **jq**, **procps** and **tmux** (agent-essentials), **git**, **less**,
**git-delta** and **gh** (git), the Markdown linter **rumdl** (markdown) and the
[firewall](#firewall-optional) script (firewall).

The default, `claude-minimal` (on `core-slim`, a small Debian 13), has just that and starts Claude
Code instead of a shell, [without permission prompts](../README.md#skipping-permission-prompts). It
has no Python, Node.js or compilers, and nothing can be installed into a running container with
`apt`. MCP servers and hooks from your `~/.claude` that need `npx`, Node.js or Python fail there:
use `python` or `web` for them.

The `python` profile (on `core-dev`, Debian 13) comes with:

- **Python 3.13** - managed by uv (prebuilt binaries)
- **uv** - Fast Python package manager; ruff, mypy, pyright, pre-commit as uv tools
- **Node.js 24** - with npm/npx (from `core-dev`, i.e. the official `node:24-trixie` image)
- **buildpack-deps** - gcc/g++, make, common `-dev` libraries, wget, openssh-client, unzip, man
  pages (from `core-dev`)
- **zsh** - With oh-my-zsh, powerlevel10k, fzf and git plugins
- **git-delta** - Better diff viewing; **gh** - GitHub CLI
- **shellcheck**, **nano**, **jq**, **pkg-config**, **sudo** (only for the two commands below)
- **Firewall script** - see [Firewall (Optional)](#firewall-optional)
- Features `uv`, `venv`, `firewall`

The `web` profile (on `core-dev`) has Node.js 24, zsh, Playwright's Chromium libraries and the
firewall kit like `python`, but no Python; its web kit adds **pnpm**,
**typescript-language-server**, **sqlite3** and `ccd2-web-init` (copies an example project setup),
see [Web Development](#web-development).

The `scriptdev` profile is [`psdev`](windows.md) (bash 5, PowerShell 7) plus **bash 3.2**, the
version macOS ships, as `bash-3.2`. Run a script with it (`bash-3.2 x.sh`) to see whether its shell
code works on a Mac. The other tools are Linux ones: macOS's `sed`, `date` or `stat` take different
options.

The `ccd2dev` profile is `scriptdev` plus **podman**, see
[Podman Inside the Container](#podman-inside-the-container).

The `bach-current` profile is `python` plus:

- **Headless browser support** - Chromium system libraries for Playwright; browsers are installed
  once into a shared named volume by `ccd fetch playwright` (see
  [Headless Browser (Playwright)](#headless-browser-playwright)); feature `playwright`
- **ffmpeg** (media kit); **sqlite3**, **xsltproc**, **gnupg2**, **vim**, **man-db** (its own
  Dockerfile)

## Commands and Options

```bash
ccd [--profile <name>] [--rebuild] [--verbose] [--update-claude] [--ports <start>[-<end>][:lan]] [--mount <dir>[:ro|:rw]]... [--firewall <name>|off] [--cache <dir>] [--cache-uv <dir>] [--no-key-check] <project-home>
ccd init [--profile <name>] [--dir <name>] <dir>
ccd profiles [--details]
ccd build [--rebuild] [--verbose] (<profile>... | --all)
ccd prune [--dry-run]
ccd fetch [--profile <name>] [--cache <dir>] [--rebuild] [--verbose] <kit> [<args>...]
ccd --help | --help-all | <command> --help
ccd --version
```

Options are order-independent but must precede the positional `<project-home>` argument.
A home named like a command (`init`, `profiles`, `build`, `prune`, `fetch`) is given as `./init`
etc.

**Commands:**

- `init <dir>` - Create a project home (see [Project Homes](#project-homes)); takes `--profile`
  and `--dir <name>` (name of the project directory, saved as `dir=` in `ccd2.conf`)
- `profiles` - List the profiles; with `--details` also the cores and kits, and what each profile
  is made of
- `build <profile>...` / `build --all` - Build the images of profiles without starting a
  container (no project home or `~/.claude` needed); takes `--rebuild` and `--verbose`. Images
  shared by several profiles are built once
- `prune` - Remove `localhost/ccd2-*` podman images that no current profile uses (older
  fingerprints, removed or renamed profiles, images of older ccd versions); images still in use by a
  container are kept and reported. `--dry-run` only lists them. Untagged layers left behind go with
  `podman image prune`
- `fetch <kit> [<args>...]` - Run a kit's download step (`fetch=` in its `kit.conf`) in a
  throwaway container, e.g. `ccd fetch --profile web playwright` (see
  [Headless Browser](#headless-browser-playwright)). The container has an open network, without
  firewall, but no project, no `~/.claude`, no API token and no agent: no start hook runs. It gets
  only the kit's shared volumes, the site's and the kit's `env=` (e.g. proxy variables) and the
  extra CA certificates (as for builds, [Extra CA Certificates](#extra-ca-certificates)). The
  image is the default profile's if it has the kit, else name one with `--profile`; it is built
  first if needed (`--rebuild`, `--verbose` as above). `--cache <dir>` is the root of the host
  caches. What follows `<kit>` goes to the kit's command as it is; `ccd` exits with its status.
  See [ADR 0015](adr/0015_kit-fetch-runs.md)

**Arguments:**

- `project-home` - Path to the project home (relative or absolute), or its project directory

**Options:**

- `-h, --help` - Show the short help; after a command, the help of that command
- `--help-all` - Show all options, `ccd2.conf` keys and environment variables
- `--version` - Show the version of ccd2: `0.2.0` for a release, `0.2.0-3-gabc1234` for a later
  commit, `-dirty` for a git clone with uncommitted changes (see
  [Releases](maintainer/development.md#releases)); `--verbose` shows it in the startup details too
- `--profile <name>` - Profile to use; saved as `profile=` in `ccd2.conf`
- `--rebuild` - Force a full rebuild of the profile's images (core, kits and own Dockerfiles)
  without cache, see [Automatic Rebuilds](customising.md#automatic-rebuilds). It builds on the base
  images podman already has; for newer ones, pull the core's `from=` image first (e.g.
  `podman pull docker.io/library/node:24-trixie`, see `lib/cores/<name>/core.conf`)
- `--verbose` - Show startup details (image, caches, shared volumes) and the full `podman build`
  output (also `CCD2_VERBOSE=1`); see [Automatic Rebuilds](customising.md#automatic-rebuilds)
- `--update-claude` - Run `claude update` at container start; the install is shared, so this updates
  every project at once; refused for profiles without the `claude` kit (see
  [Updating Claude Code](#updating-claude-code))
- `--ports <start>[-<end>][:lan]` - Forward host ports to the same ports in the container (e.g.
  `8000-8100`). Without `<end>`, 10 ports are forwarded (`8000` → `8000-8009`). Off by default to
  avoid host-port clashes between containers. Servers inside must bind to `0.0.0.0`, not
  `127.0.0.1`. On the host, the ports listen on `127.0.0.1` only: other computers cannot reach them,
  but other users and programs on the same computer can. With `:lan` (`8000:lan`, `8000-8100:lan`),
  e.g. to open a page on a phone, they are open on all network interfaces, to everybody who can
  reach your computer, unless its own firewall blocks them; on Windows this may need more, see
  [Troubleshooting](windows.md#troubleshooting). ccd2's [firewall](#firewall-optional) only covers
  outgoing connections. If ccd runs on another computer that you use through SSH, you do not need
  `:lan`: run `ssh -L 8000:localhost:8000 <computer>` and open `http://localhost:8000`
- `--mount <dir>[:ro|:rw]` - Mount a host directory at `/workspace/<dirname>`, next to the project,
  read-only unless `:rw`; repeatable, added to `mount=` in `ccd2.conf`, see
  [Other Host Directories](#other-host-directories)
- `--firewall <name>|off` - Firewall profile applied at start, instead of `firewall=` in `ccd2.conf`
  or the site settings; `off` defers it to a manual `sudo`, see [Firewall](#firewall-optional)
- `--cache <dir>` - Host directory for the caches shared by all projects; see [Caches](#caches)
  (also where `ca/extra-ca.pem` is looked for, see [Extra CA Certificates](#extra-ca-certificates))
- `--cache-uv <dir>` - Host directory for the uv cache alone; see [Caches](#caches)
- `--no-key-check` - Do not check the API token against the LLM gateway (also
  `CCD2_SKIP_KEY_CHECK=1`); see [API Token](#api-token)

### Names

Images belong to profiles, not projects (see [Images](customising.md#images)), shared by all
projects. Each project gets volumes `ccd2-<name>-commandhistory` (and `ccd2-<name>-venv` with the
`venv` feature), where `<name>` is `name=` from `ccd2.conf`, else `dir=`, else the home directory's
name. The name `ccd2-<name>` (e.g. `ccd2-myapp`) is shown in the zsh prompt and the window title.
Containers are named `ccd2-<name>-<pid>`, so several sessions on the same project can run at once.

Names are limited to `[a-z0-9_-]`, so other names are
sanitized: `A-Z` is lowercased, every other character (space, dot, non-ASCII, …)
becomes `-`, runs of `-` are collapsed and `-`/`_` trimmed at both ends; an empty
result becomes `project`. Names already made of `[a-z0-9_-]` are kept unchanged.
Examples: `MyApp` → `ccd2-myapp`, `My Project (old)` → `ccd2-my-project-old`,
`app.v2` → `ccd2-app-v2`.

**Note:** only the name counts, not the full path. `~/a/myapp`, `~/b/myapp` and `~/c/MyApp` share
shell history and `.venv` volume unless one sets another `name=`. So do homes with the same `dir=`;
`name=` separates their volumes, but Claude Code sessions and memory go by the mount
(`/workspace/<dir>`) and stay shared.

## Updating Claude Code

Claude Code is not baked into the images. It lives in the global named
volume `ccd2-claude-install` (mounted at `~/.local/share/claude`), shared by every
project and profile with the `claude` kit. On container start, the kit's start hook
(`/etc/ccd2/entrypoint.d/10-claude.sh`) points `~/.local/bin/claude` at the newest version in
that volume; on the very first start (empty volume) it runs the official installer. Without
network, it installs from a directory of release tarballs mounted at `/opt/ccd2/cache/claude-code`
instead; on Windows `ccd.ps1` does that (see [ccd on Windows](windows.md)). Containers
of profiles without the kit (`minimal`) get neither the volume nor `~/.claude`.

### From Outside, with `ccd`

Updates therefore happen once, apply to all containers and never need an image rebuild:

```bash
ccd --update-claude ~/projects/myapp   # runs `claude update` at container start
```

### From Inside a Container

This works only if the container's firewall allows Anthropic's download server,
`downloads.claude.ai`. The example profile `home` does, `claude-only` does not: use
`ccd --update-claude` there, which updates before the firewall is applied.

Simply run `claude update` inside any container. Claude Code's own auto-updates
also land in the shared volume and persist. A container that is already running keeps
its current binary until it is restarted.

### Resetting the Installation

To reset the install (it is re-installed on the next start):

```bash
podman volume rm ccd2-claude-install ccd2-claude-state
```

## Headless Browser (Playwright)

Playwright comes in two parts: the **package** (e.g. `@playwright/test` or `playwright` from npm,
`playwright` from PyPI), which each project installs with its other dependencies into
`node_modules` or `.venv`, and the **browsers**, whose builds belong to exactly one package
version. The image holds neither, and `ccd fetch playwright` installs only the browsers.

Add the package to a project in its container, as usual, e.g.

```bash
pnpm add -D @playwright/test@<version>    # or: npm install -D @playwright/test@<version>
uv add --dev playwright==<version>        # Python
```

For a new project, take the version that `ccd2-playwright-check` names in the container: the newest
one whose browser is already installed. The example rules of the `web` kit tell the agent to do so.

Python's `playwright==<version>` uses the same browsers as Node's `playwright@<version>`; the
version a project has is `pnpm exec playwright --version` or `uv run playwright --version`.

With the `playwright` kit (`bach-current`, `web`), the image contains the system libraries Chromium
needs (installed with `playwright install-deps chromium` in `lib/kits/playwright/Dockerfile`). The
browser binaries themselves are **not** baked in: `PLAYWRIGHT_BROWSERS_PATH=/ms-playwright` points
to the global named volume `ccd2-playwright`, shared by all containers. Each Playwright version
needs its browser once, and every container reuses it. See
[ADR 0005](adr/0005_shared-playwright-browsers-volume.md).

Install the browsers on the host, once per Playwright version. For a new project, leave the version
out; for an existing one, name the version it uses:

```bash
ccd fetch --profile web playwright                  # the newest stable version
ccd fetch --profile web playwright 1.58.2           # the version a project uses
ccd fetch --profile web playwright 1.58.2 --only-shell chromium # headless shell only, about 120 MiB
ccd fetch --profile web playwright --list           # installed versions, their browsers, sizes
ccd fetch --profile web playwright --remove 1.58.2  # remove the browsers only 1.58.2 uses
```

`--profile` names a profile with the kit whose image you have (`web` or `bach-current`); leave it
out if that is your default profile. The browsers are the same either way.

"Newest stable" is what the npm registry calls `latest`, so no alpha or beta versions. The Python
package of a new version can appear some hours later than the one for Node.js.

`ccd fetch` runs Playwright's own installer (`playwright install chromium` of the package
`playwright@<version>` from the npm registry) in a throwaway container without firewall, project or
agent (see [Commands](#commands-and-options)). A firewall cannot let these downloads through
reliably: Playwright's CDN redirects to Google's and Microsoft's CDNs, whose addresses change
between lookups, while the firewall allows the addresses it looked up at start. So agent containers
keep their firewall, and the example profile `home` has no Playwright hosts.

Behind a TLS-inspecting proxy the downloads trust `ca/extra-ca.pem` (see
[Extra CA Certificates](#extra-ca-certificates)); a proxy in `HTTPS_PROXY` goes into `env=` of
the site settings, which `ccd fetch` passes on. A company mirror of Playwright's downloads
(Artifactory, Nexus) works too: `env=PLAYWRIGHT_DOWNLOAD_HOST=<mirror URL>` in the site settings and
the mirror's host in the firewall profile; then containers can install browsers themselves.

```bash
# Smoke test in a container (the browser must be there already)
uv run --with playwright==<version> python -c "from playwright.sync_api import sync_playwright as p; b=p().start().chromium.launch(); print(b.version)"
```

At every start the kit checks whether the browser of the project's Playwright package is there
(the versions installed in `node_modules`, also pnpm's, and in `.venv`; without a package in the
project, any Chromium will do, and `ccd2-playwright-check` names the version for a new project). If
not, it prints the command to run on the host, e.g.

```text
Playwright       : browser of Playwright 1.58.2 missing in /ms-playwright; on the host: ccd fetch --profile web playwright 1.58.2
```

It only informs, the container starts anyway. `ccd2-playwright-check` runs the same check in the
container, e.g. after `pnpm install`: exit status 1 if a browser is missing.

A version takes about 300 MiB (full Chrome for Testing, its headless shell, ffmpeg); tests that
run headless need only the shell. Playwright's own cleanup is off in the volume
(`PLAYWRIGHT_SKIP_BROWSER_GC=1`): it deletes every browser that no Playwright package it knows of
still needs, but the packages of other containers and of `ccd fetch` are not where it looks, so
it would delete the other versions' browsers. Instead, `ccd fetch` records which browsers each
version uses: `--list` shows them, `--remove <version>` deletes those no other recorded version
uses (e.g. a shared ffmpeg stays). Browsers installed otherwise are listed as "not installed by
ccd fetch"; fetching their version again records them. Reset everything with
`podman volume rm ccd2-playwright`.

## Web Development

The `web` profile demonstrates web development with one chosen stack: small to mid-sized browser
apps in TypeScript, from a canvas game (Vite) to a full-stack app with a database (SvelteKit,
SQLite). There are many other stacks. Another framework from npm often needs only other rules for
the agent; other languages, tools or databases need other kits, see
[A New Kit](customising.md#a-new-kit). The walkthroughs show a small and a larger app: a
[browser game](walkthroughs/web-game.md) and a [web application](walkthroughs/chess-club.md). The
image holds only what does not depend on a project: pnpm, typescript-language-server, sqlite3 and
the Chromium libraries. Frameworks, linters and test runners come from each project's
`package.json`, so every project pins its own versions.

1. Create a project home and start it. The first start builds the `web` image (several minutes;
   `ccd build web` does it beforehand):

   ```bash
   ccd init --profile web ~/projects/invaders
   ccd --ports 5173 ~/projects/invaders   # Vite's dev server; 4173 for `vite preview`
   ```

2. Recommended, once per project, in the container, in the project directory: `ccd2-web-init`
   (below), unless the project has rules and checks for the agent already.

3. Once for all projects (`~/.claude` is the host's): install Claude Code's TypeScript plugin, which
   gives Claude type errors right after its tools `Edit` and `Write`. It does not see changes
   through the shell. The project's checks find the same errors without it, only later:

   ```bash
   claude plugin install typescript-lsp@claude-plugins-official   # or inside claude: /plugin
   ```

4. On the host, `ccd fetch --profile web playwright` installs the browser for the tests, in the
   newest stable version. A project that already uses Playwright needs the browser of its own
   version: add that to the command (see [Headless Browser](#headless-browser-playwright)). A
   container cannot download it through the firewall. With a firewall profile, it must allow
   npm: the example `home` does (see [Profiles](#profiles)).

5. Start `claude` and ask for the game or app.

`ccd2-web-init` is a courtesy: an example of what a project should tell an agent, so that it works
the way you want and checks its own work. ccd2 itself does not need these files. They belong to the
project from then on, so adapt them; for other kinds of projects, write such files yourself. The
command never overwrites a file (it names the ones to merge by hand). It copies:

- `.claude/ccd2-web.md`, imported by `CLAUDE.md`: rules for Claude. A canvas game uses Vite with
  plain TypeScript, an application uses SvelteKit (TypeScript, ESLint, Prettier, Vitest,
  Playwright, Drizzle with SQLite). Also: how to use pnpm, which checks the project needs, a
  Playwright smoke test that fails on browser errors and takes a screenshot, ports.
- `.claude/settings.json` and `.claude/hooks/verify.sh`: a Claude Code hook. If anything changed
  since the last pass, it runs `pnpm run verify` before Claude finishes (type check, lint, unit and
  browser tests), no matter how the files were changed. If that fails, Claude has to go on working;
  after 3 failed attempts in a row it may stop, and you are told. The rules file tells Claude to
  create the `verify` script first, and to format and lint after each batch of changes. There is no
  hook for that: one on the tools `Edit` and `Write` misses all changes through the shell.
- `.claude/settings.json` also enables the TypeScript plugin of step 3 for the project.

Dev servers must listen on all interfaces (`pnpm dev --host 0.0.0.0`) to be reachable through
`--ports`. npm's and pnpm's caches live in the global volume `ccd2-node-cache`, shared by all
containers with the web kit, so a package is downloaded once. `node_modules` stays in the project
directory. Databases are SQLite files in the project: ccd runs one container, with no separate
database server. Playwright browsers: see [Headless Browser](#headless-browser-playwright). Reset
the cache with `podman volume rm ccd2-node-cache`.

## Running Servers Next to Claude

To start and restart a server yourself while Claude works, run both in **tmux**, in one container.
Every profile but `minimal` has it (agent-essentials kit). The walkthrough
[A Web Application](walkthroughs/chess-club.md) shows it with a real application.

```bash
ccd --ports 5173 ~/projects/invaders   # on the host
tmux                                   # in the container
claude                                 # in the first window
# Ctrl+B, then c: a second window
pnpm dev --host 0.0.0.0
```

| Keys | What they do |
|---|---|
| Ctrl+B, then `c` | New window |
| Ctrl+B, then `n` | Next window |
| Ctrl+B, then `%` | Split the window: two shells side by side |
| Ctrl+B, then an arrow key | Go to the other side |
| Ctrl+B, then `d` | Leave tmux, everything in it keeps running; `tmux attach` returns |

- Ctrl+B is also Claude Code's key for moving a command to the background: press it twice in tmux.
- tmux and the servers in it end with the container, i.e. when you exit its first shell.
- `claude-minimal` starts Claude Code directly, so there is no shell to start tmux from. Use a
  profile that starts `zsh`, or Claude Code's background tasks: `! <command>`, then Ctrl+B;
  `/tasks` lists them.
- Settings are in `/etc/tmux.conf` (`lib/kits/agent-essentials/tmux.conf`).

## Firewall (Optional)

The `firewall` kit restricts **outbound** network access with nftables. The container starts as
`node`, which has neither `NET_ADMIN` nor `NET_RAW`: an agent cannot remove the rules. The kit's
only sudo command, `sudo /usr/local/bin/init-firewall.sh`, accepts no arguments and only reapplies
the profile the launcher selected. It is not a defence against an attacker who gains root by some
other means.

### Profiles

A firewall profile is applied when the container starts, before the shell or agent:

```bash
cp -r site.examples/home site           # once: the home example site and its profiles,
                                        # with the site default firewall=home
# (site/ exists already: cp site.examples/home/firewall/*.conf site/firewall/)
diff -r site.examples/home site         # after a ccd2 update: what changed in the example
ccd --firewall claude-only ~/projects/myapp
# or ccd2.conf: firewall=claude-only
# or for all projects: firewall=claude-only in site/site.conf
```

`site/` is a copy: changes to the example profiles (such as new hosts) do not reach it. After an
update of ccd2, `diff -r` shows them; copy over what you want. The easy install does this for you,
unless you changed `site/`.

The selection is `--firewall` > the project's `ccd2.conf` > `site/site.conf` > off. With no
profile selected the network is open, and the startup banner says so: set `firewall=` in
`site/site.conf` to protect every project. A selected profile needs an image with the `firewall` kit
(every profile but `minimal`). If the rules cannot be loaded, the command does not start and the
container has no network. The startup banner shows the profile and whether it is active; `--verbose`
adds its file and the resolved rules.

Profiles are files in `site/firewall/`. The example site `home` has two, for a private computer:

- [`home`](../site.examples/home/firewall/home.conf): Anthropic, npm, Sentry, Statsig, GitHub's
  published ranges (HTTPS and SSH), the VS Code hosts for an attached VS Code, and SSH (port 22) to
  any host. DNS is only allowed to the container's configured resolvers, and the podman host network
  is not allowed. Commented `allow=` lines
  show common additions (PyPI, raw GitHub files, GitLab, Bitbucket, crates.io, Go modules).
- [`claude-only`](../site.examples/home/firewall/claude-only.conf): only the Anthropic API.

To allow one more address, write `firewall-allow=host[:port]` into the project's `ccd2.conf`, or
into `site/site.conf` for all projects. In `ccd2.conf` it needs a selected profile: without one, or
with `firewall=off`, `ccd` stops with an error.

`--firewall off` starts with an open network, e.g. to download something first. The selected profile
stays ready; turn it on in the container with:

```bash
sudo /usr/local/bin/init-firewall.sh
```

The same command helps when a host that is allowed cannot be reached any more: the firewall allows
the addresses it looked up at the start, and the command looks them up again.

To write a profile of your own, and for how it works inside, see
[Firewall Profiles](admin/firewall-profiles.md).

## Podman Inside the Container

The `podman` kit (profile `ccd2dev`) has a rootless podman, so an agent can build images and run
containers inside its own container. It is there for developing ccd2:

```bash
ccd --profile ccd2dev --firewall off ~/projects/ccd2   # on the host
bin/ccd build claude-minimal                           # in the container
```

- **Separate from the host**: the inner podman does not see the host's images, volumes or
  containers, and cannot reach the host's podman.
- **One session per project**: a second container of the same project does not start while the first
  one runs, as both would write to the same podman storage.
- **Firewall**: what inner containers and builds send passes the firewall of the outer container.
  Image builds need at least Docker Hub and Debian, whose addresses change, so use `--firewall off`
  for sessions that build.
- **Disk and memory**: images are stored a second time, in the volume `ccd2-<name>-podman`, and
  inner containers share the memory of the podman machine. To free the space, run
  `podman system prune -a` in the container, or `podman volume rm ccd2-<name>-podman` on the host.
- **Limits**: inner containers have the host name of the outer one, and options such as `--memory`
  do not work.

Why it is built this way: [ADR 0018](adr/0018_nested-podman-kit.md).

## Mounts and Volumes

Containers are deleted when you exit. What is in the following places stays; everything else in the
container is lost.

| Host | Container | Purpose |
|------|-----------|---------|
| `<project-home>/<dir>` (`<dir>` = `dir=`, else the home's name) | `/workspace/<dir>` | Your project files |
| `~/.claude` (`claude` feature) | `/home/node/.claude` | Claude config and login |
| `~/.gitconfig` (if present) | `/home/node/.gitconfig` | Git config (read-only) |
| `ccd2-<name>-commandhistory` volume | `/commandhistory` | Persisted shell history, see [Shell History](#shell-history) |
| `~/.cache/ccd2/uv`, or as set, see [Caches](#caches) (`uv` feature) | `/home/node/.cache/uv` | Shared uv package cache |
| `ccd2-<name>-venv` volume (`venv` feature) | `/workspace/<dir>/.venv` | Isolated project virtualenv |
| `ccd2-<name>-podman` volume (podman kit) | `/home/node/.local/share/containers` | Images and containers of the [podman inside the container](#podman-inside-the-container) |
| `ccd2-claude-install`, `ccd2-claude-state` volumes (`claude` feature) | `~/.local/share/claude`, `~/.local/state/claude` | Claude Code install shared by all containers with the kit |
| `ccd2-persistent` volume | `/persistent` | Persistent storage shared by all containers |
| `ccd2-playwright` volume (`playwright` feature) | `/ms-playwright` | Playwright browsers shared by all containers, installed by `ccd fetch playwright` |
| `ccd2-node-cache` volume (web kit) | `/home/node/.cache/ccd2-node` | npm and pnpm caches shared by all containers with the kit |
| `mount=` / `--mount` dirs | `/workspace/<dirname>` | Other host directories, read-only unless `:rw`, see [Other Host Directories](#other-host-directories) |
| `claude-code/` in the cache root (if present, `claude` feature) | `/opt/ccd2/cache/claude-code` | Claude Code releases to install (read-only), see [Offline Preparation](admin/company-network.md#offline-preparation) |
| `ca/extra-ca.pem` in the cache root (if present) | `/etc/ccd2/extra-ca.pem` | Extra CA certificates (read-only), see [Extra CA Certificates](#extra-ca-certificates) |

### Other Host Directories

`--mount <dir>` and `mount=<dir>` in `ccd2.conf` (relative to the project home) mount a host
directory at `/workspace/<dirname>`, next to the project directory, read-only; `<dir>:rw` makes it
writable (`<dir>:ro` says read-only explicitly). Both are repeatable, the flags come after the
`mount=` lines:

```ini
# /workspace/shared-lib, read-only
mount=../shared-lib
# /workspace/myapp-fixtures, writable
mount=~/data/myapp-fixtures:rw
```

Being outside the project directory, a mount adds nothing to your project tree (git, linters
and the agent's file searches don't see it). `ccd` refuses, before building:

- a `<dirname>` of the project directory or of another mount (mount a symlink with another name
  instead);
- `:rw` of the project home or a directory containing it: the container must not be able to
  change `ccd2.conf` (read-only is fine);
- `/`, a missing directory and a path with a `:` other than the mode.

Claude Code treats `/workspace/<dirname>` as outside its working directory: it asks before
reading there, and edits only after `/add-dir /workspace/<dirname>`, or with the path listed under
`permissions.additionalDirectories` in the project's `.claude/settings.json` (the path is the
same in every container of the project).

### Shell History

bash and zsh keep their history in `/commandhistory` (`.bash_history`, `.zsh_history`), so it
survives the container. zsh writes after each command, bash when the shell exits (not if the
container is killed). Parallel sessions of a project append to the same file; a session sees
the others' commands only in shells started later.

History may hold secrets typed on the command line: it stays in the volume, readable by agents
in the project's containers. Commands starting with a space are not recorded.

### Caches

Package caches are host directories shared by all projects. They are in `~/.cache/ccd2`, one
subdirectory per cache; so far there is one, `uv`, used by profiles with the `uv` feature (`python`,
`bach-current`). The same root holds what
[Offline Preparation](admin/company-network.md#offline-preparation) saves. To put them elsewhere:

```bash
export CCD2_CACHE="/mnt/big/ccd2"               # all caches; uv cache: /mnt/big/ccd2/uv
export CCD2_CACHE_UV="/mnt/fast/uv"             # or only the uv cache
```

The uv cache directory is the first one set of:

1. `--cache-uv` (used as it is)
2. `uv/` in `--cache`
3. `CCD2_CACHE_UV` (used as it is)
4. `uv/` in `CCD2_CACHE`
5. `~/.cache/ccd2/uv` (`ccd.ps1` has its own default, see
   [ccd on Windows](windows.md#where-things-live))

So flags win over the environment: `--cache` also moves a uv cache placed by `CCD2_CACHE_UV`. There
is no `ccd2.conf` key, caches belong to the machine. Empty values count as not set. `ccd` creates
missing directories, with a notice for the default one. See
[ADR 0011](adr/0011_ccd2-names-and-cache-root.md).

Keep the location stable: a project's `.venv` links into the uv cache (`UV_LINK_MODE=symlink`), so
with another cache directory these links dangle until you run `uv sync --reinstall`. The same
goes for a cache that was emptied or pruned (`uv cache clean`, `uv cache prune`, cleanup tools that
empty `~/.cache`). `ccd --verbose` shows which directory is used.

Size and backups: the uv cache can grow to many GB in many small files; consider another place if
your home directory has a quota or is on a network drive. It needs no backup, everything in it can
be downloaded or built again. uv puts a `CACHEDIR.TAG` into it, so restic, borg and GNU tar leave
out its contents with `--exclude-caches`. Time Machine does not look at that file:

```bash
tmutil addexclusion ~/.cache/ccd2
```

The macOS easy install does this, also for the podman machine: see
[Backups](macos.md#backups-time-machine).

### Extra CA Certificates

In a company network, HTTPS in the container may fail with "certificate not trusted" or "unable to
get local issuer certificate". The reason is a proxy that inspects the connections and signs them
with its own certificate, which your computer trusts but the container does not. Containers trust
the certificates in the file `ca/extra-ca.pem` of the [cache root](#caches) as well.

If the settings of your company name the right host (`ca-host=`), the easy install has put the
certificate there already, and `ccd` shows `Extra CA` in its banner. If not, run this on the company
network, from the ccd2 directory. `<host>` is one that the proxy inspects:

```bash
bash lib/prepare-offline.sh --ca-host <host> --no-claude --no-kits --no-pull
```

On Windows, use [`prepare-offline.ps1`](windows.md#offline-preparation). From the next start on, all
containers trust the certificate, and so do image builds.

How to add a certificate by hand, and which tools use it:
[Extra CA Certificates](admin/company-network.md#extra-ca-certificates) for admins.

### User Mapping

`ccd` runs podman with `--userns=keep-id:uid=1000,gid=1000`: your host user *is* the
container's `node` user (uid 1000). Bind mounts are writable and new files in
`/workspace/<dir>` belong to you on the host. Container `root` maps to one of your subuids.

Rootless podman cannot shift the file owners of an image on the fly: before the first container
of an image, it copies the image's layers with the owners shifted (minutes for a large image)
and keeps the copy for later containers. So `ccd` does this right after building an image
(`Preparing image ... for your user ... done`); an image that came another way (`podman load`)
is prepared by its first start, which then takes that long without output.

Any podman command you run by hand on the ccd volumes must use the same
`--userns=keep-id:uid=1000,gid=1000`, otherwise file owners in the volume won't match.

### Persistent Storage (`/persistent`)

`/persistent` is for anything else that you want to keep. It is backed by the global
named volume `ccd2-persistent` and is shared read/write by **all** ccd containers (every project).

```bash
# Back up to ./persistent.tgz on the host
podman run --rm --userns=keep-id:uid=1000,gid=1000 -v ccd2-persistent:/data -v "$PWD":/backup \
    docker.io/library/alpine tar czf /backup/persistent.tgz -C /data .
# Restore from ./persistent.tgz
podman run --rm --userns=keep-id:uid=1000,gid=1000 -v ccd2-persistent:/data -v "$PWD":/backup \
    docker.io/library/alpine tar xzf /backup/persistent.tgz -C /data
# Delete all persistent data
podman volume rm ccd2-persistent
```

## Troubleshooting

More for your system: [Windows](windows.md#troubleshooting), [macOS](macos.md),
[Linux](linux.md).

**"is not a ccd project home"**: the directory has no `ccd2.conf`. Create a project home with
`ccd init`, see [Project Homes](#project-homes).

**"Permission denied" in the container**: it runs as the `node` user, mapped to your host user.
Check that podman is rootless (`podman info --format '{{.Host.Security.Rootless}}'` → `true`) and
that the files are owned by you on the host.

**Claude can't connect**: the login may have expired: type `/login` in Claude Code. If a firewall is
on, see [Firewall](#firewall-optional).

**A download in the container fails** ("Could not connect", timeouts): the firewall may not allow
the address. Allow it with `firewall-allow=<host>` in `ccd2.conf`, see
[Firewall](#firewall-optional).

**"certificate not trusted" / "unable to get local issuer certificate"** in the container: typical
for company networks, see [Extra CA Certificates](#extra-ca-certificates).

**"podman is not reachable, although the podman machine ... runs"** (macOS): the machine runs but
does not answer, e.g. after the Mac slept or the VPN changed. `ccd` never restarts it, as that
ends the containers of every other session: run the `podman machine stop` / `start` it shows.

**A build fails**: `ccd` shows the end of the build log and where the whole log is. `--verbose`
shows the full output as it runs.

**Reporting a problem**: include the output of `ccd --version`.
