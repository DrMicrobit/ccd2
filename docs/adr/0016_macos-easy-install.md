---
keywords: macos, easy install, company network, import-native-ca, podman, pkg, podman machine, time machine, tmutil, site package, homebrew, gatekeeper, apple silicon, status line, statusline.sh, osascript
status: accepted
---

# The macOS easy install is a bash script on top of ccd and installs podman's own package

`lib/macos/easy-install.sh` sets up ccd2 on a Mac from the site packages of the Windows easy install
(0012): site settings, PATH, podman, its machine, images. What it has in common with Linux is in
`lib/easy-install-common.sh` (0017), which sources `bin/ccd` for parsing, profiles, starting the
machine and building; the script itself holds only what is about macOS. It is started by a
`<name>_easyinstall.command` per site package (`homemac_easyinstall.command` for `home`;
`make-dist.sh --site` writes the others).

- **podman** is the project's `.pkg` in the highest version that has one for Apple silicon, found in
  the list of releases by version, not by date or GitHub's "latest": older series still get
  releases. Its checksum and signature are checked before `sudo installer`. An installed podman >=
  4.3 is kept, wherever it came from.
- **Apple silicon only**: podman 6 has no package for Intel Macs, and Apple is phasing them out.
- **An existing podman machine is never changed**, only started: resizing or recreating it ends
  other containers or loses volumes. A new one gets 4 GiB, or the highest `memory=` of the site's
  profiles.
- **Time Machine**: podman's machine directory and the default cache root (0011) are excluded with
  `tmutil addexclusion` when the script creates the machine, before the disk exists. The disk holds
  all images and volumes in one file that changes with every use. The price is that `/persistent`
  (0004) and the shell history are not backed up, which the script says at the end. For an existing
  machine it only prints the command: a backup must not silently lose something it had.
- **Status line**: `lib/claude/statusline.sh`, the one of the Windows launcher, is copied to
  `~/.claude` and entered in `settings.json` if there is no `statusLine` yet. `settings.json` is
  edited with `osascript` (JavaScript), which every Mac has. An existing `statusline.sh` without an
  entry is left alone, so that a removed status line stays removed. The script uses only `jq`: it
  starts about ten times faster than `node` and is in every profile with Claude Code, `node` is not.
- **Company network**: only for a site with a gateway, `proxy=` or `ca-host=`; a home install runs
  none of it. The script warns if the gateway does not answer or proxy variables are set, saves the
  CA certificates of `ca-host=` with `lib/prepare-offline.sh` (0013), and creates the podman machine
  with `--import-native-ca`. For an existing machine it prints the command. Before the images it
  downloads Claude Code and the kits' files into the cache (0012); a failure only warns, as the
  containers may still reach the sources themselves. With a gateway it marks Claude Code's
  onboarding as done in `~/.claude/.claude.json` if that file is missing: a login is of no use
  there, and a Claude Code installed on the Mac uses another file.

## Considered Options

### Form

- *A bash script on top of `ccd`* (chosen): nothing to install first, tested with stubs on Linux
  like `ccd`. The rules for site packages exist twice (in `easy-install-common.sh` and in
  `easy-install.ps1`).
- *`easy-install.ps1` with `pwsh`*: `pwsh` would have to be installed first, and WSL, winget, the
  registry and the certificate store have no counterpart.
- *A `ccd setup` command*: one entry point, but `ccd` would carry installer code that most runs
  never need, and a new user would still need a starter.
- *A signed `.pkg` or app*: the best double-click, but needs an Apple Developer ID and notarisation
  for every site package.
- *A Homebrew tap*: `site/` lies in the ccd2 directory, which an upgrade replaces.

**podman from Homebrew**: rejected; the podman project advises against it, and Homebrew itself would
have to be installed first.

**Setting up the status line elsewhere**: rejected. `ccd` on every start (as `ccd.ps1` does in a
Claude home of its own) or a start hook of the claude kit would edit the `~/.claude` of every Linux
and macOS user, who did not ask for it and may use it for a Claude Code on the host.

**A pinned podman version**: rejected; ccd2 would need a release for each podman security fix.
`--podman-version` covers a bad release.

**Excluding by path (`tmutil addexclusion -p`)**: survives deleting the directory, but needs root.

## Consequences

- A new podman major version reaches new users without a test by ccd2.
- A Claude Code installed directly on the Mac shows the status line too.
- Gatekeeper may block the starter on a double-click, as it is a downloaded script; the documented
  way is `bash <starter>` in Terminal.
- The steps for a company network are only tested in simulation (docs/maintainer/development.md has
  a checklist for a real Mac).
