---
keywords: ccd fetch, fetch=, playwright, browsers, firewall, cdn, download, installer, throwaway container, ccd2-playwright-fetch
status: accepted
---

# A kit's downloads that a firewall cannot allow run in a throwaway container without firewall

Some downloads cannot get through the firewall (0014) reliably. Playwright's browsers are the case
at hand: `cdn.playwright.dev` redirects to `storage.googleapis.com` and
`playwright.download.prss.microsoft.com`, CDNs that answer each lookup with other addresses, while
`init-firewall.sh` allows the addresses it looked up once, at start. Allowing those hosts would also
open all of Google Cloud Storage. Baking the browsers into the image is no way out either: the
volume `ccd2-playwright` hides the image's directory (0005), and in company networks downloads in
`podman build` often fail where a running container with the extra CA certificates (0013) succeeds.

`ccd fetch [--profile <p>] <kit> [<args>...]` (both launchers) runs a kit's download step:

- A kit declares it with `fetch=<absolute path of a command in its image>` in `kit.conf` (kits only,
  not profiles or `ccd2.conf`). The playwright kit's is
  `ccd2-playwright-fetch [<version>] [<install arguments>] | --list | --remove <version>`: it
  installs `playwright@<version>` from the npm registry into a temporary directory and runs its own
  installer (`playwright install chromium` by default; not `npx`, which makes Playwright warn about
  a missing project) through `ccd2-with-ca`, into `/ms-playwright`, with Playwright's browser
  garbage collection off (0005), and records the version's browser directories for `--list` and
  `--remove`. Without a version it takes npm's tag `latest`, the newest stable release, and stops if
  that is a prerelease or the registry cannot be reached.
- The image is the profile's from `--profile`, else the default profile's if its chain has the kit,
  else the launcher stops and lists the profiles that have it. It is built first if needed, and must
  carry `ccd2.provides.<kit>`.
- The container is started with `--entrypoint <fetch=>`, so the contract's entrypoint and every
  start hook are skipped: no firewall is applied, no Claude Code is installed. It gets no project
  mount, no `~/.claude` or Claude volumes, no `/persistent`, no ports or mounts, no firewall files,
  no added capabilities and no API token. It gets the volumes of the kit's own features
  (`playwright`: `ccd2-playwright`; `uv`: the uv cache) and its `volume=` lines without `{project}`,
  the site's `env=` (e.g. `HTTPS_PROXY`) and then the kit's, and the directory of `ca/extra-ca.pem`
  read-only at `/opt/ccd2/cache/ca`, as for builds, so `ccd2-with-ca` trusts it.
- The arguments after `<kit>` go to the command unchanged; the launcher exits with its status.

Agent containers then keep their firewall: the example profile `home` has no Playwright hosts.

## Considered Options

- **A throwaway container of the profile's image, started by the host user** (chosen): small, and
  the kit's installer runs where its tools are (Node.js for Playwright). While the network is open,
  nothing that could leak data or act on its own runs: no agent, no project, no credentials.
  Playwright's installer keeps knowing which browser build each version needs.
- **An installer profile or kit of its own**: the same run, but a second image to build and keep in
  step, and a profile cannot say which shared volumes another profile uses.
- **`--firewall off`, install, then `sudo init-firewall.sh`**: still possible, but manual, and the
  project (and maybe an agent) is there while the network is open.
- **Downloads on the host into the cache, unpacked by a start hook** (as for Claude Code, 0012):
  works without any network in containers and uses the host's trust store, but ccd would have to
  copy Playwright's internals (the browser build of each version, the download URLs per
  architecture, the marker files of a finished install), which change between releases.
- **A company mirror** (`PLAYWRIGHT_DOWNLOAD_HOST`, e.g. Artifactory): one stable host to allow, no
  ccd code; documented as an option in docs/guide.md, but most sites have none.
- **A firewall that allows host names, not addresses** (dnsmasq adding each looked-up address to the
  rules, or an allowlist proxy): fixes changing addresses for every host, but is a large change to
  the most security-sensitive part, with a root process in every container. Not ruled out for later.
- **Debian's `chromium` from apt with `executablePath`**: no Playwright CDN at all, but a browser
  version Playwright does not support, and every project would have to configure it.

**The version `ccd fetch playwright` takes when none is named**: the newest stable one (chosen),
because only new projects have no version yet, and they want a current one. A version pinned in the
kit gives the same result every time, but is soon outdated.

## Consequences

- A new project must not simply take the newest Playwright from npm: a version released after the
  last fetch has no browser yet. `ccd2-playwright-check` names the newest version whose browser is
  in the volume (from the records in `.ccd2-versions/`), and the web kit's rules make the agent use
  it.
- Each Playwright version a project uses needs one `ccd fetch playwright <version>` on the host. The
  kit's start hook (`ccd2-playwright-check`) says at every start when the browser of the project's
  Playwright version is missing, with that command (`--profile` from `CCD2_PROFILE`, which both
  launchers set); an agent that finds the browser missing asks the user (the web kit's rules say
  so).
- A fetch run is as open as a container with `--firewall off`, only shorter and without project or
  agent: the kit's command and the packages it downloads are trusted.
- Only features with a shared volume are mounted; a kit whose download step needs a project-specific
  volume cannot use `fetch=`.
- The default profile (`claude-minimal`) has no playwright kit:
  `ccd fetch --profile web playwright`, unless the site settings make a profile with the kit the
  default.
