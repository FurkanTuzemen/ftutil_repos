#!/bin/sh
# Forced command for the dashboard key. Never evaluate an SSH command as shell.
set -efu
export LC_ALL=C
cmd=${SSH_ORIGINAL_COMMAND:-}
saved_order() {
    policy=$(uci get mwan3.default_v4.use_policy)
    case "$policy" in auto|prefer5g|ranked) ;; *) exit 65;; esac
    for m in $(uci get "mwan3.$policy.use_member"); do
        uci get "mwan3.$m.interface"
    done
}
# Fixed, bounded probes. The dashboard never supplies a device, host or size.
# Measure paths sharing one ISP sequentially to avoid splitting its bandwidth.
transfer() (
    link=$1 dev=$2 direction=$3
    set -- curl -4 --interface "$dev" -fs --connect-timeout 4 --max-time 7 -o /dev/null
    if [ "$direction" = down ]; then
        bytes=1048576
        data=$(mwan3 use "$link" "$@" --max-filesize "$bytes" \
            -w 'sample %{http_code} %{size_download} %{time_starttransfer} %{time_total}\n' \
            "https://speed.cloudflare.com/__down?bytes=$bytes" 2>/dev/null) || return 0
    else
        bytes=262144
        data=$(head -c "$bytes" /dev/zero | mwan3 use "$link" "$@" --max-filesize 4096 \
            -H 'Content-Type: application/octet-stream' --data-binary @- \
            -w 'sample %{http_code} %{size_upload} %{time_pretransfer} %{time_starttransfer}\n' \
            https://speed.cloudflare.com/__up 2>/dev/null) || return 0
    fi
    printf '%s\n' "$data" | awk -v size="$bytes" '
        $1=="sample" && $2==200 && $3==size && $5>$4 {
            printf "%.3f", size * 8 / (($5 - $4) * 1000000)
        }'
)

probe_group() (
    for link in "$@"; do
        case " $online " in *" $link "*) ;; *) continue;; esac
        dev=$(uci -q get "network.$link.device") || continue
        # Ping before transferring data, so our own transfer cannot inflate RTT.
        delay=$(mwan3 use "$link" ping -4 -q -I "$dev" -c 3 -W 1 -w 4 1.1.1.1 2>/dev/null |
            awk '/^round-trip / {split($0,part," = "); split(part[2],ms,"/"); print ms[2]}')
        down=$(transfer "$link" "$dev" down)
        up=$(transfer "$link" "$dev" up)
        printf 'sample %s %s %s %s\n' "$link" "${down:--}" "${up:--}" "${delay:--}"
    done
)

measure() {
    exec 9>/var/lock/ftupsnap-measure.lock
    flock -n 9 || exit 75
    online=$(mwan3 interfaces | awk '$1=="interface" && $4=="online" {printf "%s ",$2}')
    probe_group cell cellwifi &
    cellular=$!
    probe_group wan wifibak
    wait "$cellular"
}

case "$cmd" in
    measure) measure; exit;;
    is-auto) [ "$(uci -q get mwan3.default_v4.use_policy)" = auto ]; exit;;
    is-5g) [ "$(uci -q get mwan3.default_v4.use_policy)" = prefer5g ]; exit;;
    status)
        policy=$(uci get mwan3.default_v4.use_policy)
        printf 'order'
        for link in $(saved_order); do printf ' %s' "$link"; done
        printf '\n'
        mwan3 interfaces | awk '$1=="interface" && $4=="online" {print "online", $2}'
        mwan3 policies | awk -v target="$policy:" '$1==target {getline; if ($2=="(100%)") print "active", $1; exit}'
        exit;;
    select-auto) policy=auto;;
    select-5g) policy=prefer5g;;
    order-*)
        policy=ranked
        order=$(printf '%s' "${cmd#order-}" | tr '-' ' ')
        case "$order" in *[!a-z\ ]*|"") exit 64;; esac
        seen=''
        for link in $order; do
            case "$link" in cell|wan|wifibak|cellwifi) ;; *) exit 64;; esac
            case " $seen " in *" $link "*) exit 64;; esac
            [ "$(uci -q get "mwan3.$link.enabled")" = 1 ] || exit 64
            seen="${seen:+$seen }$link"
        done
        [ "$order" = "$seen" ] || exit 64
        for link in cell wan wifibak cellwifi; do
            if [ "$(uci -q get "mwan3.$link.enabled")" = 1 ]; then
                case " $seen " in *" $link "*) ;; *) exit 64;; esac
            fi
        done;;
    *) exit 64;;
esac

lock /var/lock/ftupsnap-wan.lock
trap 'lock -u /var/lock/ftupsnap-wan.lock' EXIT
[ -z "$(uci changes mwan3)" ] || exit 75
if [ "$policy" = ranked ]; then
    [ "$(saved_order | xargs)" != "$order" ] || exit 0
elif [ "$(uci get mwan3.default_v4.use_policy)" = "$policy" ]; then
    exit 0
fi

# On the pinned OpenWrt release, refresh the same chains as a hotplug event.
# Keep the trackers running so every save does not put all paths back offline.
refresh_rules() (
    set +efu
    . /lib/functions.sh
    . /lib/functions/network.sh
    . /lib/mwan3/mwan3.sh
    export initscript=/etc/init.d/mwan3
    . /lib/functions/procd.sh
    export SCRIPTNAME=ftupsnap-wan
    procd_lock
    mwan3_init
    mwan3_set_policies_iptables
    mwan3_set_user_rules
    mwan3 rules | awk -v wanted="$1" '$4 == wanted {found=1} END {exit !found}'
)

# Only the selected policy and its members change. Preserve all tracking settings.
previous=$(mktemp)
uci export mwan3 > "$previous"
restore() {
    uci revert mwan3
    uci import mwan3 < "$previous"
    uci commit mwan3
    /etc/init.d/mwan3 restart
}
finish() {
    result=$?
    trap - EXIT
    set +e
    if [ "$result" != 0 ]; then restore; fi
    rm -f "$previous"
    lock -u /var/lock/ftupsnap-wan.lock
    exit "$result"
}
trap finish EXIT
if [ "$policy" = ranked ]; then
    uci set mwan3.ranked=policy
    uci -q delete mwan3.ranked.use_member || true
    rank=0
    for link in $order; do
        rank=$((rank+1))
        uci set "mwan3.ft_$link=member"
        uci set "mwan3.ft_$link.interface=$link"
        uci set "mwan3.ft_$link.metric=$rank"
        uci set "mwan3.ft_$link.weight=1"
        uci add_list "mwan3.ranked.use_member=ft_$link"
    done
fi
uci set "mwan3.default_v4.use_policy=$policy"
uci commit mwan3
if ! refresh_rules "$policy"; then /etc/init.d/mwan3 restart; fi
