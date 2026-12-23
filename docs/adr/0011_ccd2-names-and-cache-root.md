---
keywords: ccd2, names, CCD2_CACHE, cache-uv, uv cache, default cache, ~/.cache/ccd2
status: accepted
---

# Everything but the command is named ccd2; one cache root with an override per cache

The project is ccd2 ("ccd squared": Cognitive Collaboration Director via Customisable Container
Decks). The command is `ccd`. Every other identifier has the prefix `ccd2` / `CCD2_`: `ccd2.conf`,
environment variables and build args, image, volume and container names, image labels, `/etc/ccd2`,
scripts in the images.

Host caches shared by all projects have one root, `CCD2_CACHE`, with a subdirectory per cache
(`$CCD2_CACHE/uv`). `CCD2_CACHE_<NAME>` (so far `CCD2_CACHE_UV`) puts one cache elsewhere. Flags
mirror the variables: `--cache`, `--cache-uv`. There are no `ccd2.conf` keys for caches. Without any
setting the root is `~/.cache/ccd2` on Linux and macOS; `ccd.ps1` uses `%LOCALAPPDATA%\ccd2\cache`
(0012).

## Considered Options

**Root plus override per cache** (chosen): one setting is enough for any number of caches, and a
cache can still be on another disk. Rejected: one variable per cache, where each new cache needs
another mandatory setting.

**Flag > environment, specific before general within each** (chosen): the first set of `--cache-uv`,
`uv/` in `--cache`, `CCD2_CACHE_UV`, `uv/` in `CCD2_CACHE`, `uv/` in the default root. Empty counts
as not set. This is the order users expect; `--cache` moves a cache placed by `CCD2_CACHE_UV`, but
only because the user asked for it on this command line. Rejected: specificity before source, where
`CCD2_CACHE_UV` in the shell would make `--cache` ineffective.

**No `ccd2.conf` keys** (chosen): the caches are shared by all projects, so their location belongs
to the machine, not to a project, and a host path does not belong in a file that may be copied to
another machine. Rejected: keys above the environment, against the usual flag > environment >
config; keys below the environment, where they would have no effect for anyone with `CCD2_CACHE` in
the shell startup file.

**Default `~/.cache/ccd2`** (chosen): the first run works without settings, like the images and the
`ccd2-*` volumes, which also land in podman's storage unasked. Below `$HOME` it is shared with
podman machine on macOS. Rejected:

- *No default, ccd stops*: nothing lands on a disk the user did not choose, but the profiles with
  Python do not start on a fresh machine.
- *`$XDG_CACHE_HOME/ccd2`*: the variable can differ between terminals (Flatpak and Snap apps set
  their own); the location must be stable, as `.venv`s link into the uv cache.
- *`~/Library/Caches/ccd2` on macOS*: not in Time Machine, but macOS may purge it, which breaks the
  `.venv`s.
- *`~/.local/share/ccd2`*: safe from cache cleaners, but not the place for a cache.
- *The host's `~/.cache/uv`*: agents could change what the host's own uv installs from.
- *A named volume*: no host path at all, but lost with `podman machine rm`, inside the VM's disk,
  and hard to fill for offline use or to look into.

**One notice, when ccd creates a cache directory in the default root** (chosen): it comes before the
first download, while the cache can still be moved without breaking a `.venv`, and needs no state.
Rejected: a warning at every start, which is soon ignored; at `ccd init`, which is per project while
the cache is per machine; whenever the cache is below `$HOME`, which is the recommended place on
macOS.

## Consequences

- Only profiles with the feature `uv` use a uv cache directory.
- A variable that is lost or misspelled selects the default location; `.venv`s linking into the
  other one then dangle. The notice tells, but only the first time.
- A new cache needs an option, a `resolve_cache <name>` call and a feature that mounts it;
  `CCD2_CACHE` users need to change nothing.
- A project can't pin its own cache directory; `cache=` and `cache-<name>=` are refused with a hint
  to `CCD2_CACHE`.
