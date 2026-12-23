---
keywords: windows, powershell, ccd.ps1, offline, psdev, downloads.conf, kit downloads, site.conf, api token, claude home
status: accepted
---

# A PowerShell launcher for Windows mirrors ccd; the host prepares what image builds cannot download

Windows hosts get `ccd.ps1` (in `lib/windows/`), a second launcher besides `bin/ccd`, written for
Windows PowerShell 5.1 (preinstalled). It reads the same cores, kits, profiles and project homes
(0009, 0010) and produces the same image, container and volume names (0011). It is started through
`bin\ccd.cmd`, which passes the arguments unchanged and which `ccd install` puts on the user PATH
(`ccd.ps1` stays out of that directory: there PowerShell would run it instead of `ccd.cmd` for
`ccd`, without the `-ExecutionPolicy Bypass` of `ccd.cmd`), so the command line is the one of `ccd`
(`ccd --profile psdev .`). It implements what is needed to run; any option, key or feature it lacks
is refused with a message. `ccd` itself refuses to run in Git Bash, MSYS2 and Cygwin
(`check_platform`) and points to `ccd.ps1`, so Windows has one launcher.

It is made for company laptops where Git for Windows is not available, containers have no or only
partial internet access (public sources may not resolve, the proxy needs Windows sign-on) and TLS is
re-signed by an inspecting proxy. Image builds download what they can reach, as on Linux and macOS,
through the inspecting proxy with the extra CA certificates where a kit runs its downloads through
`ccd2-with-ca` (0013); the host prepares the rest:

- **Hash parity**: the step fingerprints are computed byte for byte like `step_hash` (POSIX
  `cksum`), so images built elsewhere and loaded with `podman load` are used as they are. Step files
  with CR are refused.
