# Firewall Profiles

A firewall profile is a list of the addresses that an agent may reach. This page shows how to write
one for your site. How users choose a profile is in the [Guide](../guide.md#firewall-optional).

- [Writing a Profile](#writing-a-profile), [Keys](#keys),
  [A Message for Your Users](#a-message-for-your-users)
- [How It Is Applied](#how-it-is-applied), [When Addresses Change](#when-addresses-change)
- [What It Does Not Do](#what-it-does-not-do)

## Writing a Profile

Each profile is one file, `site/firewall/<name>.conf`. In a [site package](site-package.md), it is
`<NAME>/site/firewall/<name>.conf`. The name has lowercase letters, digits, `_` and `-`. ccd2 has no
built-in profiles, only examples to copy:

| Example | Allows |
|---|---|
| [`company_llmgw.conf`](../../site.examples/company/firewall/company_llmgw.conf) | Your LLM gateway |
| [`company_llmgw-gh.conf`](../../site.examples/company/firewall/company_llmgw-gh.conf) | Your LLM gateway and GitHub |
| [`home.conf`](../../site.examples/home/firewall/home.conf) | Anthropic, npm, GitHub, VS Code, SSH to any host |
| [`claude-only.conf`](../../site.examples/home/firewall/claude-only.conf) | Anthropic |

A short profile for a site with a gateway and its own git server:

```ini
description=LLM gateway and git server
allow-gateway=yes
allow=git.example.com
allow=git.example.com:22
```

Make it the default of all projects in `site.conf`:

```ini
firewall=company_llmgw
```

## Keys

Everything that no key allows is blocked. An unknown key is an error.

| Key | Meaning |
|---|---|
| `description=<text>` | One line that the user sees at the start |
| `allow=<target>[:<port>]` | Allow TCP connections to this target, repeatable. Without a port: 443 |
| `allow-gateway=yes` | Allow the host and port of `ANTHROPIC_BASE_URL`. `ccd` stops if that is not set |
| `allow-github-meta=yes` | Allow the address ranges that GitHub publishes, for HTTPS and SSH |
| `dns=resolver` | Allow DNS only to the name servers of the container. This is the default |
| `dns=any` | Allow DNS to any server |

A target is one of these:

| Target | Example |
|---|---|
| Host name | `allow=packages.example.com` |
| IPv4 address or range | `allow=10.20.0.0/16:8443` |
| IPv6 address or range, in brackets if a port follows | `allow=[2001:db8:1234::/48]:8443` |

To add an address without changing the profile, use `firewall-allow=<target>[:<port>]`, for all
projects in `site.conf`, or for one project in its `ccd2.conf`. If no profile is selected, the one
in `site.conf` has no effect, and the one in `ccd2.conf` stops `ccd` with an error.

## A Message for Your Users

You can show your users a text of several lines when the firewall starts, for example whom to ask
for more addresses. Put it as comments between these two lines, before the first key:

```text
# ccd2-firewall-display-begin
# Agents may reach the internal LLM gateway.
# If you need more, ask the platform team.
# ccd2-firewall-display-end

description=LLM gateway only
allow-gateway=yes
```

- The two marker lines must be exactly as shown, and there can be only one such block.
- Each line between them starts with `#`. Use `#` alone for an empty line.
- `ccd` refuses a profile with a wrong block. Other comments are never shown.

The text appears as `Firewall details:` before the line `Firewall on:`, after the rules are loaded
and tested.

## How It Is Applied

1. `ccd` takes the selected profile and adds the `firewall-allow=` lines and the gateway. It writes
   the result to `~/.local/state/ccd2/firewall/` (or below `$XDG_STATE_HOME`), on Windows to
   `%LOCALAPPDATA%\ccd2\firewall\`, and removes it when the container ends.
2. The container sees this file as `/etc/ccd2/firewall.conf`, read-only.
3. At the start, a script loads the rules with nftables, before the shell or the agent starts. If
   this fails, the command does not start, and the container has no network.

`ccd --verbose` shows the file and the rules.

nftables needs support in the kernel of the computer, or of the podman machine. A container cannot
load missing kernel modules itself: an administrator must do that. The easy install on Linux checks
this and shows the commands.

**Without a selected profile**, or with `firewall=off`, the network is open. **With
`--firewall off`** it is open too, but the profile stays ready. The user can turn it on later in the
container:

```bash
sudo /usr/local/bin/init-firewall.sh
```

If no profile was selected, this command blocks everything but DNS to the name servers of the
container and connections that are already open.

## When Addresses Change

Rules contain addresses, not names. The script looks up the names once, when it runs. If the
addresses of your gateway change while a container runs, the user runs the same command again:

```bash
sudo /usr/local/bin/init-firewall.sh
```

The old rules stay until the new ones are complete, so the network is never open in between. If a
name cannot be found, the script warns and leaves the host out: look at its output.

For hosts with addresses that change all the time, such as large download servers, a profile does
not work well. Use a mirror in your network, or [`ccd fetch`](../guide.md#commands-and-options).

## What It Does Not Do

- It only limits **outgoing** connections. Ports that a user opens with `--ports` are not affected.
- The agent cannot change or remove the rules: it runs as the user `node`, without the necessary
  rights. Its only `sudo` command is the one above, which takes no arguments and loads the same
  profile again. An attacker who becomes root in the container in some other way can remove them.
- What the profile allows can also be used to send data out. GitHub, for example, accepts uploads.
  [How ccd2 Works](../how-it-works.md#where-your-data-goes) says more.
- Users can choose another profile or `off`. The firewall protects them from the agent, it does not
  enforce the rules of your company.

Why it is built this way: [ADR 0014](../adr/0014_firewall-profiles-and-capability-drop.md).
