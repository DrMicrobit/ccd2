#!/bin/bash
#
# init-firewall.sh - Restrict the container's outbound traffic to a firewall
# profile (firewall kit), with nftables.
#
# Runs as root through sudo: node may run it only without arguments (sudoers),
# and sudo drops node's environment, so its only input is the profile file:
# /etc/ccd2/firewall.conf, mounted read-only by the launcher (the profile
# chosen with --firewall or firewall=, merged with firewall-allow= and
# resolved). It is also mounted when --firewall off defers automatic activation.
# An empty mounted file is a deliberate deny-by-default profile. The image holds
# no profile of its own: without the mounted file the container is locked down.
# Running the command again picks up changed addresses.
#
# Only outbound traffic is filtered: inbound connections reach the container
# only through ports the launcher forwards, and replies to them are allowed.
# Host names are resolved first, then all rules are loaded in one step
# (nft -f), so the previous rules stay until the new ones are complete. It
# replaces only its ccd2_firewall table, never rules belonging to the runtime or
# another kit. On any error the container is left without network (only
# loopback), never open.
#
# Profile keys (key=value, comments are lines starting with #):
#   a single # ccd2-firewall-display-begin / -end comment block may precede
#   policy keys; its comment text is displayed after successful activation
#   description=<text>
#   allow=<target>[:<port>]   TCP to <target> (host name, IPv4[/len], or IPv6[/len],
#                             in brackets when a port follows: [2001:db8::/32]:22);
#                             port 443 if omitted; repeatable
#   allow-github-meta=yes|no  GitHub's published ranges (web, api, git) on ports
#                             443 and 22, fetched from api.github.com/meta
#   dns=resolver|any          DNS (port 53) only to the nameservers in
#                             /etc/resolv.conf (default), or to any server
# The launcher also knows allow-gateway=yes, which it turns into an allow= line.

set -euo pipefail
IFS=$' \t\n'
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

PROFILE=/etc/ccd2/firewall.conf
# Mounted read-only by the launcher. Not the node-owned bundle in /etc/ccd2/ca:
# root must not trust what node can write.
EXTRA_CA=/etc/ccd2/extra-ca.pem
SYSTEM_CA=/etc/ssl/certs/ca-certificates.crt
TABLE=ccd2_firewall

if [[ $# -ne 0 ]]; then
    echo "Usage: sudo $0 (no arguments: profile is the launcher-mounted $PROFILE)" >&2
    exit 2
fi
if [[ $EUID -ne 0 ]]; then
    echo "ERROR: run it as root: sudo $0" >&2
    exit 2
fi

TMP="$(mktemp -d)"

# Only loopback: what is left when the firewall cannot be set up
lockdown() {
    printf '%s\n' "destroy table inet $TABLE" \
        "table inet $TABLE {" \
        '    chain output {' \
        '        type filter hook output priority filter; policy drop;' \
        '        oifname "lo" accept' \
        '    }' \
        '}' | nft -f - 2>/dev/null
}

on_exit() {
    local rc=$?
    rm -rf -- "$TMP"
    if [[ $rc -ne 0 ]]; then
        if lockdown; then
            echo "ERROR: firewall not set up; the container has no network now (only loopback)" >&2
        else
            echo "ERROR: firewall not set up, and blocking all traffic failed too: network is NOT restricted" >&2
        fi
    fi
    exit "$rc"
}
trap on_exit EXIT

die() {
    echo "ERROR: $*" >&2
    exit 1
}

warn() {
    echo "WARNING: $*" >&2
}

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    printf '%s' "${s%"${s##*[![:space:]]}"}"
}

IPV4_RE='^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$'
IPV6_RE='^[0-9A-Fa-f.]*:[0-9A-Fa-f:.]*(/[0-9]{1,3})?$'
HOST_RE='^[A-Za-z0-9_]([A-Za-z0-9_.-]*[A-Za-z0-9])?$'

# ---------------------------------------------------------------------------
# Profile
# ---------------------------------------------------------------------------

DESCRIPTION=''
DISPLAY_LINES=()
ALLOWS=()
GITHUB_META=no
DNS=resolver

read_profile() {
    local file="$1" line key value text n=0 in_display=no display_seen=no policy_seen=no
    while IFS= read -r line || [[ -n $line ]]; do
        n=$((n + 1))
        line="$(trim "${line%$'\r'}")"
        if [[ $line == '# ccd2-firewall-display-begin' ]]; then
            [[ $in_display == no && $display_seen == no ]] || die "$file:$n: duplicate firewall display block"
            [[ $policy_seen == no ]] || die "$file:$n: firewall display block must precede policy entries"
            in_display=yes
            display_seen=yes
            continue
        fi
        if [[ $line == '# ccd2-firewall-display-end' ]]; then
            [[ $in_display == yes ]] || die "$file:$n: firewall display block ends without a begin marker"
            in_display=no
            continue
        fi
        if [[ $in_display == yes ]]; then
            [[ $line == '#'* ]] || die "$file:$n: firewall display block accepts only comment lines"
            text="${line#\#}"
            [[ $text != ' '* ]] || text="${text# }"
            [[ ! $text =~ [[:cntrl:]] ]] || die "$file:$n: firewall display text contains a control character"
            DISPLAY_LINES+=("$text")
            continue
        fi
        if [[ -z $line || $line == '#'* ]]; then
            continue
        fi
        if [[ $line != *=* ]]; then
            die "$file:$n: expected key=value, got '$line'"
        fi
        key="$(trim "${line%%=*}")"
        value="$(trim "${line#*=}")"
        case $key in
            description) DESCRIPTION="$value" ;;
            allow) ALLOWS+=("$value") ;;
            allow-github-meta)
                [[ $value == yes || $value == no ]] || die "$file:$n: allow-github-meta expects yes or no, got '$value'"
                GITHUB_META="$value"
                ;;
            dns)
                [[ $value == resolver || $value == any ]] || die "$file:$n: dns expects resolver or any, got '$value'"
                DNS="$value"
                ;;
            allow-gateway)
                die "$file:$n: allow-gateway is resolved by the launcher; here use allow=<host>:<port>"
                ;;
            *) die "$file:$n: unknown key '$key' (allowed: description allow allow-github-meta dns)" ;;
        esac
        policy_seen=yes
    done <"$file"
    [[ $in_display == no ]] || die "$file: firewall display block has no end marker"
}

