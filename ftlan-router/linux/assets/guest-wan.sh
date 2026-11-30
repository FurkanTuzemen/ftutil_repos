#!/bin/sh
set -eu
case "$SSH_ORIGINAL_COMMAND" in
    is-auto) [ "$(uci -q get mwan3.default_v4.use_policy)" = auto ]; exit;;
    is-5g) [ "$(uci -q get mwan3.default_v4.use_policy)" = prefer5g ]; exit;;
    select-auto) policy=auto;;
    select-5g) policy=prefer5g;;
    *) exit 64;;
esac
lock /var/lock/ftupsnap-wan.lock
trap 'lock -u /var/lock/ftupsnap-wan.lock' EXIT
if [ "$(uci -q get mwan3.default_v4.use_policy)" != "$policy" ]; then
    uci set "mwan3.default_v4.use_policy=$policy"
    uci commit mwan3
    /etc/init.d/mwan3 restart
fi
