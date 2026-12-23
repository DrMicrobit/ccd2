---
keywords: project home, ccd2.conf, dir=, ccd init, CCD2_PROJECT_DIR
status: accepted
---

# Project homes: settings outside the mount, project at `/workspace/<dir>`

The argument to `ccd` is a *project home*: a host directory with `ccd2.conf` (settings) and a
project directory `<home>/<dir>`. Only the latter is mounted, at `/workspace/<dir>`. `<dir>` is
`dir=` from `ccd2.conf`, else the home's own name (`myapp/myapp`). A project remembers its setup,
and the container cannot change it.

## Decisions and considered options

**Settings in a home, outside the mounted directory** (chosen). An agent can write to the project.
If the settings lived there, it could widen its own sandbox on the next start (extra mounts, another
profile). Rejected: a file in the project directory (for that reason); a host-side state file keyed
by path (lost when the directory moves, invisible). A directory without `ccd2.conf` is refused,
rather than mounting it whole.

**`key=value`, parsed, not sourced** (chosen), with the same syntax for `ccd2.conf`, `profile.conf`,
`kit.conf` and `core.conf`. Layers in build order (0010), then `ccd2.conf`: scalars are overridden,
lists (`features`, `volume`, `env`, `mount`) appended. Unknown keys are errors. Profile:
`--profile` > `ccd2.conf` > default. Scalar flags win over `ccd2.conf` for a run; only `--profile`
is written back. `volume=` only takes named volumes; host directories are mounted with `mount=`
(read-only unless `:rw`). Rejected:

- a sourced bash fragment: it runs code, can't be ported to a PowerShell launcher, and ccd could not
  safely rewrite `profile=`;
- `devcontainer.json`: only a confusing subset would be supported, and parsing JSON in bash 3.2 is
  painful;
- run options as image labels: awkward to edit.

**Project directory named like the home by default** (chosen): no setting needed, a clone keeps the
repo name, and moving a home keeps it working. Rejected: a fixed name such as `<home>/workspace`,
which says nothing about the project.

**`dir=` for another name** (chosen), e.g. `100_foo` (for sorting) holding `foo`; `ccd init --dir`
writes it. It names host directory and mount alike, so both show the same name. Rejected: changing
only the mount; adopting the only subdirectory on `ccd init` (a project whose only entry is `src/`
would become a home by mistake).

**Mounted at `/workspace/<dir>`** (chosen): no collisions, the basename stays `<dir>` (uv/npm init,
prompt, window title), and Claude Code, which keys sessions and memory by working directory, gets
one key per project (`-workspace-<dir>`). Rejected:

- `/workspace`: all projects would share Claude Code's memory;
- `/<dir>`: collides with system and ccd paths (`/lib`, `/tmp`, `/persistent`);
- `/workspace_<dir>`: the basename carries the prefix.

**`<dir>` is literal, names are sanitized** (chosen): `My App` is at `/workspace/My App`. Volumes
and containers use `name=` > `dir=` > home name, sanitized, so `name=` renames volumes but not the
mount. Volumes follow `dir=` so that prompt, volumes and mount show one name. `<dir>` must be one
path component without `:` (`podman -v` splits on it), see `check_dir_name`.

**`CCD2_PROJECT_DIR`** holds the container path, which is also the working directory. Scripts in
images use it instead of a fixed path.

**`.venv` ownership via a helper without arguments** (chosen): `sudo /usr/local/bin/ccd2-chown-venv`
changes only `/workspace/*/.venv` directories that are mount points, with no symlink in the path.
Rejected: a sudoers wildcard, which would also match spaces and `/`, i.e. other arguments and paths.

**`ccd init` guards against mistakes**: without `--dir` it refuses a directory that holds more than
`<name of home>/`, as that may itself be a project (which often has a package directory of its own
name; the container would see only the package). With `--dir` the user named the project directory,
so other entries are fine. This is not a security boundary: only `<home>/<dir>` is ever mounted, and
starting a container never checks the rest.

## Consequences

- Renaming a home without `dir=` means renaming its project directory, and changes volumes and the
  Claude Code key. With `dir=` it changes nothing.
- Setting `dir=` in an existing home switches to new, empty volumes (shell history, `.venv`);
  `name=<old name>` keeps the old ones.
- Homes with the same `<dir>` share volumes unless one sets `name=`, and Claude Code sessions and
  memory whatever `name=` says.
- `--mount` directories are mounted next to the project (`/workspace/<dirname>`), not inside it: a
  mount inside the project would make podman create an empty mount point in the host project tree,
  and git, linters and the agent's searches would treat it as part of the project. Claude Code sees
  them as outside its working directory (`/add-dir` or `permissions.additionalDirectories`). A
  `<dirname>` of the project directory or of another mount is refused.
- `:rw` of the project home or a directory containing it is refused, so the settings stay out of the
  container's reach; read-only is allowed.
