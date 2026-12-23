---
keywords: persistent storage, named volume, /persistent
status: accepted
---

# /persistent is one shared named volume

Containers run with `--rm`: everything outside the project and the explicit mounts disappears on
exit. For data that should outlive a container but does not belong in a project, every container
mounts the global named volume `ccd2-persistent` at `/persistent`. The contract pre-creates
`/persistent` owned by `node`, so the fresh volume is writable.

## Considered Options

- **Global named volume** (chosen): zero configuration, no flag.
- **Host bind mount via variable or flag**: browsable from the host, but one more required setting.
- **Bind mount with the named volume as fallback**: more logic in `ccd` than needed.

## Consequences

- Shared read/write by all containers at once: no isolation between projects.
- Not directly browsable from the host. Backup and restore commands are in `docs/guide.md`; they
  need the same `--userns` as ccd (0006).
- Reset with `podman volume rm ccd2-persistent`.
