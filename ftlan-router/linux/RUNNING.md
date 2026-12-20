# Rebuild and operate ftLanPi

## 1. Save the hardware inventory before reimaging

Run this from the project checkout on the **existing Pi**, as the account with its OpenWrt administration key. The exporter reads the saved NetworkManager port profiles and the router's WAN preference and DHCP reservations. Each named PC reservation becomes an UpSnap wake card. The output contains hardware addresses. Store a copy off the SD card.

```bash
cd ~/ftutil_repos/ftlan-router/linux
umask 077
bash export-inventory.sh > ~/ftlan-inventory.tmp && mv ~/ftlan-inventory.tmp ~/ftlan-inventory.txt
```

On your workstation, copy it off the Pi with `scp <pi-user>@<pi-address>:ftlan-inventory.txt .`. On a Pi rebuilt by this project, use `sudo bash export-inventory.sh` to read the root-owned guest key. The file contains the three physical adapters, the preference (`auto`, `prefer5g` or `ranked` with a full order), and one row per PC. It recreates the LAN settings and cards. New installations generate new passwords and keys and require Tailscale sign-in. Extra UpSnap users, schedules, historic logs and custom commands are outside the inventory.

If the old card is unavailable, write an inventory using this format. Replace every example MAC address with the actual wired MAC. Use `ip -br link` on the Pi and unplug one USB adapter at a time to identify it. Each reserved address must be unique within `192.168.50.3–254`. The installer accepts an inventory with no device rows.

```text
lan 02:11:22:33:44:01
vdsl 02:11:22:33:44:02
5g 02:11:22:33:44:03
policy prefer5g
device Office-PC 192.168.50.120 02:11:22:33:44:04
```

## 2. Prepare the replacement Pi

In Raspberry Pi Imager select **Raspberry Pi 5 → Raspberry Pi OS Lite (64-bit), Trixie**. Set the hostname, user, SSH access and management Wi-Fi. Boot the new card with the cabling shown in the project README. Use Wi-Fi SSH or a local keyboard and display during installation. Configuring bridges can interrupt an SSH session using one of the three router adapters. The Pi needs outbound HTTPS before OpenWrt starts. Allow at least 2 GB free for packages and working files. Configure Vodafone PPPoE on the Keenetic and confirm that the 5G router has internet.

```bash
sudo apt-get update
sudo apt-get install -y git curl ca-certificates
git clone https://github.com/FurkanTuzemen/ftutil_repos.git ~/ftutil_repos
cd ~/ftutil_repos/ftlan-router/linux
sudo bash bootstrap.sh ~/ftlan-inventory.txt
```

Copy the inventory onto the new Pi before running the last command. If using a task branch before it has merged, switch the checkout to that branch first. Complete the Tailscale login URL when prompted. Bootstrap checks the adapter identities before taking over the ports, verifies the pinned ARM images, creates the VM disk once, starts the VM, installs the guest packages, reapplies DHCP reservations and creates the UpSnap records. The guest uses the non-Secure-Boot AAVMF firmware. The installer pins the guest SSH host key on first contact on the isolated switch LAN.

If a download or Tailscale login is interrupted, rerun the same command on the replacement Pi. Keep its private state in `/var/lib/ftlan-router`. Reruns preserve credentials, VM disk and the WAN preference selected since installation. Adding device rows updates the corresponding reservations and cards. Removing a row does not delete an existing device. If replacing an adapter, update its role's MAC in the inventory before rerunning. Bootstrap detects the original hand-built VM and exits before adopting it. Test rebuilds on a spare card or Pi with an isolated switch.

### Four connections in UpSnap

Use the following bootstrap command in place of the basic one for a **fresh
build**. The checked-in UpSnap extension adds an administrator-only editor
to the existing home page. Build it on a workstation using Git, Go 1.27,
Node 24 and pnpm 10. The build script checks the upstream revision, uses
the frozen frontend dependencies, runs the Go order tests and cross-compiles
for Linux arm64. See [the upstream license](../upsnap/UPSTREAM-LICENSE).

```bash
# From the repository root on the workstation
bash ftlan-router/upsnap/build.sh
scp ftlan-router/upsnap/upsnap-linux-arm64 <pi-user>@<pi-address>:ftutil_repos/ftlan-router/upsnap/
```

On the Pi, save one NetworkManager profile per router on `wlan0`. Both need
a working default route and credentials available at boot. The cellular
router must provide `192.168.31.1` as its gateway. Use the profile names
below. Passphrases stay with NetworkManager.