# ---------------------------------------------------------------------------
# Allowed addresses: per port, IPv4 and IPv6 elements of nft interval sets
# ---------------------------------------------------------------------------

declare -A V4=() V6=() SEEN=()
COUNT=0

# add_addr <4|6> <port> <address[/len]>
add_addr() {
    local id="$1 $2 $3"
    if [[ -n ${SEEN[$id]:-} ]]; then
        return 0
    fi
    SEEN[$id]=1
    if [[ $1 == 4 ]]; then
        V4[$2]+="$3 "
    else
        V6[$2]+="$3 "
    fi
    COUNT=$((COUNT + 1))
}

# add_target <target> <port> <what, for messages>: an address, range or host name
add_target() {
    local target="$1" port="$2" addr found=0
    if [[ $target =~ $IPV4_RE ]]; then
        add_addr 4 "$port" "$target"
    elif [[ $target =~ $IPV6_RE ]]; then
        add_addr 6 "$port" "$target"
    elif [[ $target =~ $HOST_RE ]]; then
        # getent ahosts normally applies AI_ADDRCONFIG and can omit IPv6. Query
        # each family explicitly. IPv4-mapped IPv6 is deliberately skipped.
        while read -r addr _; do
            if [[ $addr =~ $IPV4_RE ]]; then
                add_addr 4 "$port" "$addr"
                found=1
            fi
        done < <(getent ahostsv4 "$target" || true)
        while read -r addr _; do
            case $addr in
                ::ffff:*) continue ;;
                *)
                    if [[ $addr =~ $IPV6_RE ]]; then
                        add_addr 6 "$port" "$addr"
                        found=1
                    fi
                    ;;
            esac
        done < <(getent ahostsv6 "$target" || true)
        if [[ $found == 0 ]]; then
            warn "$target does not resolve; skipped"
        fi
    else
        die "$3: not a host name, IPv4 or IPv6 address: '$target'"
    fi
}

