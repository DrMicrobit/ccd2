#!/bin/bash
# Required start hook of the firewall kit, run as node before the container
# command. Applies the profile only when the launcher also mounted the separate
# /etc/ccd2/firewall-auto marker. The marker is absent for --firewall off: the
# immutable /etc/ccd2/firewall.conf still exists there, so a later manual sudo
# call applies the same deferred profile. 90: after the other hooks, e.g. the
# claude kit's first-time install, which downloads.
#
# A .required.sh hook makes the contract entrypoint refuse to start the command
# if this fails. init-firewall.sh itself leaves the network locked down on an
# error, too, so this never gives an agent an unrestricted fallback.

if [[ ! -e /etc/ccd2/firewall-auto ]]; then
    exit 0
fi
if out="$(sudo -n /usr/local/bin/init-firewall.sh 2>&1)"; then
    while IFS= read -r line || [[ -n $line ]]; do
        if [[ $line == 'WARNING:'* ]]; then
            printf '%s\n' "$line" >&2
        else
            printf '%s\n' "$line"
        fi
    done <<<"$out"
else
    printf '%s\n' "$out" >&2
    exit 1
fi
