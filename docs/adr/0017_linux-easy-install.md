---
keywords: linux, debian, ubuntu, kubuntu, easy install, easy-install-common.sh, apt, podman, uidmap, subuid, subgid, apparmor, nftables, kernel modules, deb
status: accepted
---

# The Linux easy install shares its code with the macOS one and installs the distribution's podman

`lib/linux/easy-install.sh` sets up ccd2 on Linux from the site packages of the other easy installs
(0012, 0016): packages, site settings, PATH, status line, images. What it has in common with macOS
is in `lib/easy-install-common.sh`: options, site packages, the rules for `site/`, PATH, company
network, status line and the order of the steps. The script of each platform defines the
`platform_*` functions that file lists. It is started by a `<name>_easyinstall.sh` per site package
(`homelinux_easyinstall.sh` for `home`; `make-dist.sh --site` writes the others).

- **By capability, not by name**: any podman >= 4.3 is used, on any distribution. A missing one is
  installed with `apt` if its candidate is new enough; that covers Debian, Ubuntu and their
  relatives without a list of names. The candidate is checked before `sudo` asks for a password, so
  an Ubuntu 22.04 (podman 3.4) is refused with nothing changed.
- **`apt-get --install-recommends`, and `uidmap` by name**: podman only recommends what it needs
  without root (`uidmap`, `passt` or `slirp4netns`), and a system can have recommended packages
  switched off.
- **`apt-get update` may fail**: any broken third-party source makes it fail. The script goes on
  with the lists that are there.
- **Subordinate IDs** are checked with `podman unshare`, not in `/etc/subuid`: they can also come
  from a directory (sssd). If they are missing, the script shows the command with a free range, but
  does not change the files: which ranges a company gives out is not its decision, and
  `podman system migrate` stops running containers.
- **The firewall is tried out**: a container without root cannot load kernel modules (0014), and
  which ones are there depends on the host's kernel. The script loads rules like those of
  `init-firewall.sh` in a container of the built image and only warns on failure.
- **Company network**: podman uses the trust store of the host, so there is nothing like
  `--import-native-ca` (0016). `apt`'s settings are left to the administrator.

## Considered Options

**Form**:

- *A shared file and a thin script per platform* (chosen): one bash copy of the rules for site
  packages, and each platform's file is short. The tests for macOS cover the shared part.
- *A script of its own, copied from macOS*: a third copy of those rules, next to `easy-install.ps1`.
- *One script that asks `uname`*, as `prepare-offline.sh` does: podman, its machine and backups
  differ completely, so most of the script would be conditions.
- *A `.deb`*: `Depends: podman (>= 4.3)` is elegant, but PATH, `~/.claude` and images are per user,
  so a setup script would still be needed; `site/` would lie in a directory of root's, and every
  site package would need a build of its own.
- *Only documentation*: nearly enough at home, but it finds none of the problems above, and company
  zips would have no starter for Linux.

**podman from a third party on old systems** (Ubuntu 22.04): rejected. ccd2 would recommend packages
that run as root and that neither it nor the distribution maintains.

**Refusing other distributions**: rejected; ccd itself runs on them, only the installation of
packages is particular to `apt`.

## Consequences

- A change to the shared part affects macOS too: run both test suites.
- The podman version differs between systems, from 4.3 (Debian 12) on. ccd has to keep working with
  all of them.
- `apt`, AppArmor and the kernel are only stubs in the tests: docs/maintainer/development.md
  has a checklist
  for real systems.
- The steps for a company network are only tested in simulation.
