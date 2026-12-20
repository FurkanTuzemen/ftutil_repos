#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
source "$here/inventory.sh"
require_root
if [[ $# != 1 && ! ( ( $# == 3 || $# == 5 ) && $2 == --wifi-profile && -n $3 &&
      ( $# == 3 || ( $4 == --cell-wifi-profile && -n $5 ) ) ) ]]; then
    echo "Usage: sudo $0 INVENTORY [--wifi-profile NAME [--cell-wifi-profile NAME]]" >&2
    exit 2
fi
declare -A adapters
declare -a devices
declare policy ranking
read_inventory "$1" || { echo 'Invalid router inventory. See RUNNING.md.' >&2; exit 2; }
source /etc/os-release
[[ $(uname -m) == aarch64 && ${VERSION_CODENAME:-} == trixie && -c /dev/kvm ]]
state=/var/lib/ftlan-router
disk=/var/lib/libvirt/images/ftlan-router.qcow2
vm=ftLanRouter
exec 9>/run/ftlan-bootstrap.lock
flock -n 9 || { echo 'Bootstrap is already running.' >&2; exit 1; }
virsh_sys() { virsh -c qemu:///system "$@"; }
if [[ ! -f $state/managed ]] && { [[ -e $disk ]] || { command_exists virsh && virsh_sys dominfo "$vm" >/dev/null 2>&1; }; }; then
    echo 'An existing router was found. Use export-inventory.sh on it and bootstrap a fresh installation.' >&2
    exit 1
fi

# First boot configures OpenWrt by NIC identity. Never change a running
# three-port installation into a four-port one during a bootstrap rerun.
wifi_network=()
wifi_packages=()
if [[ $# == 5 || -s /etc/ftlan-wifi/cell-profile || $policy == ranked ]]; then
    [[ -x $here/../upsnap/upsnap-linux-arm64 ]] || { echo 'Build the priority dashboard first. See RUNNING.md.' >&2; exit 1; }
    if [[ $# == 5 && -e $state/mwan-configured && ! -s /etc/ftlan-wifi/cell-profile ]]; then
        echo 'Use a fresh image to add the cellular Wi-Fi relay.' >&2
        exit 1
    fi
fi
if [[ -s $state/wifi-profile || $# -ge 3 ]]; then
    if [[ ! -s $state/wifi-profile ]] && { [[ -e $disk ]] || { command_exists virsh && virsh_sys dominfo "$vm" >/dev/null 2>&1; }; }; then
        echo 'The Wi-Fi relay must be selected before creating the guest image. See RUNNING.md.' >&2
        exit 1
    fi
    wifi_packages=(iw nftables iproute2 iputils-ping)
    wifi_network=(--network "bridge=br-ftwifi,model=virtio,mac=52:54:00:50:00:04")
fi

if [[ $policy == ranked ]]; then
    expected=2
    if (( ${#wifi_network[@]} )); then expected=3; fi
    if [[ $# == 5 || -s /etc/ftlan-wifi/cell-profile ]]; then expected=4; fi
    IFS=- read -ra ranked_links <<< "$ranking"
    if (( ${#ranked_links[@]} != expected )); then
        echo 'The saved ranking must match the supplied Wi-Fi profiles.' >&2
        exit 2
    fi
fi

# Resolve all three physical ports before changing any connection.
declare -A ports=()
for role in lan vdsl 5g; do
    for path in /sys/class/net/*; do
        [[ -e $path/device && $(cat "$path/address") == "${adapters[$role]}" ]] || continue
        ports[$role]=${path##*/}; break
    done
    [[ -n ${ports[$role]:-} ]] || { echo "Missing $role adapter: ${adapters[$role]}" >&2; exit 1; }
done
install -d -m 700 "$state"
touch "$state/managed"
umask 022
export DEBIAN_FRONTEND=noninteractive
if ! command_exists tailscale; then
    curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg -o /usr/share/keyrings/tailscale-archive-keyring.gpg
    curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.tailscale-keyring.list -o /etc/apt/sources.list.d/tailscale.list
fi
apt-get update
apt-get install -y --no-install-recommends network-manager tailscale qemu-system-arm qemu-utils qemu-efi-aarch64 \
    libvirt-daemon-system libvirt-clients virtinst e2fsprogs openssh-client openssl curl python3 unzip nmap busybox wakeonlan "${wifi_packages[@]}"
systemctl enable --now libvirtd.socket tailscaled
if ! tailscale ip -4 >/dev/null 2>&1; then
    tailscale up --accept-dns=false --accept-routes=false
fi
umask 077
if (( ${#wifi_network[@]} )); then
    bash "$here/setup-wifi.sh" "${3:-}" "${5:-}"
fi
if [[ ! -f $state/admin-key ]]; then ssh-keygen -q -t ed25519 -N '' -f "$state/admin-key"; fi
if [[ ! -s $state/luci-password ]]; then openssl rand -hex 20 > "$state/luci-password"; fi
if [[ ! -e $disk ]]; then
    image=openwrt-25.12.6-armsr-armv8-generic-ext4-combined-efi.img.gz
    curl -fL --retry 3 "https://downloads.openwrt.org/releases/25.12.6/targets/armsr/armv8/$image" -o "$state/$image"
    install -d /var/lib/libvirt/images
    bash "$here/prepare-image.sh" "$state/$image" "$state/admin-key.pub" "$state/luci-password" "$disk"
fi

for role in lan vdsl 5g; do
    bridge=br-$role; port=${ports[$role]}
    if ! nmcli -g connection.id connection show "$bridge" >/dev/null 2>&1; then
        opts=(ipv4.method disabled)
        if [[ $role == lan ]]; then opts=(ipv4.method manual ipv4.addresses 192.168.50.2/24); fi
        nmcli connection add type bridge ifname "$bridge" con-name "$bridge" bridge.stp no ipv6.method disabled "${opts[@]}"
    fi
    profile=$bridge-port
    if ! nmcli connection show "$profile" >/dev/null 2>&1; then
        nmcli connection add type ethernet ifname "$port" con-name "$profile" master "$bridge" 802-3-ethernet.mac-address "${adapters[$role]}"
    fi
    nmcli connection modify "$profile" connection.interface-name "" 802-3-ethernet.mac-address "${adapters[$role]}" \
        connection.autoconnect yes connection.autoconnect-priority 100
    if [[ $(nmcli -g GENERAL.CONNECTION device show "$port") != "$profile" ]]; then
        nmcli --wait 20 connection up "$profile" ifname "$port"
    fi
    [[ $(basename "$(readlink "/sys/class/net/$port/master")") == "$bridge" ]]
done
if nmcli connection show netplan-eth0 >/dev/null 2>&1; then
    nmcli connection modify netplan-eth0 connection.autoconnect no
fi

if ! virsh_sys dominfo "$vm" >/dev/null 2>&1; then
    virt-install --connect qemu:///system --name "$vm" --memory 768 --vcpus 2 --arch aarch64 --machine virt \
        --virt-type kvm --cpu host-passthrough --os-variant generic --import --graphics none --noautoconsole \
        --boot loader=/usr/share/AAVMF/AAVMF_CODE.no-secboot.fd,loader.readonly=yes,loader.type=pflash,nvram.template=/usr/share/AAVMF/AAVMF_VARS.fd \
        --disk "path=$disk,bus=virtio,format=qcow2" \
        --network bridge=br-lan,model=virtio,mac=52:54:00:50:00:01 \
        --network bridge=br-vdsl,model=virtio,mac=52:54:00:50:00:02 \
        --network bridge=br-5g,model=virtio,mac=52:54:00:50:00:03 \
        "${wifi_network[@]}"
fi
virsh_sys autostart "$vm"
[[ $(virsh_sys domstate "$vm") == running ]] || virsh_sys start "$vm"

ssh_opts=(-i "$state/admin-key" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=3 -o UserKnownHostsFile="$state/known_hosts")
router() { ssh "${ssh_opts[@]}" -o StrictHostKeyChecking=yes root@192.168.50.1 "$@"; }
for ((i=0; i<60; i++)); do
    if ssh -n "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new root@192.168.50.1 'test "$(cat /proc/sys/kernel/hostname)" = ftLanRouter' 2>/dev/null; then break; fi
    sleep 2
done
router 'test "$(cat /proc/sys/kernel/hostname)" = ftLanRouter'  # Authenticate before configuring anything.
# On a new image netifd can acquire a DHCP lease before upstream DNS settles.
for attempt in 1 2 3; do
    if router 'apk update && apk add mwan3 luci-app-mwan3 luci-ssl etherwake luci-app-wol curl'; then break; fi
    (( attempt < 3 )) || { echo 'Guest package installation failed; verify WAN and rerun.' >&2; exit 1; }
    sleep 5
done
if [[ ! -e $state/mwan-configured ]]; then
    router 'cat >/tmp/ftlan-mwan3 && mv /tmp/ftlan-mwan3 /etc/config/mwan3' < "$here/assets/mwan3.conf"
    if (( ${#wifi_network[@]} )); then
        router 'sh -s' < "$here/assets/wifi/guest-mwan.sh"
        if [[ -s /etc/ftlan-wifi/cell-profile ]]; then
            router 'sh -s' < "$here/assets/wifi/guest-cell.sh"
            router 'ubus call network reload && /etc/init.d/firewall reload'
        fi
    fi
    if [[ $policy == ranked ]]; then
        router "SSH_ORIGINAL_COMMAND=order-$ranking sh -s" < "$here/assets/guest-wan.sh"
    else
        router "uci set mwan3.default_v4.use_policy=$policy && uci commit mwan3"
    fi
    router '/etc/init.d/mwan3 enable && /etc/init.d/mwan3 restart'
    touch "$state/mwan-configured"
fi
for entry in "${devices[@]}"; do
    read -r name ip mac <<< "$entry"
    section=ftlan_${mac//:/}
    router "uci set dhcp.$section=host && uci set dhcp.$section.name='$name' && uci set dhcp.$section.ip='$ip' && uci set dhcp.$section.mac='$mac'"
done
router 'uci commit dhcp && /etc/init.d/dnsmasq reload'
nmcli connection modify br-lan ipv4.gateway 192.168.50.1 ipv4.dns 192.168.50.1 ipv4.route-metric 50 ipv4.never-default no
nmcli device reapply br-lan
if (( ${#wifi_network[@]} )); then
    bash "$here/../../net-failover/linux/bootstrap.sh"
fi
install -m 755 "$here/assets/ftwan.sh" /usr/local/bin/ftwan
bash "$here/setup-dashboard.sh" "$1"
bash "$here/connection-info.sh"
