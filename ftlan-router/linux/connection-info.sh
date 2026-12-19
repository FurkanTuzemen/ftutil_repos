#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
printf 'Pi SSH: ssh <pi-user>@192.168.50.2\nOpenWrt LuCI: https://192.168.50.1/ (root)\nWAN status: sudo ftwan status\n'
if addr=$(tailscale ip -4 2>/dev/null); then printf 'UpSnap: http://%s:8090/\n' "$addr"; fi
printf 'Dashboard user: router-admin@ftlanpi.home.arpa\nPasswords on the rebuilt Pi: sudo cat /var/lib/ftlan-router/{luci,upsnap}-password\n'
