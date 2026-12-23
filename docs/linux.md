# ccd on Linux

This page is about setting `ccd` up on Linux with the easy install. Everything in the
[Guide](guide.md) applies. To set it up by hand instead, see
[Manual Installation](#manual-installation).

- [Easy Install](#easy-install), [Options](#options), [What It Changes](#what-it-changes)
- [Which Systems](#which-systems), [Disk and Backups](#disk-and-backups)
- [Company Networks](#company-networks), [Manual Installation](#manual-installation),
  [Removing It](#removing-it)

## Easy Install

You need Debian 12 or newer, Ubuntu or Kubuntu 24.04 or newer, or
[another system](#which-systems) with podman, and the right to use `sudo` if podman is not
installed yet.

1. Unpack ccd2 into a folder of its own, e.g. `~/tools/ccd2`.

2. Open a terminal and run, as your normal user:

   ```bash
   cd ~/tools/ccd2
   bash homelinux_easyinstall.sh
   ```

   If you got a zip from your company or team with a file like `acme_easyinstall.sh`, run that one
   instead.

3. Open a new terminal, then follow [Your First Project](../README.md#your-first-project).

Finished steps are skipped, so run it again after a failed step and after unpacking a newer ccd2.
Its output also goes to `~/.local/state/ccd2/easy-install.log`.

### Options

`homelinux_easyinstall.sh` runs `lib/linux/easy-install.sh home` and passes options on:

| Option | Meaning |
|--------|---------|
| `--force` | Replace a `site/` with other settings; your changes in it are deleted |
| `--no-build` | Do not build the images; the first `ccd` start does. The firewall is then not checked |

### What It Changes

1. **Packages**: installs what is missing of `podman` and `uidmap` with `apt`, together with the
   packages they recommend. Also `jq` if you already have Claude Code settings, to add the status
   line to them, and `curl` and `openssl` for a company network. If nothing is missing, it does not
   use `sudo`. An installed podman is never upgraded.
2. **Site settings**: checks the site package (an example of `site.examples/`, or `<NAME>/` next to
   `lib/`) and copies it to `site/`, with
   [these rules](admin/site-package.md#what-the-easy-install-does-with-a-package): your own changes
   in `site/` are never overwritten without `--force`.
3. **PATH**: adds a marked block to `~/.bashrc` (zsh: `~/.zshrc`), unless `ccd` already starts this
   copy.
4. **`~/.claude`**: creates it if it is missing, and adds a status line, with the same rules as
   [on a Mac](macos.md#status-line).
5. **podman**: checks that it runs without root, and starts a test container. If your user has no
   subordinate IDs, it stops and shows the command that adds them.
6. **Images**: builds those of the profiles in `profiles=` of `site.conf`, else of `claude-minimal`.
7. **Firewall**: if the site selects a firewall, checks that this kernel supports it. If not, it
   shows how an administrator loads the missing kernel modules.

## Which Systems

The easy install does not ask for the name of your distribution, only for what it can do:

| Your system | What happens |
|-------------|--------------|
| has podman 4.3 or newer | that one is used, on any distribution |
| has no podman, but `apt` offers 4.3 or newer | it is installed: Debian 12, Ubuntu 24.04 and newer, and their relatives |
| `apt` only offers an older one, e.g. Ubuntu 22.04 (podman 3.4) | it stops before it changes anything: upgrade the system first |
| has neither podman nor `apt` | it stops and says what to install |

It adds no package sources of third parties.

## Disk and Backups

podman keeps images, containers and volumes, `/persistent` and the shell history included, in
`~/.local/share/containers`. That can be many GB, and it is part of a backup of your home directory.
Many files there belong to other user IDs, so a backup program that runs as your user cannot read
them all. You can leave the directory out: images can be built again. Back up `/persistent` as
described in [Persistent Storage](guide.md#persistent-storage-persistent).

For ccd's own caches in `~/.cache/ccd2`, see [Caches](guide.md#caches).

## Company Networks

This part was only tested in simulation, not yet on a computer in a real company network. Please
report what does not work.

If the settings of your company name an LLM gateway or a proxy, the easy install also checks the
network, saves the proxy's certificates, and downloads in advance what containers and image builds
need. [Company Networks](admin/company-network.md) for admins has the details.

What it cannot do for you:

- **The system must trust the proxy's CA**: podman downloads images with the certificates of the
  system. On Debian and Ubuntu an administrator adds one (PEM, with the ending `.crt`) with:

  ```bash
  sudo cp proxy-ca.crt /usr/local/share/ca-certificates/
  sudo update-ca-certificates
  ```

- **`apt` must work**: it may need a proxy or an internal mirror. The easy install never changes
  its settings.

- **Proxy variables**: podman uses `HTTPS_PROXY` and the like for its downloads and passes them on
  to containers. If the proxy wants a sign-on, it refuses these downloads (error 407). Then remove
  the variables.

- **Subordinate IDs**: accounts from a company directory (Active Directory, LDAP) often have none.
  The easy install shows an administrator the line to add to `/etc/subuid` and `/etc/subgid`.

- **Without `sudo`** it shows the commands for an administrator. Run it again when they are done.

If a download fails, the easy install warns and goes on. You can copy the cache of another computer
and import it with `bash lib/prepare-offline.sh --import <dir>`, see
[Offline Preparation](admin/company-network.md#offline-preparation).

With a gateway, `ccd` asks for your API token at every start, see [API Token](guide.md#api-token).

## Manual Installation

1. Install podman 4.3 or newer from your distribution. It must work without root:
   `podman info --format '{{.Host.Security.Rootless}}'` shows `true`. You need no docker and no
   compose.

2. Put `ccd` on your PATH, in one of these two ways:

   ```bash
   ln -s ~/tools/ccd2/bin/ccd ~/.local/bin/ccd   # a link in a directory that is on your PATH
   export PATH="$HOME/tools/ccd2/bin:$PATH"      # or this line in ~/.bashrc or ~/.zshrc
   ```

3. Create the directory for the settings and login of Claude Code: `mkdir -p ~/.claude`.

4. Turn the firewall on for all projects. Without this step the agent can reach the whole internet:

   ```bash
   cd ~/tools/ccd2
   cp -r site.examples/home site
   ```

## Removing It

- The `ccd2 PATH` block in `~/.bashrc` or `~/.zshrc`, and the ccd2 folder
- The caches: `~/.cache/ccd2`; the log: `~/.local/state/ccd2`
- All images, containers and volumes of podman, `/persistent` and those that are not from ccd2
  included: `podman system reset`
- The packages: `sudo apt remove podman uidmap`, if nothing else uses them
