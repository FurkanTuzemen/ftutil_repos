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
case "$cmd" in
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
