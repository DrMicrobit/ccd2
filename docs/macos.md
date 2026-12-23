# ccd on macOS

On a Mac you use the same `ccd` as on Linux; everything in the [Guide](guide.md) applies. This page
is about setting it up, and about what the podman machine means for your disk and backups.

- [Easy Install](#easy-install), [Options](#options), [What It Changes](#what-it-changes),
  [Status Line](#status-line)
- [Backups (Time Machine)](#backups-time-machine)
- [Company Networks](#company-networks), [Manual Installation](#manual-installation),
  [Removing It](#removing-it)

## Easy Install

You need a Mac with Apple silicon (podman 6 no longer supports Intel Macs) and, unless podman is
already installed, an administrator password.

1. Unpack ccd2 into a folder below your home directory, e.g. `~/tools/ccd2`. Not into iCloud Drive
   or another cloud folder, and better not into Desktop or Documents, which iCloud may sync:
   podman cannot read files that are only in the cloud.

2. Open Terminal and run:

   ```bash
   cd ~/tools/ccd2
   bash homemac_easyinstall.command
   ```

   If you got a zip from your company or team with a file like `acme_easyinstall.command`, run
   that one instead.

3. Open a new terminal, then follow [Your First Project](../README.md#your-first-project).

Start it from Terminal as shown, not with a double-click: macOS may refuse to open a script that
was downloaded.

Finished steps are skipped, so run it again after a failed step and after unpacking a newer ccd2.
Its output also goes to `~/.local/state/ccd2/easy-install.log`.

### Options

`homemac_easyinstall.command` runs `lib/macos/easy-install.sh home` and passes options on:

| Option | Meaning |
|--------|---------|
| `--force` | Replace a `site/` with other settings; your changes in it are deleted |
| `--no-build` | Do not build the images; the first `ccd` start does |
| `--keep-in-backup` | Do not exclude anything from Time Machine, see [below](#backups-time-machine) |
| `--podman-version X.Y.Z` | Install this podman instead of the newest one, e.g. if that needs a newer macOS |

### What It Changes

1. **Site settings**: checks the site package (an example of `site.examples/`, or `<NAME>/` next to
   `lib/`) and copies it to `site/`, with
   [these rules](admin/site-package.md#what-the-easy-install-does-with-a-package): your own changes
   in `site/` are never overwritten without `--force`.
2. **PATH**: adds a marked block to `~/.zshrc` (bash: `~/.bash_profile`, or the file you have
   instead), unless `ccd` already starts this copy.
3. **`~/.claude`**: creates it if it is missing, and adds a [status line](#status-line).
4. **podman**: keeps an installed podman (4.3 or newer). Otherwise it downloads the newest installer
   package of the podman project, checks its checksum and signature and installs it.
5. **podman machine** (the Linux VM the containers run in): keeps an existing one as it is and only
   starts it if it is stopped. Otherwise it creates one with 4 GiB of memory, or more if a profile
   of the site asks for it.
6. **Time Machine**: excludes a machine it created, and ccd's cache, from backups.
7. **Images**: builds those of the profiles in `profiles=` of `site.conf`, else of `claude-minimal`.

### Status Line

The easy install gives Claude Code a status line with model, context use, tokens, cost, directory
and git branch: it copies `statusline.sh` to `~/.claude` and adds a `statusLine` entry to
`~/.claude/settings.json`. Your other settings stay, and the old file is kept as
`settings.json.bak-<time>`. If you already have a `statusLine` entry, nothing changes.

`~/.claude` is shared with a Claude Code installed directly on the Mac, so that one shows the status
line too. It needs `jq`, which all profiles with Claude Code have; without it the line says so.

To remove it, delete the `statusLine` entry but keep `statusline.sh`: then running the easy install
again does not bring it back. To get the version of a newer ccd2, delete `statusline.sh` and the
entry, then run the easy install again.

## Backups (Time Machine)

The podman machine keeps everything in one large disk file, which changes with every use, so Time
Machine would copy many GB again and again. The easy install therefore excludes:

- `~/.local/share/containers/podman/machine`: the machine's disk (images, containers, volumes) and
  the machine images podman downloaded
- `~/.cache/ccd2`: ccd's [caches](guide.md#caches), unless `CCD2_CACHE` puts them elsewhere

It does so only when it creates the machine. If you already had one, it prints the commands and
leaves the decision to you:

```bash
tmutil addexclusion ~/.local/share/containers/podman/machine ~/.cache/ccd2
tmutil isexcluded ~/.local/share/containers/podman/machine ~/.cache/ccd2       # check
tmutil removeexclusion ~/.local/share/containers/podman/machine ~/.cache/ccd2  # undo
```

**What you lose:** the named volumes are in the machine's disk, so `/persistent`, the shell
history and Playwright's browsers are not backed up. Your projects, `ccd2.conf` and `~/.claude`
are normal files on the Mac and still are. Back up `/persistent` yourself if it holds anything you
need: [Persistent Storage](guide.md#persistent-storage-persistent).

The exclusion belongs to the directory: after `podman machine reset`, which deletes it, it is gone.
The easy install sets it again when it creates the next machine.

After restoring a Mac from a backup, podman may still know a machine whose disk was not backed up.
Remove it with `podman machine rm`, then run the easy install again.

## Company Networks

This part was only tested in simulation, not yet on a Mac in a real company network. Please report
what does not work.

If the settings of your company name an LLM gateway or a proxy, the easy install also checks the
network, saves the proxy's certificates, and downloads in advance what containers and image builds
need. [Company Networks](admin/company-network.md) for admins has the details. This is special on a
Mac:

- **Certificates of the podman machine**: the machine downloads the images itself. A new machine
  trusts what the Mac trusts (`--import-native-ca`, podman 6.0 or newer). An existing machine is not
  changed. If it fails with certificate errors, run this, which stops all running containers:

  ```bash
  podman machine stop
  podman machine set --import-native-ca
  podman machine start
  ```

- **Proxy variables**: podman passes `HTTPS_PROXY` and the like into its machine. A proxy that wants
  a sign-on refuses every download there (error 407). Then remove the variables and restart the
  machine.

- **Installing podman**: the easy install downloads it through the proxy of your site if there is no
  direct connection, with the Mac's sign-on (Kerberos: `klist` must list a ticket). Without
  administrator rights or a way to GitHub, have podman installed by whoever manages the Mac, then
  run the easy install again.

- **Files from another computer**: if a download fails, the easy install warns and goes on. You can
  copy the cache of another computer and import it, also from Windows:

  ```bash
  bash lib/prepare-offline.sh --import <dir>
  ```

  How to prepare such a cache for a Mac:
  [Offline Preparation](admin/company-network.md#offline-preparation).

With a gateway, `ccd` asks for your API token at every start, see [API Token](guide.md#api-token).

## Manual Installation

1. Install podman 4.3 or newer, then create its machine:

   ```bash
   podman machine init
   podman machine start
   ```

   Keep the machine rootless, which is the default. Later, `ccd` starts the default machine itself
   if it is stopped.

2. Do steps 2 to 4 of [Manual Installation](linux.md#manual-installation) on Linux. They are the
   same on a Mac; the file for the `export` line is `~/.zshrc`.

The podman machine sees only some directories of the Mac, by default your home directory. Keep
project homes, `--mount` directories and the caches there.

## Removing It

- The `ccd2 PATH` block in `~/.zshrc`, and the ccd2 folder
- The machine with all images and volumes, `/persistent` included: `podman machine rm`
- The caches: `~/.cache/ccd2`; the log: `~/.local/state/ccd2`
