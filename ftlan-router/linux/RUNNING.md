# Rebuild and operate ftLanPi

## 1. Save the hardware inventory before reimaging

Run this from the project checkout on the **existing Pi**, as the account with its OpenWrt administration key. The exporter reads the saved NetworkManager port profiles and the router's WAN preference and DHCP reservations. Each named PC reservation becomes an UpSnap wake card. The output contains hardware addresses. Store a copy off the SD card.

```bash
cd ~/ftutil_repos/ftlan-router/linux
umask 077
bash export-inventory.sh > ~/ftlan-inventory.tmp && mv ~/ftlan-inventory.tmp ~/ftlan-inventory.txt
```

On your workstation, copy it off the Pi with `scp <pi-user>@<pi-address>:ftlan-inventory.txt .`. On a Pi rebuilt by this project, use `sudo bash export-inventory.sh` to read the root-owned guest key. The file contains the three physical adapters, the preference (`auto` or `prefer5g`), and one row per PC. It recreates the LAN settings and cards. New installations generate new passwords and keys and require Tailscale sign-in. Extra UpSnap users, schedules, historic logs and custom commands are outside the inventory.

If the old card is unavailable, write an inventory using this format. Replace every example MAC address with the actual wired MAC. Use `ip -br link` on the Pi and unplug one USB adapter at a time to identify it. Each reserved address must be unique within `192.168.50.3–254`. The installer accepts an inventory with no device rows.

```text
lan 02:11:22:33:44:01
vdsl 02:11:22:33:44:02
5g 02:11:22:33:44:03
policy auto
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

## 3. Use the router and dashboard

```bash
bash connection-info.sh
sudo ftwan status
sudo ftwan auto     # VDSL first
sudo ftwan 5g       # 5G first
tailscale ip -4
```

After a scripted rebuild, open **http://<Pi-Tailscale-IP>:8090/** and sign in as `router-admin@ftlanpi.home.arpa`. Read the generated password privately with `sudo cat /var/lib/ftlan-router/upsnap-password`. On the original installation use its existing admin login and `~/.local/bin/ftwan`. The dashboard listens on loopback and the Pi's Tailscale address. From a LAN-only PC, use `ssh -N -L 8090:127.0.0.1:8090 <pi-user>@192.168.50.2`, then open **http://localhost:8090/**.

The **WAN preference** cards select VDSL-first or 5G-first. The active card shows the preference selected. Check `ftwan status` to see which WAN currently carries traffic. A PC card's power button sends Wake-on-LAN to that PC. You can also use `wakeonlan -i 192.168.50.255 <wired-MAC>` on the Pi. If discovery returns nothing, verify that the PC is awake on this LAN, `nmap` is installed and `systemctl show ftlan-upsnap -p AmbientCapabilities` includes `CAP_NET_RAW`.

Open **https://192.168.50.1/** for LuCI. The rebuilt guest's login is `root`; its password is in `/var/lib/ftlan-router/luci-password` on the Pi. For remote LuCI access, forward port 8443 with `ssh -N -L 8443:192.168.50.1:443 <pi-user>@<Pi-Tailscale-IP>` and open **https://localhost:8443/**. In LuCI, **Network → DHCP and DNS → Static Leases** manages reservations and **Services → Wake on LAN** sends wake packets over the LAN NIC. Leave each Windows Ethernet adapter on automatic DHCP.

## 4. Verify a rebuild

1. Run `sudo virsh -c qemu:///system dominfo ftLanRouter` and confirm the guest is running with autostart enabled. Run `bridge link` and confirm one physical adapter and one VM interface are attached to each bridge.
2. Run `sudo ftwan status`. Both `wan` and `cell` should be online. On a wired PC, confirm its reserved IP, gateway and DNS at `192.168.50.1`, then open a new HTTPS connection. On the Pi, `curl -4 --interface br-lan https://example.com/` checks the routed LAN path.
3. Select `auto`. Unplug the DSL phone cable while leaving the Keenetic powered. Wait for mwan3 to report VDSL offline and `auto` on `cell`. Open a fresh connection from the PC. Reconnect DSL, wait for synchronization and verify failback. Repeat with 5G as preferred if needed.
4. Verify each UpSnap PC card while the PC is awake. Sleep a PC and wake it from a second device. Test full shutdown separately if needed.
5. Reboot the Pi during a maintenance window. Repeat the bridge, guest, dual-WAN, wired-client and dashboard checks. If USB interface numbers swap, the MAC-bound profiles should still attach to the same bridges.

If the gateway fails, use the separately configured management Wi-Fi or the local console. Inspect `nmcli connection show --active`, `sudo virsh -c qemu:///system list --all` and `journalctl -u ftlan-upsnap`. A PC with a `192.168.1.x` or `192.168.31.x` lease usually indicates that an upstream LAN was plugged directly into the switch.