- **Offline inputs on the host** (all hosts): `lib\windows\prepare-offline.ps1`, and
  `lib/prepare-offline.sh` on macOS and Linux, download on the host (directly, else through the
  proxy with the sign-on of Windows or a Kerberos ticket) into the cache root (0011; on Windows by
  default `%LOCALAPPDATA%\ccd2\cache`), in the same layout, so a cache can be imported on another
  computer: the Claude Code release tarball (`claude-code\`), the CA certificates of a chosen host's
  TLS chain, only if the host trusts it (`ca\`, 0013), the pinned downloads of the profiles' kits
  that list them in a `downloads.conf` (`kits\<kit>\`, sha256-checked), and pull the base images.
- **Claude Code offline**: both launchers mount `claude-code\` read-only at
  `/opt/ccd2/cache/claude-code`; the claude kit's start hook installs the newest tarball of the
  container's architecture into the shared volume when that version is missing, before it would run
  the online installer (0003).
- **Default profile** (both launchers): the first of `profiles=` in the site settings, else
  `claude-minimal`. Its build needs Debian (packages) and GitHub (git-delta, rumdl). `psdev`, for
  PowerShell development, needs them too; its powershell kit takes its pinned files from the cache
  when present.
- **Kit downloads offline**: both launchers mount `kits\<kit>\` read-only into that kit's
  `podman build` at `/opt/ccd2/cache/kits/<kit>`, if it exists. A kit with a `downloads.conf`
  (`download=<name> <arch> <file> <sha256> <url>`) takes each file from there, else downloads it,
  and checks its sha256 either way. The list is in the kit, so it is fingerprinted; the cache is
  not.
- **Extra CA certificates at run time**: `prepare-offline` writes `ca\extra-ca.pem`, which both
  launchers use (0013).
- **Caches**: the cache root defaults to `%LOCALAPPDATA%\ccd2\cache` (local to the machine, unlike a
  roaming or network `%USERPROFILE%`); `--cache`, `--cache-uv`, `CCD2_CACHE_UV` and the `uv` feature
  work as with `ccd` (0011), so the uv cache is a host directory too, reached by the podman machine
  through its file share.
- **Claude home**: `%LOCALAPPDATA%\ccd2\claude` instead of the host's `%USERPROFILE%\.claude`;
  seeded with what is missing (the status line `lib/claude/statusline.sh`, shared with the macOS
  easy install (0016); onboarding done).
- **Site settings**: `site\site.conf` (git-ignored, read by both launchers; examples
  `site.examples\<site>\`): `env=` for every container (e.g. the gateway), `token-env=`, and
  `proxy=`/`ca-host=` for the prepare script. Site values never enter tracked files.
- **API token** (both launchers): passed by name only (`-e ANTHROPIC_AUTH_TOKEN`), asked for
  (hidden) when a gateway is configured and the variable is empty, and checked with one request to
  the gateway before the start; only HTTP 401/403 stop it. `ccd` passes the host's variable only
  with a gateway or `token-env=`: on a private computer it may belong to something else.

## Considered Options

### Which launcher on Windows

- *Git Bash runs `ccd` unchanged*: the cheapest, but Git for Windows is not available on most
  company laptops, and mintty, path conversion and CRLF need care. It would also mount the Windows
  `~/.claude` read/write and `~/.gitconfig` (see Claude config below).
- *`ccd` inside WSL or the podman machine, with a thin PowerShell wrapper*: reuses the bash code,
  but needs a usable distribution on the host, and every path crosses the Windows/Linux boundary
  twice (project, Claude home, caches, build contexts).
- *A PowerShell port* (chosen): runs on every Windows host as is. The cost is a second
  implementation; the rules it must keep identical (`sanitize_name`, `conf_read`, `step_hash`, the
  keys and features) are named in both scripts, and the tests of `ccd` check the shared constants of
  `ccd.ps1`.

**Command line**: hand-parsed `$args` with the flags of `ccd` (chosen). Rejected: a PowerShell
`param()` block (`-Profile`), which collides with `-Verbose` and `$PROFILE` and would need its own
documentation.

**Default profile**: the smallest one with Claude Code and the firewall, on every host (chosen): the
first build is quick, documentation and site packages need not tell hosts apart, and the firewall
kit is in it because the example site `home` selects a policy, which a profile without the kit
refuses. It starts Claude Code with `--dangerously-skip-permissions`: the container and the firewall
profile are the boundary, not the prompts, and there is no shell to choose the mode in; `cmd=claude`
in `ccd2.conf` brings the prompts back. The price is that Python and Node.js projects must name
another profile. Rejected: a default per host system (`psdev` on Windows, `bach-current` elsewhere),
large images with tools for special needs; `python` everywhere, which suits more projects but takes
much longer to build. A site or a single computer can choose its own with `profiles=`; a key of its
own for that would only repeat the first profile the easy install builds.

**Claude config**: a ccd2-owned directory (chosen). Rejected: the host's `%USERPROFILE%\.claude`,
read/write: it holds Windows-native settings (hooks, MCP servers, Windows paths) that break in
Linux, may be used by IDE extensions on the host, and the container could plant hooks the host then
runs outside the sandbox.

**API token between starts**: asked for again (chosen), or kept by the user in a variable of the
terminal. Rejected: storing it, e.g. in the macOS Keychain; any program of the user could read it
from there through the `security` tool, and a token that expired would have to be replaced.

**Site values**: a git-ignored `site\` directory in the ccd2 directory (chosen), so the ccd2
directory with its site files can be handed on as a whole, to Windows and to Linux or macOS users
alike. Rejected: values in tracked files (ccd2 is meant to be public); only environment variables
and Claude's own `settings.json` (one more thing to set up per machine, and `NODE_EXTRA_CA_CERTS`
must be in the environment before Claude Code starts).

**Claude Code offline**: the kit's start hook installs from a mounted directory (chosen): one
install path for all hosts, tested with the other hook tests. Rejected: `ccd.ps1` filling the volume
with a helper container (a second, Windows-only install path); baking Claude Code into the image
(against 0003).

**Kit downloads offline**: one kit, cache first, pinned download as the fallback, the cache mounted
into the build (chosen): the same kit builds online on any host and offline where the cache was
filled, and the pins stay in the kit. Rejected: the files in the kit directory (git-ignored), which
would enter the fingerprint, so tags would depend on what a host downloaded; images built on a
connected machine and loaded (needs one with podman, large archives, again for every update, and the
claude kit's `HOST_USER` differs between launchers under the same tag); separate offline variants of
kits (duplicates); only a network route for builds (a package mirror or an authenticating local
proxy), which is not offline and does not help against TLS inspection.

## Consequences

- Changes to `ccd` that touch names, keys, features or fingerprints must be made in `ccd.ps1` as
  well; its own code is only checked by running it on Windows.
- `claude-minimal` and `psdev` need Debian and GitHub while building; the PowerShell files of
  `psdev` can come from the cache. Other profiles build where their sources are reachable from
  builds (through a TLS-inspecting proxy only for downloads run through `ccd2-with-ca`, 0013), else
  they need package mirrors or images built elsewhere and loaded.
- The cache layout and the rules for what is trusted exist twice (`prepare-offline.ps1`,
  `prepare-offline.sh`): a change goes into both.
- On Windows, Claude Code sessions and memory differ from those of the host's own Claude Code.
- Named volumes (`/persistent`, the Claude Code install, shell history) live in the podman machine
  and are lost with `podman machine rm`; the Claude home and the cache are on the Windows disk.
