# Developing ccd

`ccd` is split into small functions with a `main` entry point; it can be sourced
without running anything. The tests source it and call those functions, and run
`main` against a stub `podman`, so they need neither podman nor a container:

```bash
bash lib/tests/ccd_test.sh           # exit status 0 = all passed
shellcheck -x bin/ccd lib/tests/ccd_test.sh
```

The easy installs of macOS ([ADR 0016](../adr/0016_macos-easy-install.md)) and Linux
([ADR 0017](../adr/0017_linux-easy-install.md)) source `ccd` too, through their shared part
`lib/easy-install-common.sh`. Their tests run on Linux with stubs for podman and the tools of the
system. The macOS suite also covers the shared part, so run both after changing that:

```bash
bash lib/tests/macos_easy_install_test.sh
bash lib/tests/linux_easy_install_test.sh
shellcheck -x lib/macos/easy-install.sh lib/linux/easy-install.sh lib/tests/*_easy_install_test.sh \
    *_easyinstall.command *_easyinstall.sh
```

So does `lib/prepare-offline.sh`, which the easy installs source. Its tests talk to a TLS server
with a throwaway CA (`openssl s_server`):

```bash
bash lib/tests/prepare_offline_test.sh
shellcheck -x lib/prepare-offline.sh lib/tests/prepare_offline_test.sh
```

All of them must keep working on bash 3.2 (macOS), see the notes at the top of the script. So must
Claude Code's status line, which the Windows launcher and these easy installs copy into the Claude
home:

```bash
bash lib/tests/statusline_test.sh
shellcheck -x lib/claude/statusline.sh lib/tests/statusline_test.sh
```

These five suites run what they test with the bash in `TEST_BASH` (an absolute path; they stop if
it is not there) and name its version at the end. The profile `scriptdev` has a bash 3.2 built from
Apple's source:

```bash
TEST_BASH=/usr/local/bin/bash-3.2 bash lib/tests/ccd_test.sh
```

That covers the shell, not macOS's BSD tools (`sed`, `date`, `stat`, `readlink`). Now and then, run
the suites on a Mac, with `TEST_BASH=/bin/bash`.

