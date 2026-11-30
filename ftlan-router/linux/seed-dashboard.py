"""Seed a PocketBase dashboard after Bash has validated the device inventory."""
import json
import sys
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.parse import urlencode

def main():
    base, email, password_file = sys.argv[1:]
    headers = {"Content-Type": "application/json"}

    def request(path, payload=None, method=None):
        body = None if payload is None else json.dumps(payload).encode()
        req = Request(base + "/api/collections/" + path, body, headers, method=method)
        with urlopen(req, timeout=15) as response:
            return json.load(response)

    headers["Authorization"] = request("_superusers/auth-with-password", {
        "identity": email, "password": Path(password_file).read_text().strip()
    })["token"]

    def upsert(collection, match, data):
        path = collection + "/records"
        query = urlencode({"filter": match, "perPage": 2})
        matches = request(path + "?" + query)["items"]
        if len(matches) > 1:
            raise ValueError("Duplicate " + collection + " records for " + match)
        if not matches:
            return request(path, data)
        existing = matches[0]
        changes = {k: v for k, v in data.items() if existing.get(k) != v}
        if changes:
            return request(path + "/" + existing["id"], changes, "PATCH")
        return existing

    group = upsert("device_groups", 'name="WAN preference"', {"name": "WAN preference"})
    cards = [("Automatic · VDSL first", "auto", "192.168.1.1", "02:00:00:50:01:01"),
             ("Prefer 5G", "5g", "192.168.31.1", "02:00:00:50:01:02")]
    for name, mode, address, mac in cards:
        upsert("devices", f'mac~"{mac}"', {
            "name": name, "mac": mac, "ip": address, "netmask": "255.255.255.0",
            "groups": [group["id"]], "wake_confirm": True, "wake_timeout": 60,
            "wake_cmd": "/usr/local/bin/upsnap-wan select-" + mode,
            "ping_cmd": "/usr/local/bin/upsnap-wan is-" + mode,
        })
    for line in sys.stdin:
        if line.strip():
            name, ip, mac = line.split()
            upsert("devices", f'mac~"{mac.upper()}"', {
                "name": name, "ip": ip, "mac": mac.upper(), "netmask": "255.255.255.0",
                "wake_timeout": 60,
                "ping_cmd": "/usr/bin/busybox arping -q -c 1 -w 2 -I br-lan " + ip,
            })

if __name__ == "__main__":
    main()
