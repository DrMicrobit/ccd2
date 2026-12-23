---
keywords: firewall, nftables, profiles, NET_ADMIN, NET_RAW, capabilities, sudo, ccd.ps1, gateway
status: accepted
---

# Firewall profiles load at start, and node drops launcher capabilities

The firewall kit limits a container's outbound traffic. The previous command was optional and
read a hard-coded home-network allowlist, so it could neither express a corporate LLM gateway nor
protect an agent: the launcher adds NET_ADMIN and NET_RAW to a container with the firewall
feature; podman gives them to the non-root `node` user as effective and ambient capabilities.
`node` could flush the firewall without the sudo helper.

The contract entrypoint first uses `setpriv` to drop the inheritable and ambient capabilities of
`node`, before it runs any hook or the command. It retains the bounding set. A sudo command that
runs as root therefore still holds launcher-added capabilities, but `node` and all agent child
processes do not. This is a boundary against agent mistakes and prompt injection, not against an
attacker that gains root through some independent vulnerability.

Both launchers, `ccd` and `ccd.ps1`, select a firewall profile in this order: `--firewall`, project
`ccd2.conf`, `site/site.conf`, or off. A project may deliberately select a looser profile than the
site default; the owner sees the effective choice in the start banner. The launcher reads the
profile from the git-ignored `site/firewall/` directory, merges site and project `firewall-allow=`
additions, resolves `allow-gateway=yes` from the effective `ANTHROPIC_BASE_URL`, and mounts the
generated file read-only at `/etc/ccd2/firewall.conf`. Internal gateway names are consequently not
tracked. The firewall kit has no profile of its own: tracked profiles are examples in
`site.examples/home/firewall/` and `site.examples/company/firewall/`, copied into `site/` and chosen
by name, so every policy in force is one the owner put there. A selected source profile may also
have one explicit, delimited comment block of operator-facing display text. The launcher validates
and carries only that metadata into the generated file; it is printed after successful activation
and never becomes an nftables expression or changes the capability boundary.

A required start hook invokes the only firewall sudo command, with no arguments. The launcher
always mounts the generated resolved policy at `/etc/ccd2/firewall.conf`, but separately mounts a
read-only activation marker only when it should load before the agent command. Thus
`--firewall off` leaves networking open initially while retaining the project/site policy for a
later manual sudo invocation; it never silently substitutes another profile. If the hook fails, the
entrypoint refuses to start the command and the firewall script leaves the network locked down.
When neither site nor project selects a profile, the generated file is empty and manual activation
is deny-by-default: resolver DNS only, with no new allowed TCP destination. A `firewall-allow=` in
the project's `ccd2.conf` is then an error, as it would have no effect. In `site/site.conf` it is
not: there it is a default for all projects, and a project may set `firewall=off`.

Rules use nftables: one atomic ruleset, native IPv4/IPv6 address sets and a common `inet` table. The
rootless Windows podman machine was tested with the table, sets, conntrack and reject rules. The
home template permits the Claude-related services, npm, GitHub's published ranges (HTTPS and SSH),
the VS Code hosts, SSH to any host, resolver-only DNS, and no host-network access. A corporate
profile normally permits only the configured gateway and resolver DNS.

## Considered Options

**Keep the capabilities on node and rely on a missing "firewall off" script** was rejected:
NET_ADMIN directly permits rules to be altered, regardless of sudo.

**A separate privileged setter container in a pod** would make the boundary survive root inside
the agent container, but adds pod lifecycle, port-forwarding and cleanup complexity. It remains a
future option if the weaker root boundary becomes insufficient.

**An egress proxy on an internal network** filters host names rather than resolved addresses and
handles rotating CDN addresses, but every tool must use its proxy and it adds another image and
container. It is appropriate for sites requiring an explicit proxy, not the transparent TLS proxy
here.

**iptables with ipset** works on the tested podman machine but was rejected in favour of nftables:
nftables loads the whole ruleset at once and needs fewer compatibility components.

## Consequences

- Every contract image must provide `setpriv` (from essential `util-linux` on supported Debian
  bases). Every image rebuilds when this contract changes.
- Kits may name start hooks `*.required.sh` when a failure must prevent the command. Ordinary
  hooks remain warnings to preserve existing behaviour.
- Firewall hostname resolutions are point-in-time. Re-running the no-argument sudo helper
  refreshes them; a DNS failure warns and omits that target.
- Rootless containers still need the host/podman-machine kernel to support nftables; they cannot
  load missing modules themselves.
- Running `sudo /usr/local/bin/init-firewall.sh` with no profile selected applies the empty
  deny-by-default policy. Without any mounted policy (a container started without the launcher)
  it refuses and leaves the network locked down.
- `firewall=home` needs `site/firewall/home.conf`, copied from `site.examples/home/firewall/`.
- `ccd` writes the resolved files below the user's home (`$XDG_STATE_HOME`), which the podman
  machine of macOS shares, and removes them when the container ends.
