#!/bin/sh
# Run on OpenWrt with UCI. All files and pending changes stay under mktemp.
set -eu
assets=$(cd "$(dirname "$0")/../linux/assets" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir net config changes overrides
uci() {
    command uci -c "$work/config" -C "$work/overrides" -t "$work/changes" "$@"
}
# fw4 reads the real system configuration. Only check invocation here.
fw4() { [ "$1" = check ]; }
nic() {
    mkdir "net/$1"
    echo "52:54:00:50:00:$2" >"net/$1/address"
}
boot() {
    echo "config zone 'external'" > config/firewall
    echo "    option name 'wan'" >> config/firewall
    echo "config system" > config/system
    echo "config dropbear" > config/dropbear
    echo "config dhcp 'lan'" > config/dhcp
    cp "$assets/mwan3.conf" config/mwan3
    # Redirect only the hardware discovery and the generated network file.
    sed -e "s#/sys/class/net#$work/net#g" -e "s#/etc/config/network#$work/config/network#g" \
        "$assets/guest-firstboot.sh" > firstboot
    (set +e; . ./firstboot)
}
nic eth8 01
nic eth2 02
nic eth5 03
boot
[ "$(uci get network.lan.device)" = eth8 ]
[ "$(uci get firewall.external.network)" = cell ]
[ "$(uci get mwan3.auto.use_member)" = 'wan1 cell2' ]
if uci -q get network.wifibak; then exit 1; fi
echo 'PASS: original guest with three NICs'
nic eth7 04
boot
[ "$(uci get network.wifibak.device)" = eth7 ]
[ "$(uci get network.wifibak.dns)" = 172.29.253.1 ]
[ "$(uci get firewall.external.network)" = 'cell wifibak' ]
( . "$assets/wifi/guest-mwan.sh" )
[ "$(uci get mwan3.auto.use_member)" = 'wan1 wifi2 cell3' ]
[ "$(uci get mwan3.prefer5g.use_member)" = 'cell1 wan2 wifi3' ]
[ "$(uci get mwan3.wan.check_quality)" = 1 ]
[ "$(uci get mwan3.wan.size)" = 1200 ]
[ "$(uci get mwan3.wan.count)" = 4 ]
for pair in wan1:wan wifi2:wifibak cell3:cell cell1:cell wan2:wan wifi3:wifibak; do
    member=${pair%:*}
    [ "$(uci get "mwan3.$member.interface")" = "${pair#*:}" ]
    [ "$(uci get "mwan3.$member.metric")" = "$(echo "$member" | tail -c 2)" ]
done
echo 'PASS: fourth NIC by MAC, WAN firewall zone, both policy orders and link quality'
