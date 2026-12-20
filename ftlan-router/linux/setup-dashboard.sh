#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
source "$here/inventory.sh"
require_root
declare policy
declare -a devices
read_inventory "$1" || { echo 'Invalid inventory' >&2; exit 2; }
state=/var/lib/ftlan-router
data=/var/lib/ftlan-upsnap
keys=/etc/ftlan-upsnap
zip=$state/UpSnap_5.7.3_linux_arm64.zip
digest=f04ff1d255c0b8cdb817e47db5dfd5edda987756e1542ef7aa8074f584277deb
custom=$here/../upsnap/upsnap-linux-arm64
if [[ ! -x $custom ]] && { [[ ! -e $zip ]] || ! printf '%s  %s\n' "$digest" "$zip" | sha256sum -c --status; }; then
    curl -fL --retry 3 https://github.com/seriousm4x/UpSnap/releases/download/5.7.3/UpSnap_5.7.3_linux_arm64.zip -o "$zip.partial"
    printf '%s  %s\n' "$digest" "$zip.partial" | sha256sum -c -
    mv "$zip.partial" "$zip"
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
if [[ -x $custom ]]; then
    cp "$custom" "$tmp/upsnap"
elif [[ -s /etc/ftlan-wifi/cell-profile || $policy == ranked ]]; then
    echo 'Missing custom UpSnap build. See RUNNING.md.' >&2
    exit 1
else
    unzip -p "$zip" upsnap > "$tmp/upsnap"
fi
if ! cmp -s "$tmp/upsnap" /usr/local/bin/upsnap; then
    install -m 755 "$tmp/upsnap" /usr/local/bin/upsnap.new
    mv /usr/local/bin/upsnap.new /usr/local/bin/upsnap
fi
if ! id ftupsnap >/dev/null 2>&1; then
    useradd --system --user-group --home-dir "$data" --shell /usr/sbin/nologin ftupsnap
fi
install -d -m 750 -o ftupsnap -g ftupsnap "$data"
install -d -m 750 -o root -g ftupsnap "$keys"
if [[ ! -f $keys/wan-key ]]; then ssh-keygen -q -t ed25519 -N '' -f "$keys/wan-key"; fi
chown root:ftupsnap "$keys/wan-key"; chmod 640 "$keys/wan-key"
install -m 644 "$state/known_hosts" "$keys/known_hosts"
router() {
    ssh -i "$state/admin-key" -o UserKnownHostsFile="$state/known_hosts" -o StrictHostKeyChecking=yes -o BatchMode=yes root@192.168.50.1 "$@"
}
router 'cat >/tmp/ftupsnap-wan && chmod 755 /tmp/ftupsnap-wan && mv /tmp/ftupsnap-wan /usr/sbin/ftupsnap-wan' < "$here/assets/guest-wan.sh"
printf 'command="/usr/sbin/ftupsnap-wan",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty %s\n' "$(cat "$keys/wan-key.pub")" |
    router 'IFS= read -r line && { grep -Fxq "$line" /etc/dropbear/authorized_keys || echo "$line" >> /etc/dropbear/authorized_keys; }'
install -m 755 "$here/assets/dashboard-wan.sh" /usr/local/bin/upsnap-wan
if [[ ! -s $state/upsnap-password ]]; then (umask 077; openssl rand -hex 20 > "$state/upsnap-password"); fi
email="router-admin@ftlanpi.home.arpa"
install -m 644 "$here/assets/ftlan-upsnap.service" "$here/assets/ftlan-upsnap-access.service" /etc/systemd/system/
tail_ip=$(tailscale ip -4)
[[ $tail_ip =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
cat > /etc/systemd/system/ftlan-upsnap-access.socket <<UNIT
[Unit]
Description=UpSnap tailnet dashboard listener
[Socket]
ListenStream=$tail_ip:8090
FreeBind=yes
[Install]
WantedBy=sockets.target
UNIT
systemctl daemon-reload
systemctl enable ftlan-upsnap.service ftlan-upsnap-access.socket
systemctl restart ftlan-upsnap.service
curl --fail --silent --retry 15 --retry-connrefused --retry-delay 1 http://127.0.0.1:8090/api/health >/dev/null
if [[ ! -e $state/dashboard-admin-ready ]]; then
    runuser -u ftupsnap -- /usr/local/bin/upsnap superuser upsert "$email" "$(cat "$state/upsnap-password")" --dir="$data/pb_data"
    touch "$state/dashboard-admin-ready"
fi
systemctl stop ftlan-upsnap-access.service
systemctl restart ftlan-upsnap-access.socket
printf '%s\n' "${devices[@]}" | python3 "$here/seed-dashboard.py" http://127.0.0.1:8090 "$email" "$state/upsnap-password"
