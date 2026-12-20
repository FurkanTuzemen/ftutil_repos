#!/bin/sh
# The two wireless paths share a radio, but have independent tracking and NAT.
set -eu
[ -z "$(uci changes)" ]
port=$(uci get network.wifibak.device)
zone=$(uci show firewall | sed -n "s/^\(firewall\.[^=]*\)\.name='wan'$/\1/p")
test -n "$zone"
test "$(uci get mwan3.wifi2.interface)" = wifibak
if uci -q get network.cellwifi >/dev/null; then
    test "$(uci get network.cellwifi.device)" = "$port.51"
    test "$(uci get mwan3.cellwifi.enabled)" = 1
    exit 0
fi

trap 'uci revert network; uci revert firewall; uci revert mwan3' EXIT
uci set network.cellwifi=interface
uci set "network.cellwifi.device=$port.51"
uci batch <<'UCI'
set network.cellwifi.proto='static'
set network.cellwifi.ipaddr='172.29.253.6'
set network.cellwifi.netmask='255.255.255.252'
set network.cellwifi.gateway='172.29.253.5'
set network.cellwifi.metric='25'
add_list network.cellwifi.dns='172.29.253.5'
set mwan3.cellwifi=interface
set mwan3.cellwifi.enabled='1'
set mwan3.cellwifi.family='ipv4'
set mwan3.cellwifi.initial_state='offline'
set mwan3.cellwifi.track_method='ping'
add_list mwan3.cellwifi.track_ip='1.1.1.1'
add_list mwan3.cellwifi.track_ip='8.8.8.8'
set mwan3.cellwifi.reliability='1'
set mwan3.cellwifi.size='1200'
set mwan3.cellwifi.count='2'
set mwan3.cellwifi.timeout='2'
set mwan3.cellwifi.interval='5'
set mwan3.cellwifi.down='2'
set mwan3.cellwifi.up='2'
set mwan3.wifibak.initial_state='offline'
set mwan3.cwifi3=member
set mwan3.cwifi3.interface='cellwifi'
set mwan3.cwifi3.metric='3'
set mwan3.cwifi3.weight='1'
set mwan3.cwifi4=member
set mwan3.cwifi4.interface='cellwifi'
set mwan3.cwifi4.metric='4'
set mwan3.cwifi4.weight='1'
set mwan3.wan4=member
set mwan3.wan4.interface='wan'
set mwan3.wan4.metric='4'
set mwan3.wan4.weight='1'
delete mwan3.prefer5g.use_member
add_list mwan3.prefer5g.use_member='cell1'
add_list mwan3.prefer5g.use_member='wifi2'
add_list mwan3.prefer5g.use_member='cwifi3'
add_list mwan3.prefer5g.use_member='wan4'
add_list mwan3.auto.use_member='cwifi4'
UCI
uci add_list "$zone.network=cellwifi"
fw4 check
uci commit network
uci commit firewall
uci commit mwan3
trap - EXIT
