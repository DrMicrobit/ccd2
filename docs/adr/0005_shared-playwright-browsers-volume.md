---
keywords: playwright, chromium, headless browser, named volume, /ms-playwright
status: accepted
---

# Playwright browsers live in one shared named volume; only system libraries are baked in

The kit `playwright` installs Chromium's system libraries
(`npx playwright@<PLAYWRIGHT_VERSION> install-deps chromium`, as root). The browser binaries are not
in the image: `PLAYWRIGHT_BROWSERS_PATH=/ms-playwright` is the global named volume
`ccd2-playwright`, mounted by the feature `playwright`. Projects pin different Playwright versions,
each needs its own browser, and downloads into a `--rm` container would be lost. The kit pre-creates
`/ms-playwright` owned by `node`, so the fresh volume is writable without root.

## Considered Options

- **Shared named volume, libraries baked** (chosen): one copy per Playwright version on disk, shared
  by all containers and kept.
- **Bake the browser into the image**: works offline right away, but the image grows by 150-300 MB
  and other versions download again after every restart.
- **Both**: podman seeds an empty named volume from the image once; from then on the volume hides
  the baked copy, so a new pin never reaches it.
- **Hand-maintained apt list instead of `install-deps`**: `install-deps` knows the package names per
  distribution (e.g. trixie's `libasound2t64`) and includes fonts.

## Consequences

- Each Playwright version's browser is installed once with network, by
  `ccd fetch playwright <version>` on the host (0015): a throwaway container without firewall runs
  `playwright install chromium` (or `--only-shell chromium` for headless use, about half the size).
  Playwright's CDNs change their addresses between lookups, so a firewall profile cannot allow them
  reliably.
- Concurrent installs are safe: Playwright locks the browsers directory itself.
- `PLAYWRIGHT_VERSION` only selects whose dependency list is used. Other versions generally need the
  same libraries. It is pinned although the browsers are not (0015): an image is only rebuilt when
  the kit's files change, so `latest` would be whatever was newest when each computer built it.
- Playwright's browser garbage collection is off (`PLAYWRIGHT_SKIP_BROWSER_GC=1` in the kit and in
  `ccd fetch`): it deletes every browser no package registered in `.links/` still needs, and in a
  shared volume the registered packages of other containers (and the temporary one of `ccd fetch`)
  are not where it looks. The volume therefore only grows (about 300 MiB per version);
  `ccd fetch playwright --list` and `--remove <version>` use the record of browser directories that
  each fetch writes to `.ccd2-versions/<version>`.
- Reset with `podman volume rm ccd2-playwright`.
