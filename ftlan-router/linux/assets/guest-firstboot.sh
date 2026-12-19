#!/bin/sh
# Apply interface roles using the MAC addresses assigned in the VM definition.
port_for_mac() {
    for file in /sys/class/net/*/address; do
        [ "$(cat "$file")" = "$1" ] || continue
        basename "$(dirname "$file")"
        return 0
    done
    return 1
}
lan=$(port_for_mac 52:54:00:50:00:01) || exit 1
vdsl=$(port_for_mac 52:54:00:50:00:02) || exit 1
cell=$(port_for_mac 52:54:00:50:00:03) || exit 1

# Wi-Fi stays on the host. Its optional relay appears as another virtio NIC.
cat >/etc/config/network <<EOF
config interface 'loopback'
    option device 'lo'
    option proto 'static'
    option ipaddr '127.0.0.1'
    option netmask '255.0.0.0'
config interface 'lan'
    option device '$lan'
    option proto 'static'
    option ipaddr '192.168.50.1'
    option netmask '255.255.255.0'
config interface 'wan'
    option device '$vdsl'
    option proto 'dhcp'
    option metric '10'
config interface 'cell'
    option device '$cell'
    option proto 'dhcp'
    option metric '20'
EOF

if wifi=$(port_for_mac 52:54:00:50:00:04); then
    cat >>/etc/config/network <<EOF
config interface 'wifibak'
    option device '$wifi'
    option proto 'static'
    option ipaddr '172.29.253.2'
    option netmask '255.255.255.252'
    option gateway '172.29.253.1'
    option metric '15'
    list dns '172.29.253.1'
EOF
fi

for zone in $(uci show firewall | sed -n "s/^\(firewall\.[^=]*\)\.name='wan'$/\1/p"); do
    uci add_list "$zone.network=cell"
    [ -z "$wifi" ] || uci add_list "$zone.network=wifibak"
done
uci set system.@system[0].hostname='ftLanRouter'
uci set dropbear.@dropbear[0].PasswordAuth='off'
uci set dropbear.@dropbear[0].RootPasswordAuth='off'
# The switch is isolated from both upstream DHCP servers.
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.ra
uci -q delete dhcp.lan.dhcpv6
uci commit
exit 0
