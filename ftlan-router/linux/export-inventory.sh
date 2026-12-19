#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
# Stdout is the inventory. Errors go to stderr.
for pair in 'lan br-lan-port' 'vdsl br-vdsl-port' '5g br-5g-port'; do
    read -r role profile <<< "$pair"
    mac=$(nmcli -e no -g 802-3-ethernet.mac-address connection show "$profile")
    [[ $mac =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]]
    printf '%s %s\n' "$role" "$mac"
done
key=${FTLAN_ADMIN_KEY:-$HOME/.ssh/ftlan-openwrt}
hosts=${FTLAN_KNOWN_HOSTS:-$HOME/.ssh/known_hosts}
if [[ ! -f $key && -r /var/lib/ftlan-router/admin-key ]]; then
    key=/var/lib/ftlan-router/admin-key
    hosts=/var/lib/ftlan-router/known_hosts
fi
ssh -i "$key" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$hosts" root@192.168.50.1 'sh -se' <<'GUEST'
printf 'policy %s\n' "$(uci get mwan3.default_v4.use_policy)"
for section in $(uci show dhcp | sed -n 's/^\(dhcp\.[^=]*\)=host$/\1/p'); do
    printf 'device %s %s %s\n' "$(uci get "$section.name")" "$(uci get "$section.ip")" "$(uci get "$section.mac")"
done
GUEST