# add_allow <allow= value>
add_allow() {
    local v="$1" target port=443
    if [[ $v =~ ^\[([^]]+)\](:([0-9]+))?$ ]]; then
        target="${BASH_REMATCH[1]}"
        port="${BASH_REMATCH[3]:-443}"
    elif [[ $v == *:*:* ]]; then
        target="$v"
    elif [[ $v =~ ^([^:]+):([0-9]+)$ ]]; then
        target="${BASH_REMATCH[1]}"
        port="${BASH_REMATCH[2]}"
    elif [[ $v != *:* ]]; then
        target="$v"
    else
        die "allow=$v: expected <target>[:<port>]"
    fi
    if [[ ! $port =~ ^[0-9]{1,5}$ ]] || ((10#$port < 1 || 10#$port > 65535)); then
        die "allow=$v: port must be 1-65535"
    fi
    add_target "$target" "$((10#$port))" "allow=$v"
}

add_github_meta() {
    local json cidr ca=()
    # Also keeps this fetch working when the script runs again under these rules
    add_target api.github.com 443 "api.github.com"
    if [[ -f $EXTRA_CA ]]; then
        cat "$SYSTEM_CA" "$EXTRA_CA" >"$TMP/ca.pem"
        ca=(--cacert "$TMP/ca.pem")
    fi
    if ! json="$(curl -fsS --max-time 20 "${ca[@]}" https://api.github.com/meta)"; then
        warn "could not fetch GitHub's IP ranges (api.github.com/meta); GitHub skipped"
        return 0
    fi
    if ! jq -e '.web and .api and .git' >/dev/null <<<"$json"; then
        warn "unexpected answer from api.github.com/meta; GitHub skipped"
        return 0
    fi
    while read -r cidr; do
        if [[ $cidr =~ $IPV4_RE ]]; then
            add_addr 4 443 "$cidr"
            add_addr 4 22 "$cidr"
        elif [[ $cidr =~ $IPV6_RE ]]; then
            add_addr 6 443 "$cidr"
            add_addr 6 22 "$cidr"
        else
            warn "invalid GitHub range '$cidr'; skipped"
        fi
    done < <(jq -r '(.web + .api + .git)[]' <<<"$json" | sort -u)
}

# ---------------------------------------------------------------------------
# Ruleset
# ---------------------------------------------------------------------------

DNS4=()
DNS6=()

read_resolvers() {
    local key value _
    while read -r key value _; do
        if [[ $key == nameserver ]]; then
            value="${value%%%*}"
            if [[ $value =~ $IPV4_RE ]]; then
                DNS4+=("$value")
            elif [[ $value =~ $IPV6_RE ]]; then
                DNS6+=("$value")
            fi
        fi
    done </etc/resolv.conf
    if [[ ${#DNS4[@]} -eq 0 && ${#DNS6[@]} -eq 0 ]]; then
        warn "no nameserver in /etc/resolv.conf; DNS blocked"
    fi
}

# join <words...>: "a, b, c"
join() {
    local out='' w
    for w in "$@"; do
        out+="${out:+, }$w"
    done
    printf '%s' "$out"
}

write_ruleset() {
    local port words
    # Ignore a missing old table, then atomically replace only ours. Do not use
    # `flush ruleset`: podman may own runtime NAT/filter tables in this netns.
    echo "destroy table inet $TABLE"
    echo "table inet $TABLE {"
    for port in $(printf '%s\n' "${!V4[@]}" | sort -n); do
        read -ra words <<<"${V4[$port]}"
        echo "    set allow4_$port { type ipv4_addr; flags interval; auto-merge; elements = { $(join "${words[@]}") } }"
    done
    for port in $(printf '%s\n' "${!V6[@]}" | sort -n); do
        read -ra words <<<"${V6[$port]}"
        echo "    set allow6_$port { type ipv6_addr; flags interval; auto-merge; elements = { $(join "${words[@]}") } }"
    done
    echo '    chain output {'
    echo '        type filter hook output priority filter; policy drop;'
    echo '        oifname "lo" accept'
    echo '        ct state established,related accept'
    # Neighbour discovery, without which no IPv6 packet leaves
    echo '        icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-solicit } accept'
    if [[ $DNS == any ]]; then
        echo '        udp dport 53 accept'
        echo '        tcp dport 53 accept'
    else
        if [[ ${#DNS4[@]} -gt 0 ]]; then
            echo "        ip daddr { $(join "${DNS4[@]}") } udp dport 53 accept"
            echo "        ip daddr { $(join "${DNS4[@]}") } tcp dport 53 accept"
        fi
        if [[ ${#DNS6[@]} -gt 0 ]]; then
            echo "        ip6 daddr { $(join "${DNS6[@]}") } udp dport 53 accept"
            echo "        ip6 daddr { $(join "${DNS6[@]}") } tcp dport 53 accept"
        fi
    fi
    for port in $(printf '%s\n' "${!V4[@]}" | sort -n); do
        echo "        ip daddr @allow4_$port tcp dport $port accept"
    done
    for port in $(printf '%s\n' "${!V6[@]}" | sort -n); do
        echo "        ip6 daddr @allow6_$port tcp dport $port accept"
    done
    # Fast failures instead of timeouts
    echo '        reject with icmpx admin-prohibited'
    echo '    }'
    echo '}'
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

[[ -f $PROFILE ]] || die "no firewall profile at $PROFILE (the launcher mounts it)"
read_profile "$PROFILE"

for a in "${ALLOWS[@]}"; do
    add_allow "$a"
done
if [[ $GITHUB_META == yes ]]; then
    add_github_meta
fi
if [[ $DNS == resolver ]]; then
    read_resolvers
fi

write_ruleset >"$TMP/ruleset.nft"
nft -f "$TMP/ruleset.nft" || die "nft could not load the rules ($PROFILE)"

# Self-check: a host that no profile allows must be unreachable
if curl -sS -o /dev/null --max-time 5 https://example.com 2>/dev/null; then
    reachable=yes
    for a in "${ALLOWS[@]}"; do
        if [[ $a == example.com || $a == example.com:443 ]]; then
            reachable=allowed
        fi
    done
    [[ $reachable == allowed ]] || die "self-check failed: https://example.com is still reachable"
fi

ports="$(printf '%s\n' "${!V4[@]}" "${!V6[@]}" | sort -nu | paste -sd, -)"
if [[ ${#DISPLAY_LINES[@]} -gt 0 ]]; then
    echo 'Firewall details:'
    for line in "${DISPLAY_LINES[@]}"; do
        printf '  %s\n' "$line"
    done
fi
echo "Firewall on: ${DESCRIPTION:-$PROFILE}; $COUNT addresses/ranges${ports:+ on TCP $ports}; DNS: $DNS"
