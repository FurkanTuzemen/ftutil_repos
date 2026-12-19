# Connect a Windows PC and enable Wake-on-LAN

Connect its Ethernet port to the TL-SG116E. Leave IPv4 and DNS on automatic. In Windows PowerShell 5.1 or PowerShell 7, check the wired adapter and DHCP lease.

```powershell
Get-NetAdapter -Physical | Format-Table Name, Status, MacAddress
Get-NetIPConfiguration -InterfaceAlias Ethernet
ipconfig /all
```

Use the active Ethernet adapter's MAC address in the Pi inventory. The PC should receive its reserved `192.168.50.x` address and gateway `192.168.50.1`. To enable waking, turn on Wake-on-LAN/PCIe wake in the PC firmware and **Wake on Magic Packet** and **Allow this device to wake the computer** in the wired adapter's Device Manager properties. Run `powercfg /devicequery wake_armed` to check Windows' wake configuration. Put the PC to sleep and click its UpSnap power button from another device. Keep Ethernet and standby power connected.

For remote access, connect the controlling device to Tailscale and open **http://<Pi-Tailscale-IP>:8090/**. See the [Pi runbook](../linux/RUNNING.md) for credentials and LAN access.