The profile `ccd2dev` is `scriptdev` with
[podman inside the container](../guide.md#podman-inside-the-container). There,
`bin/ccd build <profile>` checks a changed Dockerfile, and `bin/ccd <project-home>` starts the
result. This is ccd on Linux: podman machines (macOS, Windows) and SELinux still need a real host.

Output fits 80 columns (`WRAP_WIDTH`), so tests check it. Help text is wrapped by hand; text
from conf files (descriptions in the banner and in `ccd profiles`) goes through `wrap_text` /
`print_entry` (`Format-Wrapped` / `Write-Entry` in `ccd.ps1`).

`ccd.ps1` (Windows, [ADR 0012](../adr/0012_powershell-launcher-for-windows.md)) mirrors `ccd`. A
change to names, `ccd2.conf` or config keys, features or fingerprints (`step_hash`) goes into
both. The bash tests check its shared constants and that it is ASCII without CR (Windows
PowerShell 5.1 reads it in the ANSI code page), and run `lib/tests/ccd_ps1_test.ps1` (functions that
need no podman) when `pwsh` is installed. Run the rest on Windows, e.g. `ccd build claude-minimal`
must give the same image tags there as on Linux.

Markdown is checked with [rumdl](https://github.com/rvben/rumdl) (settings in `.rumdl.toml`):

```bash
rumdl check .
```

The rules for changing code are in [`AGENTS.md`](../../AGENTS.md), those for documentation in
[Writing Documentation](writing.md), for people as well as for agents; the decisions behind them are
in the [ADRs](../architecture/overview.md).

## Files

The header of each script says what it does in detail.

| Path | What it is |
|------|------------|
| `bin/ccd`, `bin/ccd.cmd` | What goes on PATH: the launcher for Linux and macOS, and the Windows shim that starts `lib/windows/ccd.ps1` |
| `lib/contract/`, `lib/cores/`, `lib/kits/`, `lib/profiles/` | What the images are built from, see [Customising](../customising.md#cores-kits-and-profiles) |
| `lib/prepare-offline.sh` | Fills the cache on macOS and Linux, see [Offline Preparation](../admin/company-network.md#offline-preparation); sources `bin/ccd` |
| `lib/easy-install-common.sh` | What the easy installs of macOS and Linux share; lists what each of them must define; sources `lib/prepare-offline.sh` |
| `lib/macos/easy-install.sh` | First-time setup on a Mac, see [Easy Install](../macos.md#easy-install) |
| `lib/linux/easy-install.sh` | First-time setup on Linux, see [Easy Install](../linux.md#easy-install) |
| `lib/claude/statusline.sh` | Claude Code's status line, see [Status Line](../macos.md#status-line); copied into the Claude home, so in no image |
| `lib/windows/ccd.ps1` | The Windows launcher, see [ccd on Windows](../windows.md) |
| `lib/windows/easy-install.ps1` | First-time setup on Windows, see [Easy Install](../windows.md#easy-install); runs the next two as child processes |
| `lib/windows/install-podman.ps1` | WSL, podman and its machine; exit status 3010: restart Windows first |
| `lib/windows/prepare-offline.ps1` | Fills the cache on Windows, see [Offline Preparation](../admin/company-network.md#offline-preparation) |
| `lib/windows/test-build-network.ps1` | One-off check of what containers, builds and the host can download, see [Checking the Network](../admin/company-network.md#checking-the-network) |
| `homewindows_easyinstall.cmd`, `homemac_easyinstall.command`, `homelinux_easyinstall.sh` | Starters of the easy installs for the example site `home`; those of other site packages are written by `Get-ShimText` in `easy-install.ps1` and by `shim_text`, `mac_shim_text` and `linux_shim_text` in `make-dist.sh` |
| `site.examples/` | Example sites to copy to the git-ignored `site/`; a site with a `TEMPLATE` file must be filled in first |
| `lib/make-dist.sh` | Packs a zip, see [Packaging](#packaging) |
| `lib/tests/` | The tests above |

The other Windows scripts dot-source `ccd.ps1`, so their script-scope variables share one namespace
with it, and PowerShell does not distinguish upper and lower case in names.

## Company Network on a Mac

The tests replace what only a Mac has. After changing the steps for a company network, check these
on a real one. [mitmproxy](https://mitmproxy.org) can play the TLS-inspecting proxy: run it, and add
its CA (`~/.mitmproxy/mitmproxy-ca-cert.pem`) to the System keychain as trusted.

1. `man security`: `verify-cert` still has `-c`, `-p ssl`, `-n <host>` and `-L`.
2. With the Mac's traffic going through mitmproxy,
   `bash lib/prepare-offline.sh --cache /tmp/c --ca-host github.com` saves mitmproxy's CA. After
   removing its trust in Keychain Access, the same command saves nothing and says why.
3. A site package with `ca-host=` and a gateway (any HTTPS server that answers 401 to a wrong
   token): the easy install ends without warnings, and `curl`, `git` and `claude --version` work in
   a container. With a wrong token, `ccd` stops at once.
4. A new podman machine pulls an image through mitmproxy. This needs a Mac without a machine:
   `podman machine rm` deletes all volumes, `/persistent` included.
5. `bash lib/prepare-offline.sh --cache /tmp/c` downloads Claude Code for arm64 and pulls the base
   images; behind a proxy with sign-on, `--proxy <url>` works with a ticket in `klist`.
6. Installing `home` again changes nothing.

## Easy Install on Real Linux Systems

The tests replace `apt`, `sudo`, podman, AppArmor and the kernel. After changing how packages,
podman or the firewall check work, try the easy install in fresh virtual machines:

1. Debian 12 and the newest Debian, Kubuntu or Ubuntu 24.04 and the newest LTS: `bash
   homelinux_easyinstall.sh` ends without warnings. In a new terminal, `ccd init` and `ccd` start
   Claude Code, and the banner shows the `home` firewall.
2. A second run asks for no password and changes nothing.
3. Ubuntu 22.04 is refused, with podman's version, before any password.
4. Debian with a root password set at the installation: your user may not use `sudo`, and the
   command shown for root works.
5. After removing your user from `/etc/subuid` and `/etc/subgid`: the script stops, and the
   commands it shows repair it.

## Packaging

`lib/make-dist.sh` (Linux, macOS; needs only git) packs a zip to hand out, e.g. to users
of the easy install on Windows ([site packages](../admin/site-package.md)),
[macOS](../macos.md#easy-install) and [Linux](../linux.md#easy-install):

```bash
lib/make-dist.sh                       # dist/ccd2-<version>.zip
lib/make-dist.sh --site ACME           # + ACME/, acme_easyinstall.cmd, .command and .sh (if missing)
lib/make-dist.sh --add site            # + a ready site/ for Linux and macOS users
lib/make-dist.sh --release             # a release, see Releases below
bash lib/tests/make-dist_test.sh
```

The zip holds the files of a commit (`--ref`, default `HEAD`; uncommitted changes are not packed,
with a warning) under `ccd2/`, without what only developing ccd2 needs: `export-ignore` in
`.gitattributes` (`.claude/`, `AGENTS.md`, the tool configs, `lib/tests/`, `make-dist.sh`), which
also applies to any other `git archive`. That is the `.gitattributes` of the commit: commit a change
to it before packing (the script warns while the clone's differs). Site files are git-ignored, so
only those named with `--site` or `--add` go in; nothing is picked up by itself, so a builder's own
`site/` never ends up in someone else's zip. A site package (and an added `site/`) is checked as the
easy install does: `site.conf`, at least one firewall profile, no `TEMPLATE`, no `example.com`
outside comments. Every file must be LF and `bin/ccd` executable. Site files go into a throwaway
index and object store, never into the clone's `.git`; `dist/` is git-ignored.

The zip's `lib/VERSION` holds its version, `git describe` of the commit without the `v` (only
release tags count): `0.2.0` on a release tag, `0.2.0-3-gabc1234` three commits later.
`ccd --version` shows it; in a clone, which has no `lib/VERSION` (git-ignored, refused when
committed), it asks `git describe` itself. The file is outside the fingerprinted directories
(`contract/`, `cores/`, `kits/`, `profiles/`), so a new version rebuilds no image; keep it there.

## Releases

Releases are tagged `vMAJOR.MINOR.PATCH`, always three numbers without leading zeros (`v0.2.0`,
never `v0.2`), with an annotated tag on a commit of `main`. The version is about what users and
their projects rely on:

- the command line of `ccd` and `ccd.ps1`, the keys of `ccd2.conf`, the site package format
  (`site.conf`, `firewall/*.conf`, `TEMPLATE`, the starters `.cmd`, `.command` and `.sh`)
- profile names and what they are for, the keys of `kit.conf` and `profile.conf`
- what projects see in the container: `/workspace/<dir>`, `/persistent`, the user `node`
  (1000:1000), the `CCD2_*` and CA variables
- names that hold data: volumes, the cache layout, the Claude home (renaming one loses data)

Not part of it: Dockerfile internals, function names, image tags, and Claude Code, which updates
itself in its shared volume.

A change is *breaking* when users must act: something above removed or renamed, a changed default
with high impact on daily work, or a tool in a profile updated in a way projects notice (e.g. a new
Node.js or Python version). It is a `feat!:` commit, with the upgrade steps in its body. While the
version is `0.x`, a breaking change raises the minor version (`0.2.4` → `0.3.0`), everything else
the patch version. From `1.0.0` on: breaking → major, `feat:` → minor, everything else → patch.

To release:

```bash
bash lib/tests/ccd_test.sh && bash lib/tests/make-dist_test.sh \
    && bash lib/tests/macos_easy_install_test.sh && bash lib/tests/linux_easy_install_test.sh \
    && bash lib/tests/prepare_offline_test.sh && bash lib/tests/statusline_test.sh
shellcheck -x bin/ccd lib/make-dist.sh lib/prepare-offline.sh lib/claude/*.sh lib/macos/*.sh lib/linux/*.sh lib/tests/*.sh *_easyinstall.command *_easyinstall.sh
git tag -a v0.3.0 -m 'ccd2 0.3.0'      # on main, everything committed
lib/make-dist.sh --release             # dist/ccd2-v0.3.0.zip; also with --site, --add
git push origin main v0.3.0
```

`--release` refuses a commit without exactly one such tag, a lightweight tag, a commit not on
`main` and uncommitted changes. A tag is never moved once its zip is out: a mistake is fixed in
the next patch release.
