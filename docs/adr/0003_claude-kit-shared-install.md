---
keywords: claude code, claude kit, named volume, start hook, update-claude
status: accepted
---

# Claude Code is a kit; its install lives in a shared volume

Claude Code is a tool, so it is a kit (`claude`, see 0010), not part of the contract. The native
install (~280 MB per version) is not in the image: it lives in the global named volume
`ccd2-claude-install`, mounted at `~/.local/share/claude` in every container with the feature
`claude`. One copy on disk serves all projects, updates persist, and updating needs no image
rebuild.

- The kit has the start hook `10-claude.sh`, the mount points (owned by `node`, as fresh volumes
  take over their ownership), the host-user `.claude` symlink, curl, ca-certificates, procps (Claude
  Code calls `ps`) and the `ccy` alias. It installs only those packages the image lacks, so on a
  core that has them all it builds without network.
- The start hook recreates the `~/.local/bin/claude` symlink to the newest version in the volume. If
  a directory of release tarballs is mounted at `/opt/ccd2/cache/claude-code`
  (`CCD2_CLAUDE_OFFLINE_DIR`; both launchers mount `claude-code/` of the cache root, see 0012), it
  first puts the newest one into the volume, unless that version is there. It runs the official
  installer only when the volume is still empty.
- The feature adds the host's `~/.claude` (credentials, read/write), `CLAUDE_CONFIG_DIR`, and the
  volumes `ccd2-claude-install` and `ccd2-claude-state`. The latter shares the updater's locks and
  holds the hook's `flock` file, so concurrent starts don't install twice. It must be a feature, as
  `volume=` only takes named volumes.
- `ccd --update-claude` sets `CCD2_UPDATE_CLAUDE=1`, and the hook runs `claude update`. Without the
  feature it is an error (no fallbacks, see 0010).
- `HOST_USER` is passed only to kits with the feature `claude`: podman warns about build args a
  build doesn't use.
- Profiles list the kit last, so a change to it rebuilds little.

## Considered Options

- **Baked into the image**: every image keeps its own, soon stale copy; updates made in a `--rm`
  container are lost; updating means rebuilding all images.
- **Bind-mount the host's binary**: the host may be macOS or another architecture.
- **Install at every start**: a 280 MB download per container.
- **Feature only, setup in the contract**: a home could switch it on without another profile, but
  every container would carry Claude code, curl and the credentials mount, including those that have
  no use for it.
- **A `kit.conf` key for host bind mounts** (no code per agent in ccd): kits could then mount any
  host path. To be looked at again with a second agent.
- **`agent=` as a concept next to core, kit and profile**: too much for one agent.

## Consequences

- The first start after creating or removing the volume needs network, or a mounted offline tarball.
  The firewall doesn't get in the way of this or of `--update-claude`: its start hook runs after the
  claude kit's (see 0014).
- All containers run the same version. A running container keeps its binary until it restarts.
- Profiles without the kit have no `claude` and no `~/.claude` mount. Adding or removing it takes
  another profile, as for any kit.
- ccd itself knows the feature, `--update-claude` and the check that `~/.claude` exists.
- Reset with `podman volume rm ccd2-claude-install ccd2-claude-state`.
