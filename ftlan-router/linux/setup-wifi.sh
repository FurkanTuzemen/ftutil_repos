#!/usr/bin/env bash
# Called by bootstrap before libvirt creates the guest.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
require_root
assets=$here/assets/wifi
state=/var/lib/ftlan-router
dest=/etc/ftlan-wifi
clone=ftlan-vdsl-5ghz
die() { echo "$*" >&2; exit 1; }

# Refer to existing credentials only through NetworkManager. Avoid changing
# the active management connection or forcing a band switch over SSH.
[[ -d /sys/class/net/wlan0/wireless ]] || die 'The relay requires wlan0.'
if [[ -n ${1:-} ]]; then
    original=$(nmcli -g connection.uuid connection show id "$1")
else
    original=$(cat "$state/wifi-profile")
fi
[[ $original =~ ^[a-fA-F0-9-]{36}$ ]] || die 'Choose one unambiguous saved Wi-Fi profile.'
[[ $(nmcli -g connection.type connection show uuid "$original") == 802-11-wireless ]] ||
    die 'Select a saved Wi-Fi connection.'
if [[ -s $state/wifi-profile ]]; then
    [[ $(cat "$state/wifi-profile") == "$original" ]] || die 'The saved relay profile has changed.'
else
    if nmcli connection show id "$clone" &>/dev/null ||
       ip link show br-ftwifi &>/dev/null || nft list table ip ftlan_wifi &>/dev/null ||
       ip -4 rule show | grep -Eq '^5100:|lookup 3099($| )' ||
       [[ -n $(ip -4 route show table 3099 2>/dev/null || true) ]]; then
        die 'Relay profile, bridge, nftables table or policy routing resources already in use.'
    fi
    printf '%s\n' "$original" > "$state/wifi-profile"
fi
if ! nmcli connection show id "$clone" &>/dev/null; then
    nmcli connection clone uuid "$original" "$clone"
fi
preferred=$(nmcli -g connection.uuid connection show id "$clone")
[[ $preferred =~ ^[a-fA-F0-9-]{36}$ && $preferred != "$original" ]] || die 'Ambiguous relay profile.'
nmcli connection modify uuid "$preferred" connection.interface-name wlan0 \
    802-11-wireless.band a 802-11-wireless.powersave 2 ipv4.route-metric 600 \
    connection.autoconnect yes connection.autoconnect-priority 70 connection.autoconnect-retries 2

install -d -m 0700 "$dest"
if [[ -n ${2:-} ]]; then
    cellular=$(nmcli -g connection.uuid connection show id "$2")
    [[ $cellular =~ ^[a-fA-F0-9-]{36}$ && $cellular != "$original" && $cellular != "$preferred" ]] ||
        die 'Select a distinct cellular Wi-Fi profile.'
    [[ $(nmcli -g connection.type connection show uuid "$cellular") == 802-11-wireless ]] ||
        die 'Select a saved cellular Wi-Fi connection.'
    if [[ ! -s $dest/cell-profile ]]; then
        if ip link show br-ftwifi.51 &>/dev/null || ip -4 rule show | grep -Eq '^5101:|lookup 3100($| )' ||
           [[ -n $(ip -4 route show table 3100 2>/dev/null || true) ]]; then
            die 'Cellular relay routing resources are in use.'
        fi
        printf '%s\n' "$cellular" > "$dest/cell-profile"
    else
        [[ $(cat "$dest/cell-profile") == "$cellular" ]] || die 'The cellular profile has changed.'
    fi
fi
printf '%s\n' "$original" "$preferred" > "$dest/profiles"
install -m 0755 "$assets/bridge" "$assets/maintain" "$dest/"
install -m 0600 "$assets/relay.nft" "$dest/"
install -Dm 0644 "$assets/85-ftlan-wifi-bridge.conf" /etc/NetworkManager/conf.d/85-ftlan-wifi-bridge.conf
nmcli general reload conf
install -m 0644 "$assets"/ftlan-wifi-*.service /etc/systemd/system/
install -d -m 0755 /etc/net-failover /etc/net-failover/config.d
install -m 0644 "$assets/net-failover.conf" /etc/net-failover/config.d/ftlan.conf
systemctl daemon-reload
systemctl enable ftlan-wifi-bridge.service ftlan-wifi-relay.service
systemctl restart ftlan-wifi-bridge.service
systemctl restart ftlan-wifi-relay.service
