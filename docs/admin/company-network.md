# Company Networks

In a company network, an agent often reaches its AI model through an LLM gateway, and the internet
only through a proxy, or not at all. This page shows what to set for that in the
[site package](site-package.md), and what ccd2 does with it.

- [What the Easy Install Does](#what-the-easy-install-does)
- [What Must Be Reachable](#what-must-be-reachable)
- [LLM Gateway and API Token](#llm-gateway-and-api-token), [Proxy](#proxy)
- [Extra CA Certificates](#extra-ca-certificates)
- [Offline Preparation](#offline-preparation), [Checking the Network](#checking-the-network)

On macOS and Linux, the steps for company networks were only tested in simulation, not yet in a real
one. Please report what does not work.

## What the Easy Install Does

On macOS and Linux, these steps run only if the package sets `ANTHROPIC_BASE_URL`, `proxy=` or
`ca-host=`. On Windows, the easy install runs `prepare-offline.ps1` for every package.

| Step | Windows | macOS, Linux |
|---|---|---|
| Check that the gateway answers, and warn of proxy variables that are set | no | yes, it only warns |
| Save the [CA certificates](#extra-ca-certificates) of the proxy, from `ca-host=` | yes | yes |
| [Download](#offline-preparation) Claude Code and the files of the kits | yes | yes |
| Download the base images | yes | the image build does it |
| Skip Claude Code's login | `ccd` does it at the first start | yes, if there is a gateway |
| If a download fails | it stops | it warns and goes on |

What only concerns one system, such as administrator rights and the certificates podman itself
trusts, is on its own page: [Windows](../windows.md#what-you-need),
[macOS](../macos.md#company-networks), [Linux](../linux.md#company-networks).

## What Must Be Reachable

Offline preparation does not cover everything. While ccd2 builds images, the build itself downloads
from these sources:

| Source | For |
|---|---|
| Docker Hub (`docker.io`) | The base images, unless they were [imported](#offline-preparation) |
| Debian (`deb.debian.org`), over HTTP | All profiles but `minimal` |
| GitHub | All profiles but `minimal` |
| `astral.sh`, PyPI | `python`, `bach-current` |
| npm (`registry.npmjs.org`) | `web`, `bach-current` |
| PowerShell Gallery | `psdev`, `scriptdev`, `ccd2dev`, unless [prepared offline](#offline-preparation) |

If the builds cannot reach them, build the images on another computer with the same ccd2 files, then
move them with `podman save` and `podman load`. Images from the same files have the same tags, so
`ccd` uses them without building.

The first container start also needs Claude Code itself: from
[offline preparation](#offline-preparation), else from `claude.ai`. After that, a container needs
your gateway and what the work requires. Allow these in the
[firewall profile](firewall-profiles.md).

## LLM Gateway and API Token

An LLM gateway is the server of your company that passes requests on to the AI model. Set its
address in `site.conf`, and the model names if yours differ:

```ini
env=ANTHROPIC_BASE_URL=https://llm-gateway.example.com/anthropic
env=ANTHROPIC_DEFAULT_SONNET_MODEL=<model id of the gateway>
```

Each user needs an API token for the gateway. `ccd` passes it to the container as
`ANTHROPIC_AUTH_TOKEN`. It takes the token from the first of these places:

1. the variable on the user's computer that `token-env=` names (default: `ANTHROPIC_AUTH_TOKEN`)
2. a question at the start, with hidden input. Enter starts without a token

`ccd` gives podman only the name of the variable, so the token is neither on a command line nor on
disk. Do not put a token into `site.conf`: all users would share it, and it would be in the zip.

Before the start, `ccd` sends one request to the gateway (`GET <base url>/v1/models`). If the
gateway rejects the token (HTTP 401 or 403), `ccd` stops at once. Otherwise Claude Code would retry
for minutes. If there is no answer, `ccd` only warns. To skip the check, use `--no-key-check` or
`CCD2_SKIP_KEY_CHECK=1`.

`ccd` and `ccd.ps1` differ in when they pass the variable on:

| | `ccd` (macOS, Linux) | `ccd.ps1` (Windows) |
|---|---|---|
| No gateway and no `token-env=` | The variable stays on the computer | Passed on if it is set |
| `env=` sets `ANTHROPIC_AUTH_TOKEN` or `ANTHROPIC_API_KEY` | That one wins: no question, no check | The variable is passed on as well |

The user pages show how to enter the token only once per terminal: in the
[Guide](../guide.md#api-token) and in [ccd on Windows](../windows.md#api-token).

## Proxy

Three parts of ccd2 use the network, and each has its own setting:

| Part | Setting |
|---|---|
| Downloads of the easy install and of `prepare-offline` | `proxy=` in `site.conf` |
| podman, which downloads base images and builds | The variables `HTTPS_PROXY` and `HTTP_PROXY` of the user. podman passes them on to its machine and to containers |
| Containers and `ccd fetch` | `env=HTTPS_PROXY=http://proxy.example.com:8080` in `site.conf`, and the proxy in the [firewall profile](firewall-profiles.md) |

`proxy=` is tried after a direct connection, with the sign-on of the computer: that of Windows, or a
Kerberos ticket on macOS and Linux (`klist` shows it).

podman and containers cannot sign on in this way. A proxy that wants a sign-on refuses their
downloads with error 407. Then remove the proxy variables and use what
[Offline Preparation](#offline-preparation) can do.

## Extra CA Certificates

A proxy that inspects TLS opens each HTTPS connection and signs it again with its own CA
(certificate authority). Your computers trust this CA, but the images do not. In a container, HTTPS
then fails with "certificate not trusted" or "unable to get local issuer certificate".

ccd2 solves this with one file, `ca/extra-ca.pem` in the [cache root](../guide.md#caches):

- `~/.cache/ccd2/ca/extra-ca.pem` on macOS and Linux
- `%LOCALAPPDATA%\ccd2\cache\ca\extra-ca.pem` on Windows

All containers and image builds trust the certificates in it, besides those of the system. They need
no root rights for that, and no image is built again. A new certificate takes effect at the next
start.

### Saving the Certificates

Set `ca-host=` in `site.conf` to a host that the proxy inspects. A host that it does not inspect
only gives you public CAs. The easy install then saves the certificates. To do it again later, on
the company network and from the ccd2 directory:

```bash
bash lib/prepare-offline.sh --no-claude --no-kits --no-pull                                       # macOS, Linux
powershell -ExecutionPolicy Bypass -File .\lib\windows\prepare-offline.ps1 -NoClaude -NoKits -NoPull   # Windows
```

The script reads the TLS chain of the host and saves its CA certificates as `ca/<host>-<n>.crt`. It
does so only if the computer trusts the chain: the CA of the proxy must be in the certificate store
of the system. It shows the subject of each CA: they should name your proxy, not a public CA.

`extra-ca.pem` then holds all `ca/*.crt`. You can add files of your own there and run the script
again.

### By Hand

Take the CA certificate from the certificate store of your computer, or from the client software of
the proxy:

- macOS: Keychain Access, System Roots and System
- Linux: `/usr/local/share/ca-certificates`
- Windows: `certmgr.msc`, Trusted Root Certification Authorities

Never take it from what a server presents. An attacker between you and the server can present any
CA.

The file must be PEM: Base-64 text with `-----BEGIN CERTIFICATE-----`. Save it as `ca/<name>.crt` in
the cache root, then run the script above, which adds it to `extra-ca.pem`.

You can also write `ca/extra-ca.pem` yourself. The script does not change it as long as there are no
`ca/*.crt`, not even if `ca-host=` is set.

To stop trusting a certificate, delete its `.crt` file and run the script again. If no `.crt` file
is left, delete `extra-ca.pem` too: the script does not do that.

### What Uses Them

At the start, the container writes a bundle of the system's and your certificates to
`/etc/ccd2/ca/bundle.pem`. `ccd` sets these variables:

| Variable | Read by |
|---|---|
| `SSL_CERT_FILE` | OpenSSL-based tools, Python `ssl` and `urllib`, uv, Go programs (`gh`), PowerShell (.NET) |
| `CURL_CA_BUNDLE` | curl |
| `GIT_SSL_CAINFO` | git |
| `REQUESTS_CA_BUNDLE` | Python `requests`, pip |
| `WGETRC` | wget (`/etc/ccd2/ca/wgetrc`: your `~/.wgetrc` plus `ca_certificate=`) |
| `NODE_EXTRA_CA_CERTS` | Node.js, npm, Claude Code (only the extra certificates) |

- `ccd` shows the file in its banner, and does not start if the file has no PEM certificate.
- A project's `env=` wins over these variables.
- Tools that read none of them, such as Java, need their own setting. So do commands that run with
  `sudo`, which drops the variables. The firewall script is an exception: it reads the certificates
  itself.

**Image builds** use the certificates for what the kits download, but not for `apt-get`. Debian must
be reachable over HTTP. The certificates do not become part of an image. For kits of your own, see
[A New Kit](../customising.md#a-new-kit).

Why it is built this way: [ADR 0013](../adr/0013_extra-ca-certificates-at-run-time.md).

## Offline Preparation

Often the computer can download through the proxy, but containers and image builds cannot. Then the
computer does it for them. The easy install runs this. You can also start it yourself, from the ccd2
directory:

```bash
bash lib/prepare-offline.sh                                                # macOS, Linux
powershell -ExecutionPolicy Bypass -File .\lib\windows\prepare-offline.ps1   # Windows
```

It saves files in the [cache root](../guide.md#caches), and `ccd` uses what is there:

| Path | What | Used by |
|---|---|---|
| `claude-code/claude-code-linux-<arch>-<version>.tgz` | The newest Claude Code (npm package, sha512-checked). The newest 2 are kept | The start of each container with Claude Code. It installs the file for all projects if it is newer |
| `kits/<kit>/<file>` | The downloads of the kits that have a `downloads.conf`, so far `powershell` (sha256-checked) | The image build of that kit |
| `ca/*.crt`, `ca/extra-ca.pem` | The [CA certificates](#extra-ca-certificates) | Containers and image builds |
| `images/*.tar`, only on request | The base images of the profiles | Computers that cannot download them |

It also downloads the base images of the profiles into podman. Which profiles: `profiles=` in
`site.conf`, else `claude-minimal`.

Run it again to update Claude Code. The next container start installs the new version for all
projects.

The most important options:

| macOS, Linux | Windows | Meaning |
|---|---|---|
| `--profiles "python web"` | `-Profiles python,web` | Prepare these profiles |
| `--proxy <url>` | `-Proxy <url>` | Use this proxy instead of `proxy=` |
| `--ca-host <host>` | `-CaHost <host>` | Use this host instead of `ca-host=` |
| `--save-images` | `-SaveImages` | Also save the base images in `images/` |
| `--import <dir>` | `-Import <dir>` | Copy a cache from another computer |
| `--arch arm64` | `-Arch arm64` | Prepare for another architecture |
| `--help` | `Get-Help <script> -Full` | Show all options |

**For a computer without any access**, prepare the cache on another one with `--save-images`, copy
the directory and import it. The layout is the same on all systems, so a cache from Windows also
works on a Mac. Note the architecture:

- Claude Code and the kits' files are for the architecture of podman, on Windows for `x64`. For
  others, use `--arch`: a Mac with Apple silicon needs `arm64`.
- `images/` only fits computers of the same architecture. Leave it out for others.

## Checking the Network

What image builds can download differs from network to network. On Windows, a script tests it, from
a container, from an image build and from Windows itself:

```powershell
powershell -ExecutionPolicy Bypass -File .\lib\windows\test-build-network.ps1
```

It writes one line per test to `ccd2-network-test.txt`. This file may name internal hosts, so keep
it out of Git. The script tests:

- Debian (HTTP and HTTPS), a download from GitHub, the PowerShell Gallery and
  `packages.microsoft.com`. In the container, it tests HTTPS with the certificates of the system,
  and with `ca/extra-ca.pem` if you have one (`+extra-ca`)
- whether an image build can read a directory of Windows, which the kits' files need

| Result | Meaning |
|---|---|
| `curl_exit=0` | The source is reachable |
| `curl_exit=60`, "self-signed certificate in certificate chain" | The proxy inspects TLS. The source is reachable, but needs the [CA certificates](#extra-ca-certificates). If the line with `+extra-ca` works, builds can use it |
| `curl_exit=6` or `7` | The source is not reachable |

There is no such script for macOS and Linux.
