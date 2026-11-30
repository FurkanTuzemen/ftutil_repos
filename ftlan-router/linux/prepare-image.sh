#!/usr/bin/env bash
# Build a new disk offline. No mounts, loop devices or running VM required.
set -euo pipefail
export PATH="$PATH:/usr/sbin"
here=$(cd "$(dirname "$0")" && pwd)
source "$here/../../lib/linux/common.sh"
[[ $# == 4 ]] || { echo "Usage: $0 IMAGE.gz ADMIN.pub LUCI-PASSWORD OUTPUT.qcow2" >&2; exit 2; }
image=$(realpath "$1"); pub=$(realpath "$2"); password=$(realpath "$3"); out=$(realpath -m "$4")
[[ ! -e $out ]]
umask 077
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"; rm -f -- "$out.partial.$$"' EXIT
cd "$tmp"
digest=77a3802b583a6964ccb868c80f83a6ea0eb5847d3835350b5f0bcbf6f141d1d3
printf '%s  %s\n' "$digest" "$image" | sha256sum -c -
gzip -dc "$image" > disk.raw
# Partition 2 starts at sector 262656 in this exact checksummed release.
dd if=disk.raw of=root.ext4 bs=512 skip=262656 status=none
debugfs -R 'cat /etc/shadow' root.ext4 2>/dev/null > old-shadow
grep -q '^root:' old-shadow
openssl passwd -6 -stdin < "$password" > root-password.hash
awk -F: 'BEGIN {OFS=":"; getline h < "root-password.hash"} $1=="root" {$2=h} {print}' old-shadow > shadow
cp "$pub" authorized_keys
cp "$here/assets/guest-firstboot.sh" firstboot
for pair in 'shadow /etc/shadow' 'authorized_keys /etc/dropbear/authorized_keys' 'firstboot /etc/uci-defaults/99-ftlan'; do
    read -r src dest <<< "$pair"
    debugfs -w -R "rm $dest" root.ext4 2>/dev/null
    debugfs -w -R "write $src $dest" root.ext4 >/dev/null 2>&1
    mode=0100600
    [[ $src != firstboot ]] || mode=0100755
    debugfs -w -R "set_inode_field $dest mode $mode" root.ext4 2>/dev/null
    debugfs -R "cat $dest" root.ext4 2>/dev/null | cmp - "$src"
done
dd if=root.ext4 of=disk.raw bs=512 seek=262656 conv=notrunc status=none
qemu-img convert -f raw -O qcow2 disk.raw "$out.partial.$$"
qemu-img check "$out.partial.$$"
mv -T "$out.partial.$$" "$out"