```bash
cd ~/ftutil_repos/ftlan-router/linux
chmod +x ../upsnap/upsnap-linux-arm64
sudo bash bootstrap.sh ~/ftlan-inventory.txt \
    --wifi-profile 'saved VDSL profile name' \
    --cell-wifi-profile 'saved cellular profile name'
```

The VM carries VDSL Wi-Fi on its fourth adapter and cellular Wi-Fi on
VLAN 51 of the same adapter. Reserve the resources described below and
`br-ftwifi.51`, `172.29.253.4/30`, route table 3100 and rule priority 5101.
Each path has separate NAT, gateway DNS and health checks. The inactive
path has an unreachable route to keep probes from looping through the VM.
The Pi favors the higher-ranked Wi-Fi profile. After six consecutive failed
checks it tries the alternate. While a wired path is carrying traffic,
it can retry the preferred station after five minutes. With an active
wireless-only connection it avoids breaking that connection for a retry.

The initial policy can be a preset or a custom order such as
`policy ranked cell-wifibak-cellwifi-wan`. The names mean wired 5G,
Wi-Fi VDSL, Wi-Fi 5G and wired VDSL respectively. Export the inventory
again after a change to back up that order for reimaging. A standard
upstream UpSnap binary lacks this editor. Rebuild the extension when
upgrading UpSnap.

### Include a permanent Wi-Fi backup on a fresh build

Choose this option **before the first bootstrap**. Use an existing NetworkManager
connection on `wlan0` for the VDSL gateway at `192.168.1.1`. Confirm it can
autoconnect, receives a default route and uses a metric between 50 and 1000.
Keep this profile available for management. Use the connection name in this
version of the bootstrap command.

```bash
nmcli -f NAME,TYPE,DEVICE connection show
sudo bash bootstrap.sh ~/ftlan-inventory.txt --wifi-profile 'saved VDSL profile name'
```

For 5G first, check that the inventory contains `policy prefer5g`. The
guest will prefer the wired SIM router, fall back to VDSL over Wi-Fi, and
use VDSL Ethernet last. A saved `policy auto` selects VDSL Ethernet first.
A later dashboard change persists on the guest. Export the inventory again
after changing the preference to capture it for a future build.

The installer records the original profile UUID locally, clones the connection
as `ftlan-vdsl-5ghz`, prefers 5 GHz on the next association and keeps the
original profile available. It leaves the active SSH connection alone.
Credentials stay in NetworkManager. Recreate the saved profile after reimaging.
The inventory contains no wireless credentials. Reruns remember the choice.
A three-NIC VM already on disk needs a separate migration or a fresh image.
Keep an existing hand-built router running on its own configuration.

Use a dedicated Pi with free `br-ftwifi`, subnet `172.29.253.0/30`, routing
table 3099, rule priority 5100 and nftables table `ip ftlan_wifi`. The relay
permits return traffic to the guest and drops other forwarding from `wlan0`.
Check for overlapping subnets or other forwarding services before installation.
Keep wired VDSL healthy for the first guest package download. If the cable is
faulty, disconnect it during provisioning so the guest can use the relay.

The installer enables two systemd services and installs the Linux
`net-failover` daemon. Its host overrides in `/etc/net-failover/config.d/ftlan.conf`
keep NetworkManager in charge of the shared radio. The Pi prefers `br-lan`
at metric 50 and can demote it to 1000 to retain management access via Wi-Fi.

## 3. Use the router and dashboard

```bash
bash connection-info.sh
sudo ftwan status
sudo ftwan auto     # VDSL first
sudo ftwan 5g       # 5G first
tailscale ip -4
```

After a scripted rebuild, open **http://<Pi-Tailscale-IP>:8090/** and sign in as `router-admin@ftlanpi.home.arpa`. Read the generated password privately with `sudo cat /var/lib/ftlan-router/upsnap-password`. On the original installation use its existing admin login and `~/.local/bin/ftwan`. The dashboard listens on loopback and the Pi's Tailscale address. From a LAN-only PC, use `ssh -N -L 8090:127.0.0.1:8090 <pi-user>@192.168.50.2`, then open **http://localhost:8090/**.

On the custom dashboard, drag the **Internet priority** rows or tap the arrows
and choose **Save order**. A higher row wins when healthy. **Active** marks the
current path, **Online** indicates a working alternative and **Standby** marks
the other wireless station. **Offline** paths are skipped.

Opening the priority panel, reloading the page or pressing **Refresh** runs
one quick test per online link. Read **Download** and **Upload** in Mbps and
**Ping** as the mean round-trip time of up to three replies from `1.1.1.1`.
These are estimates from the router. A short sample can understate peak
throughput, particularly on high-latency connections. A dash indicates an
unavailable result. Check the test time before comparing links.

