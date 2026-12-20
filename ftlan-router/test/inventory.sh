#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")/../linux" && pwd)
source "$here/inventory.sh"
declare policy ranking
inventory=$(mktemp)
trap 'rm -f -- "$inventory"' EXIT
check() {
    printf '%s\n' 'lan 02:00:00:00:00:01' 'vdsl 02:00:00:00:00:02' '5g 02:00:00:00:00:03' \
        "policy $1" > "$inventory"
    read_inventory "$inventory"
}
for order in cell-wan wan-wifibak-cell cellwifi-wifibak-wan-cell; do
    check "ranked $order"
    [[ $policy == ranked && $ranking == "$order" ]]
done
check prefer5g
[[ $policy == prefer5g && -z $ranking ]]
for order in cell-cell-wan cell-wan-cellwifi cell-unknown-wan wan-wifibak 'wan-cell extra'; do
    if check "ranked $order"; then exit 1; fi
done
echo 'PASS: custom inventory, presets, missing and invalid paths'
