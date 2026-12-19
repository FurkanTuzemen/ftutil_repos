#!/bin/sh
set -eu
router() { ssh -i "/var/lib/ftlan-router/admin-key" -o UserKnownHostsFile=/var/lib/ftlan-router/known_hosts -o BatchMode=yes -o StrictHostKeyChecking=yes root@192.168.50.1 "$@"; }
case "${1:-status}" in
status) router 'mwan3 status' ;;
auto|5g)
    router "SSH_ORIGINAL_COMMAND=select-$1 /usr/sbin/ftupsnap-wan"
    ;;
*) echo 'Usage: ftwan [status|auto|5g]' >&2; exit 2;;
esac
