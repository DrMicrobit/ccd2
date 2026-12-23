---
keywords: podman in podman, nested, rootless, kit podman, ccd2dev, unmask, /dev/net/tun, newuidmap, subuid, podman socket
status: accepted
---

# Podman inside the container is an opt-in kit with rootless podman of its own

An agent that develops ccd2 must run `ccd build` and start containers to check its work. The kit
`podman` gives the container a rootless podman of its own; the profile `ccd2dev` has it, no other.

- The feature `podman` adds two options to `podman run`: `--security-opt unmask=ALL`, as the
  kernel lets inner containers mount `/proc` and `/sys` only if nothing in the outer ones is masked,
  and `--device /dev/net/tun` for pasta. No capability is added.
- `newuidmap` and `newgidmap` have file capabilities instead of the setuid bit. Debian's setuid
  programs write the mapping as root, for which the kernel wants `CAP_SYS_ADMIN`.
- `/etc/subuid` gives `node` the IDs 1 to 999 and 1001 to 65535. The usual range from 100000 is
  not mapped into the container on a Linux host whose user has 65536 IDs.
- Images are in the volume `ccd2-<name>-podman`, with native overlay. Two containers must not write
  to one podman storage, so a required start hook locks the volume and refuses a second container
  of the project.
- Inner containers share the host name of the outer one, and have no cgroups: podman's seccomp
  profile refuses `sethostname`, and there is no systemd.

## Considered Options

- **Rootless podman inside the container** (chosen): what the agent starts stays in its container,
  behind its firewall.
- **The host's podman socket in the container**: little work, but the agent could start containers
  that mount whatever podman can reach (on a Mac also the user's home directory) and that have no
  firewall. That gives up what ccd is for. Paths would not fit either, as podman resolves them on
  the host.
- **`--privileged`**: also works, but turns off seccomp and gives all capabilities and devices of
  the user, without need.
- **A separate virtual machine, reached with SSH**: closest to a real host and well isolated, but
  every developer must set it up and look after it.
- **`fuse-overlayfs` and `/dev/fuse`**: not needed, native overlay works in the volume.
- **Storage that ends with the container**: allows parallel sessions, but every session downloads
  and builds everything again.

## Consequences

- The agent can reach more of the kernel: nested namespaces, mounts and unmasked files in `/proc`
  and `/sys`. Those files belong to the host's root, so `node` cannot write to them. It is a reason
  not to have the kit in profiles for other work.
- Traffic of inner containers and builds leaves through the outer container, so its firewall
  applies. Builds need Docker Hub and Debian, whose addresses change.
- A nested run shows how ccd works on Linux. Podman machines, Windows, SELinux and bind mounts of
  the host need real hosts.
