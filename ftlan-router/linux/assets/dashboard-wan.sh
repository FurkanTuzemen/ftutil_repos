#!/bin/sh
case "$1" in is-auto|is-5g|select-auto|select-5g) ;; *) exit 64;; esac
exec ssh -T -n -i /etc/ftlan-upsnap/wan-key -o UserKnownHostsFile=/etc/ftlan-upsnap/known_hosts -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=3 root@192.168.50.1 "$1"
