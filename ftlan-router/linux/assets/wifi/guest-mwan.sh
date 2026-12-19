#!/bin/sh
# Apply once, immediately after installing the base dual-WAN configuration.
set -eu
test "$(uci get network.wifibak.ipaddr)" = 172.29.253.2
fw4 check
uci batch <<'UCI'
set mwan3.wifibak=interface
set mwan3.wifibak.enabled='1'
set mwan3.wifibak.family='ipv4'
set mwan3.wifibak.track_method='ping'
add_list mwan3.wifibak.track_ip='1.1.1.1'
add_list mwan3.wifibak.track_ip='8.8.8.8'
set mwan3.wifibak.reliability='1'
set mwan3.wifibak.size='1200'
set mwan3.wifibak.count='2'
set mwan3.wifibak.timeout='2'
set mwan3.wifibak.interval='5'
set mwan3.wifibak.down='3'
set mwan3.wifibak.up='2'
set mwan3.wan.initial_state='offline'
set mwan3.wan.size='1200'
set mwan3.wan.count='4'
set mwan3.wan.check_quality='1'
set mwan3.wan.failure_loss='30'
set mwan3.wan.recovery_loss='25'
set mwan3.wan.down='2'
set mwan3.wan.up='4'
set mwan3.cell.initial_state='offline'
set mwan3.wifi2=member
set mwan3.wifi2.interface='wifibak'
set mwan3.wifi2.metric='2'
set mwan3.wifi2.weight='1'
set mwan3.wan3=member
set mwan3.wan3.interface='wan'
set mwan3.wan3.metric='3'
set mwan3.wan3.weight='1'
set mwan3.cell3=member
set mwan3.cell3.interface='cell'
set mwan3.cell3.metric='3'
set mwan3.cell3.weight='1'
delete mwan3.auto.use_member
add_list mwan3.auto.use_member='wan1'
add_list mwan3.auto.use_member='wifi2'
add_list mwan3.auto.use_member='cell3'
delete mwan3.prefer5g.use_member
add_list mwan3.prefer5g.use_member='cell1'
add_list mwan3.prefer5g.use_member='wifi2'
add_list mwan3.prefer5g.use_member='wan3'
UCI
uci commit mwan3
