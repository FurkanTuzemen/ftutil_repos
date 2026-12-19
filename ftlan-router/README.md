# ftLanPi dual-WAN router

This project rebuilds the wired home gateway on a Raspberry Pi 5 running 64-bit Raspberry Pi OS Lite (Debian Trixie). Raspberry Pi OS hosts an ARM64 OpenWrt virtual machine, Tailscale, and the UpSnap dashboard. OpenWrt supplies DHCP, DNS, IPv4 NAT and internet failover to the PCs on a TP-Link TL-SG116E. The Keenetic Hopper DSL keeps its Vodafone VDSL/PPPoE settings and the 5G router keeps its cellular settings.

```text
Vodafone VDSL → Keenetic LAN → USB Ethernet → br-vdsl ┐
                                                      ├─ OpenWrt ftLanRouter
Mobile 5G     → 5G router LAN → USB Ethernet → br-5g  ┘  LAN 192.168.50.1
                                                               │
Raspberry Pi OS, Tailscale, UpSnap ── br-lan 192.168.50.2 ──────┘
                                      │ built-in Ethernet
                                  TL-SG116E switch
                                      │
                                  wired PCs
```

Only the Pi's LAN port connects this network to the switch. Direct connections from an upstream router to the same untagged switch LAN would expose clients to a second DHCP server. Keep the upstream networks distinct from each other and from `192.168.50.0/24`. The reference gateways are `192.168.1.1` for VDSL and `192.168.31.1` for 5G. The Pi hardware used here has a cooler, a 27 W USB-C supply, a 32 GB microSD card, and two USB Ethernet adapters in use.

| Component | Responsibility |
| --- | --- |
| NetworkManager | Attaches each physical adapter to its bridge by MAC address, including when Linux changes USB interface names after reboot. |
| OpenWrt 25.12.6, KVM/libvirt | Runs with 2 virtual CPUs, 768 MiB RAM and 3 virtio NICs, plus a fourth for the optional Wi-Fi relay. The two wired WANs receive DHCP from their upstream routers. LAN leases default to .100–.249 for 12 hours. |
| mwan3 | Probes two public IPv4 addresses per WAN. The standard setup switches after three bad checks and returns after three good checks. The optional Wi-Fi setup also measures packet loss on wired VDSL. Existing connections may reconnect when their public IP changes. |
| Tailscale | Provides remote access to the Pi and the dashboard while a working internet path exists. The Pi also retains its separately configured management Wi-Fi. |
| UpSnap 5.7.3 | Sends wake packets on the switch LAN, discovers devices with nmap, and uses a restricted SSH key to select the WAN preference. PC status uses local ARP so a Windows ping firewall rule does not hide an awake PC. |

## Optional VDSL Wi-Fi backup

The Pi can reach the same VDSL gateway over 5 GHz Wi-Fi even when its
USB Ethernet link drops packets. The VM sees a private, routed fourth NIC.
Both VDSL paths share the DSL line. The SIM router supplies independent
internet service when that line goes down.

| Dashboard preference | First | Second | Third |
| --- | --- | --- | --- |
| VDSL first (`auto`) | VDSL Ethernet | VDSL Wi-Fi | Cellular 5G |
| 5G first (`prefer5g`) | Wired cellular 5G | VDSL Wi-Fi | VDSL Ethernet |

OpenWrt saves the selected preference and skips unavailable paths. With
`prefer5g`, new connections return to wired 5G once its checks pass again.
The dashboard shows the saved preference even during failover.
Run `sudo ftwan status` to see the active path.
See [packet loss diagnosis and recovery](linux/RECOVERY.md) for the evidence,
the changes and the remaining physical checks.

Both uplinks depend on the Pi, its VM and the switch. A Keenetic outage leaves the independent 5G path available. Clients connected directly to an upstream router use that router. This configuration provides IPv4 failover. IPv6 failover and bandwidth bonding are outside its scope.

Start with the [rebuild and operation guide](linux/RUNNING.md). It covers inventory export, fresh installation, manual WAN selection, Wake-on-LAN, cold-boot and outage tests. Windows clients can use the [PC setup guide](windows/RUNNING.md).
