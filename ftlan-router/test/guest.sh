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
[ "$(uci get mwan3.prefer5g.use_member)" = 'cell1 wan2' ]
if uci -q get network.wifibak; then exit 1; fi
echo 'PASS: original guest with three NICs'
nic eth7 04
boot
[ "$(uci get network.wifibak.device)" = eth7 ]
[ "$(uci get network.wifibak.dns)" = 172.29.253.1 ]
[ "$(uci get firewall.external.network)" = 'cell wifibak' ]
( . "$assets/wifi/guest-mwan.sh" )
[ "$(uci get mwan3.auto.use_member)" = 'wan1 wifi2 cell3' ]
[ "$(uci get mwan3.prefer5g.use_member)" = 'cell1 wifi2 wan3' ]
[ "$(uci get mwan3.wan.check_quality)" = 1 ]
[ "$(uci get mwan3.wan.size)" = 1200 ]
[ "$(uci get mwan3.wan.count)" = 4 ]
for pair in wan1:wan wifi2:wifibak cell3:cell cell1:cell wan3:wan; do
    member=${pair%:*}
    [ "$(uci get "mwan3.$member.interface")" = "${pair#*:}" ]
    [ "$(uci get "mwan3.$member.metric")" = "$(echo "$member" | tail -c 2)" ]
done
echo 'PASS: fourth NIC by MAC, WAN firewall zone, both policy orders and link quality'

# Exercise the actual preference switch without locking or restarting live services.
lock() { :; }
mock_mwan3() { [ "$1" = restart ]; }
sed -e '/^refresh_rules() (/,/^)/c\
refresh_rules() { return 0; }' -e 's|/etc/init.d/mwan3|mock_mwan3|g' "$assets/guest-wan.sh" > guest-wan
if grep -q '/lib/mwan3' guest-wan; then exit 1; fi
for choice in 5g auto 5g; do
    (export SSH_ORIGINAL_COMMAND="select-$choice"; . ./guest-wan)
    [ -z "$(uci changes mwan3)" ]
    (export SSH_ORIGINAL_COMMAND="is-$choice"; . ./guest-wan)
done
[ "$(uci get mwan3.default_v4.use_policy)" = prefer5g ]
[ "$(uci get mwan3.prefer5g.use_member)" = 'cell1 wifi2 wan3' ]
[ "$(uci get mwan3.auto.use_member)" = 'wan1 wifi2 cell3' ]
echo 'PASS: saved 5G preference, Wi-Fi second, wired VDSL last after switching modes'

( . "$assets/wifi/guest-cell.sh" )
( . "$assets/wifi/guest-cell.sh" )
[ "$(uci get network.cellwifi.device)" = eth7.51 ]
[ "$(uci get firewall.external.network)" = 'cell wifibak cellwifi' ]
[ "$(uci get mwan3.prefer5g.use_member)" = 'cell1 wifi2 cwifi3 wan4' ]
[ "$(uci get mwan3.auto.use_member)" = 'wan1 wifi2 cell3 cwifi4' ]
mwan3() {
    case "$1" in
        interfaces) printf ' interface cellwifi is online\n interface wan is offline\n';;
        policies) printf 'ranked:\n cellwifi (100%%)\n';;
    esac
}
for bad in cell-wan-cellwifi cell-cell-wan-wifibak wan-wifibak-foo-cell cell--wan-wifibak-cellwifi; do
    if (export SSH_ORIGINAL_COMMAND="order-$bad"; . ./guest-wan); then exit 1; fi
done
[ "$(uci get mwan3.default_v4.use_policy)" = prefer5g ]
for first in wan cell wifibak cellwifi; do
    for second in wan cell wifibak cellwifi; do
        [ "$first" != "$second" ] || continue
        for third in wan cell wifibak cellwifi; do
            [ "$third" != "$first" ] && [ "$third" != "$second" ] || continue
            for fourth in wan cell wifibak cellwifi; do
                case "$fourth" in "$first"|"$second"|"$third") continue;; esac
                (export SSH_ORIGINAL_COMMAND="order-$first-$second-$third-$fourth"; . ./guest-wan)
                [ "$(uci get mwan3.default_v4.use_policy)" = ranked ]
                [ -z "$(uci changes mwan3)" ]
                pos=0
                for path in "$first" "$second" "$third" "$fourth"; do
                    pos=$((pos+1))
                    [ "$(uci get "mwan3.ft_$path.metric")" = "$pos" ]
                    [ "$(uci get "mwan3.ft_$path.interface")" = "$path" ]
                done
                report=$(export SSH_ORIGINAL_COMMAND=status; . ./guest-wan)
                echo "$report" | grep -Fxq "order $first $second $third $fourth"
                echo "$report" | grep -Fxq 'active cellwifi'
            done
        done
    done
done
echo 'PASS: VLAN, four-path failover, all 24 rankings, bad orders rejected'

# No external traffic in tests. Use a private lock and deterministic probe data.
sed 's|/var/lock/ftupsnap-measure.lock|./measure.lock|' guest-wan > guest-measure
mwan3() {
    if [ "$1" = interfaces ]; then
        printf ' interface wan is offline\n interface wifibak is online\n interface cell is online\n interface cellwifi is connecting\n'
        return
    fi
    echo "$*" >> queries
    case "$*" in
        'use cell ping '*|'use wifibak ping '*)
            echo 'round-trip min/avg/max = 2.0/15.75/25.0 ms';;
        'use cell curl '*__down*) return 28;;
        'use wifibak curl '*__down*) echo 'sample 200 1048576 1.0 1.5';;
        'use cell curl '*__up*)
            [ "$(wc -c)" -eq 262144 ] && echo 'sample 200 262144 0.5 1.5';;
        'use wifibak curl '*__up*) cat >/dev/null; echo 'sample 200 12 0.1 0.2';;
        *) return 1;;
    esac
}
(export SSH_ORIGINAL_COMMAND=measure; . ./guest-measure) > samples
grep -Fxq 'sample cell - 2.097 15.75' samples
grep -Fxq 'sample wifibak 16.777 - 15.75' samples
[ "$(wc -l < queries)" -eq 6 ]
echo 'PASS: speed units, average RTT, bounded upload, offline paths skipped, partial failures'
