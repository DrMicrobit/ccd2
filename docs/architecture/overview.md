# ADR Overview

ADRs state what holds now. Numbers are never reused: a missing number is a decision that no longer
exists or was merged into another ADR.

| ADR | Title | Status |
|-----|-------|--------|
| [0003](../adr/0003_claude-kit-shared-install.md) | Claude Code is a kit; its install lives in a shared volume | accepted |
| [0004](../adr/0004_shared-persistent-volume.md) | /persistent is one shared named volume | accepted |
| [0005](../adr/0005_shared-playwright-browsers-volume.md) | Playwright browsers live in one shared named volume; only system libraries are baked in | accepted |
| [0006](../adr/0006_podman-direct-no-compose.md) | ccd runs rootless podman directly; no compose, no docker | accepted |
| [0009](../adr/0009_project-homes.md) | Project homes: settings outside the mount, project at `/workspace/<dir>` | accepted |
| [0010](../adr/0010_cores-kits-profiles.md) | Cores, kits and profiles: a composable container setup | accepted |
| [0011](../adr/0011_ccd2-names-and-cache-root.md) | Everything but the command is named ccd2; one cache root with an override per cache | accepted |
| [0012](../adr/0012_powershell-launcher-for-windows.md) | A PowerShell launcher for Windows mirrors ccd; the host prepares what image builds cannot download | accepted |
| [0013](../adr/0013_extra-ca-certificates-at-run-time.md) | Extra CA certificates are trusted at run time, without root, and in builds by kits that opt in | accepted |
| [0014](../adr/0014_firewall-profiles-and-capability-drop.md) | Firewall profiles load at start, and node drops launcher capabilities | accepted |
| [0015](../adr/0015_kit-fetch-runs.md) | A kit's downloads that a firewall cannot allow run in a throwaway container without firewall | accepted |
| [0016](../adr/0016_macos-easy-install.md) | The macOS easy install is a bash script on top of ccd and installs podman's own package | accepted |
| [0017](../adr/0017_linux-easy-install.md) | The Linux easy install shares its code with the macOS one and installs the distribution's podman | accepted |
| [0018](../adr/0018_nested-podman-kit.md) | Podman inside the container is an opt-in kit with rootless podman of its own | accepted |