The probes download 1 MiB from Cloudflare's speed test endpoint and upload
256 KiB of generated zeros. Allow about 1.25 MiB plus protocol overhead per
online link per test, including mobile data for a cellular link. The router
binds the tests to their own interfaces and measures paths sharing an ISP
one at a time. The 12-second status poll and saving a new order do not
trigger traffic tests. Testing leaves the Wi-Fi association and order intact.

The standard
UpSnap build uses two **WAN preference** preset cards. Running `ftwan 5g` or
`ftwan auto` selects a preset and leaves custom mode. Check `ftwan status`
to see which WAN currently carries traffic.

A PC card's power button sends Wake-on-LAN to that PC. You can also use `wakeonlan -i 192.168.50.255 <wired-MAC>` on the Pi. If discovery returns nothing, verify that the PC is awake on this LAN, `nmap` is installed and `systemctl show ftlan-upsnap -p AmbientCapabilities` includes `CAP_NET_RAW`.

Open **https://192.168.50.1/** for LuCI. The rebuilt guest's login is `root`; its password is in `/var/lib/ftlan-router/luci-password` on the Pi. For remote LuCI access, forward port 8443 with `ssh -N -L 8443:192.168.50.1:443 <pi-user>@<Pi-Tailscale-IP>` and open **https://localhost:8443/**. In LuCI, **Network → DHCP and DNS → Static Leases** manages reservations and **Services → Wake on LAN** sends wake packets over the LAN NIC. Leave each Windows Ethernet adapter on automatic DHCP.

## 4. Verify a rebuild

1. Run `sudo virsh -c qemu:///system dominfo ftLanRouter` and confirm the guest is running with autostart enabled. Run `bridge link` and confirm one physical adapter and one VM interface are attached to each physical bridge. The optional `br-ftwifi` has only a VM interface.
2. Run `sudo ftwan status`. Both `wan` and `cell` should be online. On a wired PC, confirm its reserved IP, gateway and DNS at `192.168.50.1`, then open a new HTTPS connection. On the Pi, `curl -4 --interface br-lan https://example.com/` checks the routed LAN path.
3. Select `auto`. Unplug the DSL phone cable while leaving the Keenetic powered. Wait for mwan3 to report VDSL offline and `auto` on `cell`. Open a fresh connection from the PC. Reconnect DSL, wait for synchronization and verify failback. Repeat with 5G as preferred if needed.
4. Verify each UpSnap PC card while the PC is awake. Sleep a PC and wake it from a second device. Test full shutdown separately if needed.
5. Reboot the Pi during a maintenance window. Repeat the bridge, guest, dual-WAN, wired-client and dashboard checks. If USB interface numbers swap, the MAC-bound profiles should still attach to the same bridges.

### Verify the relay

```bash
systemctl is-active ftlan-wifi-bridge ftlan-wifi-relay net-failover
sudo virsh -c qemu:///system domiflist ftLanRouter --inactive
ip -4 rule show
ip -4 route show table 3099
sudo nft list table ip ftlan_wifi
sudo ftwan status
```

The fourth NIC should be on `br-ftwifi`. With the saved profile active, expect
a default via `192.168.1.1` on `wlan0` when VDSL Wi-Fi is selected and an unreachable fallback. For cellular Wi-Fi check `ip -4 route show table 3100` for the route via `192.168.31.1`. In a
maintenance window select `auto`, unplug only the VDSL Ethernet cable and
confirm a **new** client connection uses `wifibak`. Disconnect DSL at the
modem to test cellular failover if mobile data is available. Restore the DSL
line, then Ethernet, and verify return to each higher-priority healthy path.
To check 5G first, select `sudo ftwan 5g` and confirm that `prefer5g` uses
`cell`. Temporarily disconnect the 5G Ethernet cable during maintenance.
With both VDSL paths healthy, `wifibak` should win under the 5G-first preset. Reconnect 5G, confirm
new connections return to `cell` and leave the intended preference selected.
Repeat after a planned host reboot. See [the recovery guide](RECOVERY.md)
for separate gateway and internet checks.

If the gateway fails, use the separately configured management Wi-Fi or the local console. Inspect `nmcli connection show --active`, `sudo virsh -c qemu:///system list --all` and `journalctl -u ftlan-upsnap`. A PC with a `192.168.1.x` or `192.168.31.x` lease usually indicates that an upstream LAN was plugged directly into the switch.
