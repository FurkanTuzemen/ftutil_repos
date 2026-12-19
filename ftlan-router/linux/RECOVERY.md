# When a dashboard opens only partway

A page may return HTTP 200 while the browser waits indefinitely for the rest
of the response. Compare the complete transfer, then test each hop with
packets large enough to reproduce the problem.

## How we isolated the fault

| Test | Observation | Decision |
| --- | --- | --- |
| Load UpSnap locally and over Tailscale | The Pi served all 4,134 bytes locally. A remote request stalled at 512 bytes. | Investigate the network path. |
| Compare peers and gateways | Another Pi reached the VDSL modem reliably. The router VM and a wired PC both lost packets. | Focus on the shared upstream path. |
| Restart Tailscale and reboot the VM | The guest boot ID changed. Packet loss continued. | Check the physical links from the VM. |
| Test the VDSL USB Ethernet path | It negotiated 100 Mb/s between gigabit ports. After resetting the adapter, 21 of 22 pings with a 1,400-byte payload still failed. | Bypass that link and schedule a cable, port and adapter check. |
| Try VDSL via the Pi's radio | The 2.4 GHz connection had long delays. The 5 GHz connection returned 25 of 25 probes at about 2.7 ms on average. | Keep a 5 GHz profile and retain the original saved connection. |
| Check the independent cellular path | The SIM router answered 12 of 12 large local pings at gigabit full duplex. External checks failed. | Verify cellular service separately from its Ethernet cable. |

## What changed

1. We first restored a management path through the Pi's existing Wi-Fi.
   A temporary relay then carried client traffic while we tested it.
2. The permanent relay uses a fourth virtio adapter and an isolated
   `172.29.253.0/30` link. The Pi owns `.1` and OpenWrt owns `.2`. The Pi
   translates guest DNS queries to the modem, masquerades guest traffic on
   `wlan0`, and blocks other guest forwarding. The switch still gets DHCP
   only from OpenWrt.
3. A boot service creates the bridge before the VM starts. A second service
   checks the route, firewall and Wi-Fi every seven seconds. A terminal
   unreachable route prevents the relay from looping back into OpenWrt
   when the radio loses its gateway.
4. With the relay enabled, mwan3 sends four 1,200-byte probes per wired
   VDSL target. Its loss thresholds are 30% for failure and 25% for
   recovery, with two bad rounds to leave and four good rounds to return.
   Both wired links start offline until checked. In VDSL-first mode, the
   order is wired VDSL, VDSL Wi-Fi, then cellular. New connections follow
   the highest-priority healthy path.
5. The Pi also compares large probes on its routed LAN and Wi-Fi. A small
   HTTP response can arrive even over a broken link. A healthy backup
   must return at least four of five 1,200-byte probes to a target before
   packet loss alone can demote the LAN route.
6. The owner rebooted the SIM router through MiWiFi. We saw the Ethernet
   link cycle, then verified five local replies, four external replies and
   HTTP 204 through `cell`. This restored a second working internet service.
   The cause of the cellular interruption remains unknown.
7. We saved `prefer5g` so wired cellular comes first, VDSL Wi-Fi comes
   second and the unreliable VDSL Ethernet path comes last. We confirmed
   that a new LAN connection went through the cellular gateway and a
   separate web request succeeded over the Wi-Fi backup.

## Recheck without changing the active policy

Measure a complete dashboard load on the Pi and from a remote client. The
actual byte count depends on the installed dashboard version.

```bash
curl -fsS --max-time 10 -o /dev/null -w '%{http_code} %{size_download} %{time_total}\n' http://127.0.0.1:8090/
curl -fsS --max-time 10 -o /dev/null -w '%{http_code} %{size_download} %{time_total}\n' "http://$PI_TAILSCALE_IP:8090/"
```

On OpenWrt, bind each test to its WAN. Identify physical roles by MAC
address if the device numbering has changed. Public probes on `cell` use
mobile data.

```sh
mwan3 status
ping -I "$(uci get network.wan.device)" -s 1400 -c 10 -W 1 192.168.1.1
ping -I "$(uci get network.cell.device)" -s 1400 -c 10 -W 1 192.168.31.1
for link in wan wifibak cell; do
    mwan3 use "$link" ping -c 4 -W 1 1.1.1.1
    mwan3 use "$link" curl -4 -m 8 -sS -o /dev/null -w '%{http_code}\n' http://connectivitycheck.gstatic.com/generate_204
done
```

After the recovery, five consecutive remote requests returned the complete
page. Both the Pi and the wired PC answered 20 of 20 large Tailscale pings.
This confirms transport to the PC. Check Remote Desktop separately if it
still fails.

## Physical follow-up

Replace the VDSL Ethernet patch cable first. Repeat the local large-packet
test, check the negotiated speed and inspect interface errors. If loss
continues, try another modem LAN port and then another USB Ethernet adapter,
changing one item at a time. A speed reading alone cannot isolate the bad
part. Confirm automatic failback with a new client connection and schedule
the [cold-boot checks](RUNNING.md#4-verify-a-rebuild) when local access is
available. The Wi-Fi relay shares the same DSL line and modem.

## Regression tests

From the repository root on Linux, run `bash net-failover/test/run-tests.sh`
and `bash ftlan-router/test/relay.sh` as an ordinary user. The latter uses
private network, user and mount namespaces and requires iproute2, nftables,
util-linux and procps. On OpenWrt, run `sh ftlan-router/test/guest.sh` with
the project files present. It uses temporary UCI directories and simulated
interfaces. It checks firewall zone membership and stubs the live firewall
validator. The installer runs the real `fw4 check`.
