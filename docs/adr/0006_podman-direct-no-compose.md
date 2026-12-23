---
keywords: podman, rootless, compose, userns keep-id, docker
status: accepted
---

# ccd runs rootless podman directly; no compose, no docker

`ccd` calls `podman build` and `podman run` itself and holds all run options. Hosts: Linux
(rootless), macOS and Windows (podman machine, rootless by default).

## Considered Options

- **podman build/run directly** (chosen): nothing extra to install, identical on all hosts, a
  PowerShell port can mirror it one to one.
- **podman-compose**: puts containers in a pod by default (`run -p` then fails), names images
  differently than Docker Compose, unreliable `run --build`.
- **`podman compose` with docker-compose as provider**: needs docker-compose plus the podman API
  socket on every host.
- **docker as a second engine**: two code paths, as docker lacks podman-only flags ccd relies on
  (keep-id).

## Consequences

- `--userns=keep-id:uid=1000,gid=1000` (podman >= 4.3) maps the host user to `node`, so bind mounts
  are writable and new files belong to the host user. Rootful podman does not support keep-id.
- Any manual podman command on the ccd volumes (backup, restore) must use the same `--userns`, or
  file owners won't match.
- `--security-opt label=disable` instead of `:z` relabelling (SELinux hosts). `AUDIT_WRITE` is added
  for sudo, as it is not in podman's default capabilities.
- podman refuses missing bind sources: `~/.claude` must exist (with the feature `claude`),
  `~/.gitconfig` is mounted only if present.
- Image names are fully qualified (`docker.io/library/...`), and Dockerfiles use no heredocs
  (buildah < 1.33).
