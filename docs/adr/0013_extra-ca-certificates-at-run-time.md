---
keywords: extra ca, ca certificates, tls inspection, proxy, netskope, SSL_CERT_FILE, NODE_EXTRA_CA_CERTS, WGETRC, bundle, extra-ca.pem, ccd2-with-ca, build
status: accepted
---

# Extra CA certificates are trusted at run time, without root, and in builds by kits that opt in

Behind a TLS-inspecting proxy (company networks) every HTTPS connection is signed by the proxy's CA,
which the host trusts but the images do not: wget, curl, git, Python, uv and Node.js fail with
"certificate not trusted".

Both launchers look for `ca/extra-ca.pem` in the cache root (0011: `--cache`, else `CCD2_CACHE`,
else the default root). If it exists:

- it must hold a PEM certificate, else the launcher stops (an unusable file would silently trust
  nothing);
- it is mounted read-only at `/etc/ccd2/extra-ca.pem`;
- the launcher sets `SSL_CERT_FILE`, `CURL_CA_BUNDLE`, `GIT_SSL_CAINFO`, `REQUESTS_CA_BUNDLE` to
  `/etc/ccd2/ca/bundle.pem`, `WGETRC` to `/etc/ccd2/ca/wgetrc` and `NODE_EXTRA_CA_CERTS` to the
  mounted file, before the `env=` of site and project, which therefore win;
- the contract's entrypoint runs `ccd2-ca-bundle` as `node` before the start hooks (some of them
  download): it writes the bundle (the image's system certificates plus the extra ones) and the
  wgetrc (the user's `~/.wgetrc` plus `ca_certificate=`) into `/etc/ccd2/ca`, owned by `node`.
  Without a certificate in the mounted file it writes the system certificates only, with a warning,
  so the variables never point at a missing file.

Without the file nothing is mounted or set. The banner shows the file whenever it is used. The
launchers never create it; `prepare-offline` does (`lib/prepare-offline.sh` on macOS and Linux,
`lib/windows/prepare-offline.ps1` on Windows).

**Builds**: the launchers mount the file's directory (`ca/`) read-only into every kit and profile
build at `/opt/ccd2/cache/ca` (not into the contract's build, which downloads nothing). Kits run
their HTTPS downloads through the contract's `ccd2-with-ca <command>`: with the mount, it writes the
same bundle with `ccd2-ca-bundle` into a temporary directory, sets the same variables, runs the
command and removes the directory; without it, it just runs the command. The certificates are in no
layer and not part of the fingerprint, so images built with and without them have the same tags. The
shipped kits that download over HTTPS (git, zsh, uvpython, markdown, web, playwright, powershell)
use it; `apt-get` does not (Debian over HTTP, and apt reads its own CA settings).

**The podman machine** downloads the base images and has a trust store of its own. The macOS easy
install creates it with `--import-native-ca` (podman >= 6.0) for a site with a gateway, `proxy=` or
`ca-host=`; it never changes an existing machine (0016).

## Considered Options

### Where the trust is added

- *Variables pointing at a bundle written at start* (chosen): no root, so it works in images without
  sudo; a new certificate takes effect at the next start, without a rebuild; nothing of the site is
  in an image or in a tracked file. Each client needs its own variable, and a client that reads none
  of them (its own certificate list, e.g. Python packages that use `certifi` directly, Java) still
  fails.
- *The system store, updated at start by a sudo helper* (`update-ca-certificates`): covers every
  client that reads the system store, without variables, but needs sudo in every image; Node.js and
  `requests` still need their variables.
- *The system store, updated at build time*: the certificates would end up in images (shared,
  pushed, loaded elsewhere) and are not part of the fingerprint, so a new certificate would not
  rebuild.
- *Only `NODE_EXTRA_CA_CERTS`*: enough for Claude Code, but every other client fails.

### How builds get them

- *A read-only mount plus a wrapper per download* (chosen): nothing of the site ends up in an image,
  a new certificate needs no rebuild, and the same kit builds anywhere. Each downloading `RUN` must
  opt in.
- *The system store, updated at build time*: rejected above.
- *Build arguments that set the variables for every `RUN`*: `ARG`s must be declared in each kit, and
  the bundle (system + extra) would still have to be written in every `RUN` and kept out of the
  layers.
- *No build support, only the offline cache* (0012): works without any network, but every download
  of every kit would need a pinned cache entry, including Python packages with their dependencies.

**Where the bundle is written**: the contract's entrypoint (chosen), in every image, before the
start hooks. Rejected: a kit with a start hook, which profiles would have to list; images without it
would get variables pointing at a missing file, breaking all TLS.

**Bundle contents**: system plus extra certificates (chosen). Rejected: the extra certificates
alone, which break hosts the proxy does not inspect (they show their public certificate).

**Where the file is on the host**: in the cache root (chosen), where `prepare-offline` puts its
other files; no new setting. Rejected: a configuration directory of its own, one more location to
set up. Emptying the cache removes the trust, which only brings the TLS errors back.

**When it is used**: whenever the file exists (chosen); a site sets it up once per machine.
Rejected: always writing a bundle and setting the variables, which makes every container depend on
that step; a flag or `ccd2.conf` key, while the proxy belongs to the machine, not to a project.

## Consequences

- The certificate must come from a trusted source (the host's certificate store or the proxy
  client), never from the chain a server presents alone. `prepare-offline` reads it from a server
  but saves it only if the host trusts that chain for that name, i.e. the CA is already in the
  host's store: Windows checks it during the handshake, `security verify-cert` on macOS,
  `openssl verify` with the system's CAs on Linux. An `extra-ca.pem` made by hand is never
  overwritten.
- `WGETRC` replaces `~/.wgetrc`: its content is copied at start, later edits in a running container
  need `ccd2-ca-bundle /etc/ccd2/extra-ca.pem /etc/ccd2/ca` again.
- A tool that reads none of these variables needs its own setting (e.g. a JVM trust store).
- In builds, only downloads run through `ccd2-with-ca` are covered; a source the build cannot reach
  at all still needs the offline cache (0012) or images built elsewhere.
- Changing `ccd2-with-ca` changes the contract and so rebuilds every image.
