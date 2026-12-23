# Examples for different site configurations

This directory has examples for configuring ccd at different sites. Pick the one closest to yours
and copy it whole to the git-ignored `site/` next to it, then adapt `site/site.conf` and
`site/firewall/` (keys: [Site Packages](../docs/admin/site-package.md#all-site-settings) and
[Firewall Profiles](../docs/admin/firewall-profiles.md#keys)):

```bash
cp -r site.examples/home site       # or: cp -r site.examples/company site
```

On Windows: `Copy-Item -Recurse site.examples\home site`, or let the easy install do it with the
other setup steps (see "Easy Install" in [docs/windows.md](../docs/windows.md)). macOS and Linux
have an easy install too: [docs/macos.md](../docs/macos.md), [docs/linux.md](../docs/linux.md).

## Home

Very simple setup: no shenanigans like proxies, LLM gateways etc. to reach the internet. You are
using Claude Code via the official Anthropic addresses.

Included firewall examples:

- "firewall/home.conf" allows the connection to only Anthropic and a few select sites, as well as
  ssh to any server. "site.conf" makes it the default of every project (`firewall=home`).
- "firewall/claude-only.conf" allows the connection to only Anthropic, nothing else.

## Company

Complex setup: proxies, LLM gateways, CA certs ... the whole shebang. Its values are placeholders:
its file `TEMPLATE` (which says what to fill in) makes the easy installs refuse it. On Windows,
`lib\windows\easy-install.ps1 -NewSite <NAME>` copies it into a site package of your own (e.g.
"BigMegaCorp", "MomsAndPopsLLC", etc.) to fill in and hand out.

Included firewall examples:

- "firewall/company_llmgw-gh.conf" allows the connection to an LLM gateway for Claude Code as well
  as GitHub.
- "firewall/company_llmgw.conf" allows the connection to an LLM gateway for Claude Code.
