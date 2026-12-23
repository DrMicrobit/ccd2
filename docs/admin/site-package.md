# Preparing ccd2 for a Company or Team

This page is for the person who sets ccd2 up for others. You put the settings of your site into a
*site package*, once. Your users then unpack ccd2 and run one file.

- [What You Prepare](#what-you-prepare)
- [Making the Package](#making-the-package), [Testing It](#testing-it),
  [Handing It Out](#handing-it-out), [Updates](#updates)
- [All Site Settings](#all-site-settings)
- [What the Easy Install Does with a Package](#what-the-easy-install-does-with-a-package)

Two more pages go with this one:

- [Company Networks](company-network.md): LLM gateway, API token, proxy, CA certificates, offline
  preparation
- [Firewall Profiles](firewall-profiles.md): what the agents of your site may reach

## What You Prepare

Everything that is special about your site is in two places of the ccd2 directory:

| Path | What |
|---|---|
| `site/site.conf` | The settings, for example the address of your LLM gateway |
| `site/firewall/<name>.conf` | The firewall profiles your users can choose from |

A site package is a directory with such a `site/` in it, for example `ACME/site/`. It lies next to
`lib/`. The easy install checks it and copies it to `site/`, where `ccd` reads it.

Both `site/` and your package stay out of Git, because they name internal hosts.

Collect these values first:

- the address of your LLM gateway, if you have one, and the model names it uses
- the proxy, if computers need one to reach the internet
- whether the proxy inspects TLS (HTTPS) connections, and a host for which it does so
- the hosts that agents may reach, for example your git server and package server
- the [profiles](../guide.md#whats-included) your users need

## Making the Package

**On Windows**, from a normal terminal in the ccd2 directory:

```powershell
powershell -ExecutionPolicy Bypass -File .\lib\windows\easy-install.ps1 -NewSite ACME
```

This copies `site.examples\company` to `ACME\site\` and writes `acme_easyinstall.cmd`, the file that
your users double-click. To start from the other example, add `-From home`.

**On macOS and Linux**, copy the example yourself. `TEMPLATE` marks it as not filled in, so remove
that file:

```bash
mkdir ACME
cp -r site.examples/company ACME/site
rm ACME/site/TEMPLATE
```

A package name has letters, digits, `_` and `-`.

Then, on all systems:

1. Fill in `ACME/site/site.conf`: see [All Site Settings](#all-site-settings).
2. Fill in the files in `ACME/site/firewall/`, and rename or delete those you do not need: see
   [Firewall Profiles](firewall-profiles.md). At least one must remain.
3. If your ccd2 directory is a git clone, add `/ACME/` and `/acme_easyinstall.*` to `.gitignore`.
   `-NewSite` warns if this is missing.

The easy install finds many mistakes, but it does not know your site. If you leave the values of
the template commented out, it installs a site without a gateway.

## Testing It

Install the package on your own computer first:

| System | Command |
|---|---|
| Windows | Double-click `acme_easyinstall.cmd` |
| macOS | `bash lib/macos/easy-install.sh ACME` |
| Linux | `bash lib/linux/easy-install.sh ACME` |

If you already have a `site/` of your own, the easy install stops. `-Force` (Windows) or `--force`
replaces it. Your `site/` is then deleted, so save it before.

After each change in `ACME/`, run the command again. Then start a project and check that Claude
Code answers.

## Handing It Out

Give your users the whole ccd2 directory with the package in it. From a git clone, on Linux or
macOS, this makes a zip:

```bash
lib/make-dist.sh --site ACME
```

The zip is in `dist/`. It has the files of the last commit, your package, and one starter for each
system: `acme_easyinstall.cmd`, `.command` and `.sh`. Nothing else that Git ignores goes in, so your
own `site/` does not. More options are in [Packaging](../maintainer/development.md#packaging).

`make-dist.sh` is not in the zips of ccd2, only in the git repository. Without it, pack the
directory yourself, but take out your own `site/`. Users of macOS and Linux then run the command
from [Testing It](#testing-it), because `-NewSite` only writes the starter for Windows.

Tell your users:

1. Unpack the zip into a folder of its own, not into OneDrive, iCloud Drive or another cloud folder.
2. Run the starter for your system. The pages for [Windows](../windows.md#easy-install),
   [macOS](../macos.md#easy-install) and [Linux](../linux.md#easy-install) say how.
3. If you have an LLM gateway: how to get an API token. `ccd` asks for it at each start.

## Updates

Hand out a new zip with the same package name. Your users unpack it over the old one and run the
starter again. It skips what is done and updates what changed, your settings included.

This works as long as users do not change `site/` themselves. Tell them to put their own settings
into the `ccd2.conf` of the project: they win over the site's.

## All Site Settings

`site.conf` has the format of [`ccd2.conf`](../guide.md#ccd2conf): one `key=value` per line,
comments on lines of their own. An unknown key is an error.

| Key | Used by | Meaning |
|---|---|---|
| `env=KEY=value` | `ccd` | Environment variable for every container, repeatable. A project's `env=` wins. For example `ANTHROPIC_BASE_URL`, model names, `DISABLE_AUTOUPDATER=1` |
| `firewall=<name>` | `ccd` | Firewall profile of every project. A project can choose another one, or `off`, with `firewall=` or `--firewall` |
| `firewall-allow=host[:port]` | `ccd` | One more address for every project, in addition to the firewall profile, repeatable. Without a port: 443 |
| `token-env=NAME` | `ccd` | Variable on the user's computer that holds the [API token](company-network.md#llm-gateway-and-api-token). Default: `ANTHROPIC_AUTH_TOKEN` |
| `profiles=NAME ...` | `ccd`, easy install, `prepare-offline` | The first one is the default profile: for new projects and for `ccd fetch`. The easy install builds all of them, and `prepare-offline` downloads what they need. Default: `claude-minimal` |
| `proxy=URL` | easy install, `prepare-offline` | [Proxy](company-network.md#proxy) for downloads on the user's computer |
| `ca-host=HOST` | easy install, `prepare-offline` | Host from which the [CA certificates](company-network.md#extra-ca-certificates) of the proxy are read. On macOS and Linux also `HOST:PORT` |

`ccd` means both launchers here: `ccd` on macOS and Linux, and `ccd.ps1` on Windows. The same
`site.conf` works on all three systems.

## What the Easy Install Does with a Package

**It checks the package**, and stops at the first problem:

- `TEMPLATE` is gone, and no line names the placeholder host `example.com`. Comments may.
- `site.conf` and all firewall profiles can be read, and there is at least one firewall profile.
- `firewall=` and `profiles=` name profiles that exist.
- If the selected firewall profile has `allow-gateway=yes`, `ANTHROPIC_BASE_URL` is set.
- The files have LF line endings, not those of Windows.

**It copies the package to `site/`**, and writes down there which package it was, with a fingerprint
of the files and the version of ccd2 (`site/.easy-install`). If there is a `site/` already:

| The existing `site/` | What happens |
|---|---|
| has the same content | Nothing |
| is an unchanged copy of the same package | It is replaced: this is an update |
| was changed by hand, is from another package, or was not copied by the easy install | The easy install stops and shows the differences. With `-Force` (Windows) or `--force`, it deletes that `site/` and copies the package |

What else it does is on the page of each system: [Windows](../windows.md#easy-install),
[macOS](../macos.md#what-it-changes), [Linux](../linux.md#what-it-changes). For the steps of a
company network, see [Company Networks](company-network.md#what-the-easy-install-does).
