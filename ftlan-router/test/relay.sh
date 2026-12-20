#!/usr/bin/env bash
# Run as an ordinary Linux user. Only the private namespaces have NET_ADMIN.
set -euo pipefail
assets=$(cd "$(dirname "$0")/../linux/assets/wifi" && pwd)
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
(( EUID != 0 )) || { echo 'Run without sudo.' >&2; exit 1; }
unshare --user --map-root-user --net --mount --propagation private bash -seu "$assets" <<'TEST'
set -o pipefail
mount -t sysfs sysfs /sys
[[ $(ls /sys/class/net) == lo ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
cp "$1/relay.nft" .
for file in bridge maintain; do
    sed -e "s|/etc/ftlan-wifi|$work|g" -e "s|^export PATH=|export PATH=$work:|" \
        -e "s|/run/ftlan-wifi-active|$work/active|" -e 's/^    sleep 7$/    break/' "$1/$file" > "$file"
done
chmod +x bridge maintain
printf '%s\n' '#!/bin/sh' 'echo "$ACTIVE"' > nmcli
printf '%s\n' '#!/bin/sh' 'echo "Power save: off"' > iw
chmod +x nmcli iw
printf '%s\n' original preferred >profiles

# No libvirt, real Wi-Fi device, host route or uplink required.
ip link add wlan0 type dummy
ip link set wlan0 up
ip addr add 192.168.1.20/24 dev wlan0
ip route add default via 192.168.1.1 dev wlan0
./bridge
./bridge
[[ $(ip -4 rule show | grep -c '^5100:') == 1 ]]
ip -4 route show table 3099 | grep -q '^unreachable default'
nft list chain ip ftlan_wifi dns | grep -q 'dnat to 192.168.1.1'
nft list chain ip ftlan_wifi postrouting | grep -q masquerade
ACTIVE=original ./maintain
ip -4 route show table 3099 | grep -q '^default via 192.168.1.1 dev wlan0'
ACTIVE=unrelated ./maintain
[[ $(ip -4 route show table 3099) == 'unreachable default metric 32760'* ]]
nft delete table ip ftlan_wifi
ip rule del pref 5100
ACTIVE=preferred ./maintain
nft list chain ip ftlan_wifi forward | grep -q '52:54:00:50:00:04'
ip -4 rule show | grep -q 'iif br-ftwifi lookup 3099'
ip route del default via 192.168.1.1 dev wlan0
ACTIVE=preferred ./maintain
[[ $(ip -4 route show table 3099) == 'unreachable default metric 32760'* ]]
echo 'PASS: repeated setup, DNS and NAT, profile guard, rule repair, gateway loss'

echo cellular >cell-profile
printf '%s\n' '#!/bin/sh' 'shift 4' 'exec "$@"' >setpriv
chmod +x setpriv
cat >upsnap-wan <<'EOF'
#!/bin/sh
echo "order $ORDER"
echo 'online cell'
echo 'active cell'
EOF
cat >nmcli <<'EOF'
#!/bin/sh
case "$1" in -g) echo "$ACTIVE";; -w) echo "$*" >>calls;; esac
EOF
chmod +x upsnap-wan
./bridge
./bridge
export ORDER='cell wifibak cellwifi wan'
ip route add default via 192.168.1.1 dev wlan0
ACTIVE=preferred ./maintain
[[ $(cat active) == wifibak && ! -f calls ]]
ORDER='cell cellwifi wifibak wan' ACTIVE=preferred ./maintain
grep -q 'up uuid cellular' calls
ip route del default via 192.168.1.1 dev wlan0
ip addr add 192.168.31.20/24 dev wlan0
ip route add default via 192.168.31.1 dev wlan0
ACTIVE=cellular ./maintain
grep -q 'up uuid preferred' calls
[[ $(cat active) == cellwifi ]]
ip -4 route show table 3100 | grep -q '^default via 192.168.31.1 dev wlan0'
[[ $(ip -4 route show table 3099) == 'unreachable default metric 32760'* ]]
nft list chain ip ftlan_wifi dns | grep -q 'dnat to 192.168.31.1'
echo 'PASS: cellular VLAN, radio priority, station changes and route isolation'
TEST
