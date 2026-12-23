# ccd on Windows (`ccd.ps1`)

`ccd.ps1` is the Windows launcher of ccd2: the same command line, project homes, profiles, image,
container and volume names as the bash script `ccd`, written for Windows PowerShell 5.1 (`ccd`
itself refuses to run in Git Bash, MSYS2 or Cygwin). It is made for company laptops where containers
have no or only partial internet access and TLS is re-signed by an inspecting proxy: image builds
download what they can reach, as on Linux and macOS, and the host prepares the rest (Claude Code and
pinned kit downloads from sources the build cannot reach). Every profile with Claude Code still
needs Debian and GitHub while it builds (see
[ADR 0012](adr/0012_powershell-launcher-for-windows.md)).

Not everything of `ccd` is there yet; what is missing is refused with a message, never ignored
(see [Differences from `ccd`](#differences-from-ccd)).

- [Walkthrough](walkthroughs/quickdemo.md): from the easy install to a first project, step by step;
  for those who know their way around a terminal, [the same game](walkthroughs/web-game.md),
  [understanding old code](walkthroughs/old-code.md) and
  [a web application with a database](walkthroughs/chess-club.md)
- [Easy Install](#easy-install): everything below in one go
- [What You Need](#what-you-need), [Installation](#installation), [Site Settings](#site-settings)
- [Offline Preparation](#offline-preparation), [Your First Project](#your-first-project)
- [API Token](#api-token), [Where Things Live](#where-things-live)
- [Differences from `ccd`](#differences-from-ccd), [Troubleshooting](#troubleshooting)
- For those who prepare ccd2 for others: [Site Packages](admin/site-package.md),
  [Company Networks](admin/company-network.md)

## Easy Install

The easy install does the first-time setup of the following sections in one go. From a normal
terminal, not as administrator, in the ccd2 directory:

```powershell
.\homewindows_easyinstall.cmd
```

If you got a zip from your company or team with a file like `acme_easyinstall.cmd`, run that one
instead. A double-click works too.

Its steps:

1. Checks: not as administrator, not from a temporary folder (a file opened inside a zip) or a
   OneDrive folder, image files with LF line endings; unblocks the ccd2 files of a downloaded zip
2. Checks the settings of your site and copies them to `site\`. Your own changes in `site\` are
   never overwritten without `-Force`: see
   [the rules](admin/site-package.md#what-the-easy-install-does-with-a-package)
3. [Installation](#installation): puts `bin\` on your PATH
4. `install-podman.ps1` (see [What You Need](#what-you-need)). After it installed WSL, Windows
   must be restarted: then start the easy install again
5. [Offline Preparation](#offline-preparation)
6. Builds the images of the site's profiles (`profiles=`, default `claude-minimal`)

Each step skips what is done, so run it again after the restart, after a failed step, and after
unpacking a newer ccd2 (that updates what changed). Its output also goes to
`%LOCALAPPDATA%\ccd2\easy-install.log`.

`homewindows_easyinstall.cmd` runs `lib\windows\easy-install.ps1 home` and passes options on:

| Option | Meaning |
|--------|---------|
| `-Force` | Replace a `site\` with other settings; your changes in it are deleted |
| `-NoBuild` | Do not build the images; the first `ccd` start does |

## What You Need

- **podman >= 4.3** with the podman machine `podman-machine-default` (rootless, the default) that
  uses user-mode networking (its traffic goes through Windows, so it also works where WSL's NAT
  network has no internet, e.g. behind VPN clients). `lib\windows\install-podman.ps1` sets up WSL,
  podman and that machine and tests it; run it from a normal terminal (it asks for administrator
  rights itself) and again after the restart it may ask for. It is safe to run again (finished steps
  are skipped); if the machine cannot download, it lists the likely causes and fixes:

  ```text
  powershell -ExecutionPolicy Bypass -File .\lib\windows\install-podman.ps1
  ```

- **Windows PowerShell 5.1** (part of Windows 10/11) and **curl.exe** (part of Windows 10/11).

- The ccd2 files with **LF line endings** (e.g. a zip of the repository, or a checkout with
  `core.autocrlf=false`). `ccd.ps1` refuses image files with CRLF: they break shell scripts in
  the image and change the image tags.

## Installation

Put the ccd2 directory somewhere local (not into a OneDrive folder: online-only files cannot be
read by podman) and put its `bin` subdirectory on your PATH:

```text
C:\tools\ccd2\bin\ccd.cmd install
```

`ccd install` adds that directory to your user PATH, or puts it in place of the entry of another
ccd2 copy (e.g. after you moved ccd2); it keeps all other entries as they are. An entry of a copy
that no longer exists is not recognised: remove it by hand. If the system PATH holds another
ccd2 copy, it warns: that entry comes first, and only an administrator can remove it. Until ccd2
is on your PATH, every `ccd` run reminds you with a hint.

Open a new terminal. `ccd` then runs `bin\ccd.cmd`, which starts `lib\windows\ccd.ps1` with
`-ExecutionPolicy Bypass` for this one process. `.\lib\windows\ccd.ps1 ...` from the ccd2
directory works as well. The other scripts on this page are in `lib\windows\` too; run them
from the ccd2 directory.

## Site Settings

Settings for all your projects are in `site\site.conf`, and the firewall profiles in
`site\firewall\`. The easy install creates both. Without it, copy the example for a private
computer, which also turns a firewall on for all projects:

```powershell
Copy-Item -Recurse site.examples\home site
```

The keys are the same as for the bash `ccd`: see [Site Settings](guide.md#site-settings) and
[Firewall](guide.md#firewall-optional) in the guide. For a computer behind an LLM gateway or a
proxy, see [Site Packages](admin/site-package.md).

## Offline Preparation

`lib\windows\prepare-offline.ps1` downloads on Windows what containers and image builds may not be
able to download themselves: Claude Code, the pinned files of some kits, the base images and, in a
company network, the CA certificates of the proxy. The easy install runs it. Run it again to update
Claude Code: the next container start of any project installs the new version for all.

```powershell
powershell -ExecutionPolicy Bypass -File .\lib\windows\prepare-offline.ps1
```

It writes to the cache, `%LOCALAPPDATA%\ccd2\cache` unless `CCD2_CACHE` says otherwise.
`Get-Help .\lib\windows\prepare-offline.ps1 -Full` lists all parameters. What it saves, how to copy
it to another computer, and how to test what your network lets through:
[Offline Preparation](admin/company-network.md#offline-preparation) for admins.

## Your First Project

```powershell
ccd init C:\work\myapp      # Creates C:\work\myapp\ccd2.conf and C:\work\myapp\myapp\
ccd C:\work\myapp           # Builds the images (first time), starts Claude Code in /workspace/myapp
```

Project homes, `ccd2.conf`, the names and the choice of the profile work as described in the
[guide](guide.md#project-homes).

To develop PowerShell scripts, use the profile `psdev` (`ccd init --profile psdev <dir>`). It has
the kits agent-essentials (shellcheck, jq, nano, tmux, `en_US.UTF-8`), git (git-delta, `gh`), zsh
(oh-my-zsh, powerlevel10k, fzf), powershell (`pwsh` 7 with Pester and PSScriptAnalyzer), markdown
(rumdl), firewall and claude, and starts zsh; run `claude` there. agent-essentials, git and zsh
install Debian packages, git, zsh and markdown download from GitHub, so the build needs Debian and
GitHub (through a TLS-inspecting proxy: with `ca\extra-ca.pem`). The powershell kit takes its files
from the cache, so run `prepare-offline.ps1` first where the build cannot reach the PowerShell
Gallery. In the running container, `Install-Module` reaches the Gallery through a TLS-inspecting
proxy if `ca\extra-ca.pem` holds the proxy's CA (see
[Extra CA Certificates](guide.md#extra-ca-certificates)).

## API Token

You need this only with the LLM gateway of a company. `ccd` then asks for your API token at every
start, with hidden input. To set it once per terminal without it landing in the PowerShell history:

```powershell
$env:ANTHROPIC_AUTH_TOKEN = [Net.NetworkCredential]::new("", (Read-Host "Token" -AsSecureString)).Password
```

Your site may use a variable with another name (`token-env=`). The token is neither on a command
line nor on disk. If the gateway rejects it, `ccd` stops at once; to skip this check, use
`--no-key-check` or `CCD2_SKIP_KEY_CHECK=1`.

Unlike `ccd` on macOS and Linux, `ccd.ps1` passes the variable to the container whenever it is set,
also without a gateway. The details:
[LLM Gateway and API Token](admin/company-network.md#llm-gateway-and-api-token).

## Where Things Live

| What | Where |
|------|-------|
| Claude Code settings, sessions, memory (`CLAUDE_CONFIG_DIR`) | `%LOCALAPPDATA%\ccd2\claude`, at `/home/node/.claude` |
| Claude Code itself | volume `ccd2-claude-install` (all projects), filled from `claude-code\` of the cache |
| Cache (`CCD2_CACHE`, `--cache`) | `%LOCALAPPDATA%\ccd2\cache` |
| uv cache (`uv` feature; `CCD2_CACHE_UV`, `--cache-uv`) | `uv\` in the cache, at `/home/node/.cache/uv`, in the same order as with `ccd` (see [Caches](guide.md#caches)) |
| Project | `<home>\<dir>`, at `/workspace/<dir>` |
| Shell history, `/persistent` | volumes `ccd2-<name>-commandhistory`, `ccd2-persistent` |

The Claude home is ccd2's own, not `%USERPROFILE%\.claude`: that one holds Windows-native
Claude settings (hooks, MCP servers, Windows paths), may be used by IDE extensions on the host,
and a container must not be able to change what runs on the host. On the first start
`ccd.ps1` adds what is missing there (never changes existing files): `statusline.sh` with a
`statusLine` entry in `settings.json`, and `.claude.json` with the onboarding marked as done. To get
the `statusline.sh` of a newer ccd2, delete the one in the Claude home and start `ccd`.

Named volumes live in the podman machine: `podman machine rm` or `reset` deletes them
(`/persistent` and the `.venv` volumes included). The Claude home and the caches are on the
Windows disk; the podman machine reads them through a file share, which is slower than its own
disk (noticeable with large `.venv`s).

## Differences from `ccd`

| | `ccd` | `ccd.ps1` |
|---|---|---|
| Claude config | host `~/.claude` | `%LOCALAPPDATA%\ccd2\claude` |
| `~/.gitconfig` | mounted read-only | not mounted (Windows git settings break Linux git) |
| API token from the host variable | only with a gateway or `token-env=` | whenever it is set |
| `HOST_USER` build arg | host user | empty (no `/home/<user>/.claude` symlink) |
| `ccd install` (puts `bin\` on the user PATH) | - | yes |
| podman not reachable | macOS: starts the default machine if it is stopped; Linux: stops with a hint | starts `podman-machine-default` if it is stopped |
| Default cache root | `~/.cache/ccd2` | `%LOCALAPPDATA%\ccd2\cache` |
| `--mount <dir>:rw` of the project home or a directory containing it (refused) | compares the real paths (links resolved) | compares the paths as given, ignoring case |
| Not supported yet | | `--update-claude` |

Images built by either launcher from the same files have the same tags, so `ccd.ps1` uses
images loaded from elsewhere (`podman load`) without building them again.

## Troubleshooting

**"has Windows line endings (CR)"**: the ccd2 files were converted to CRLF (e.g. by
`git config core.autocrlf true`). Take them again with LF line endings.

**"Preparing image ... for your user" takes minutes**: once per new image. With
`--userns=keep-id`, rootless podman copies the image with shifted file owners before its first
container (see [User Mapping](guide.md#user-mapping)); `ccd.ps1` does that right after building,
later starts are quick. An image loaded with `podman load` is prepared by its first start, which
then takes minutes without output.

**"Starting podman machine"**: the machine does not start with Windows; `ccd.ps1` starts
`podman-machine-default` when podman is not reachable and that machine is stopped. It never stops or
restarts a running machine (that would end the containers of every other session): if podman is not
reachable although the machine runs (e.g. after the VPN was switched or Windows slept), run
`podman machine stop podman-machine-default; podman machine start podman-machine-default`.

**A page of the workspace does not open in the browser**: check first that its port is in the line
`Ports` at the start, and that the server in the container listens on `0.0.0.0`. `ccd` forwards
ports for `127.0.0.1` only; this is not tested on Windows yet. If `--ports 8000` does not work but
`--ports 8000:lan` does, please report it.

**`--ports 8000:lan`, but others cannot open the page**: in its default network mode, WSL is not
reachable from your network. Windows needs a setup of its own for that, see Microsoft's
[Accessing network applications with WSL](https://learn.microsoft.com/en-us/windows/wsl/networking).

**"running scripts is disabled on this system"**: start `ccd` through `bin\ccd.cmd` (it
uses `-ExecutionPolicy Bypass`), not `.\lib\windows\ccd.ps1`. A policy set by your
organisation can still forbid it.

**`claude: command not found`**: the start hook found no Claude Code. Run
`lib\windows\prepare-offline.ps1` (or check `%LOCALAPPDATA%\ccd2\cache\claude-code`), then start
the container again; `ccd --verbose` shows whether the cache is mounted.

**"powershell kit: ... is not in the offline cache and its download failed"**: the build cannot
reach that source. Run `lib\windows\prepare-offline.ps1`, then build again.

**"CA certificates of ... not saved ... Windows does not trust the TLS chain"**: the chain
`-CaHost` presented is not trusted by Windows, so it is not saved (the files already in `ca\` are
kept). You are not on the proxy's network (no proxy, or someone else's certificate), or the
proxy's CA is not in the Windows certificate store. Run it again on the company network; the
message lists the certificates presented.

**TLS errors in the container** (Claude Code, curl, wget, git, ...): `ca\extra-ca.pem` is
missing or holds the wrong certificates (`ccd` shows `Extra CA` in its banner when it uses one).
Set `ca-host=` to a host the proxy inspects and run `prepare-offline.ps1 -NoClaude -NoPull`; the
CA subjects it prints should name the proxy, not a public CA.
