#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
name=steamframe-oobe-repair-20260922.5153644-0.3.0.img
archive="$project/downloads/$name.bz2"
raw="$work/reference/$name"
[[ -f "$archive" && -f "$archive.receipt.json" ]]
mkdir -p "$work/reference" "$project/reports"
if [[ ${1:-} != --mount-only ]]; then
python3 - "$archive" <<'PY'
import hashlib, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
receipt = json.loads(p.with_name(p.name + '.receipt.json').read_text())
with p.open('rb') as f:
    assert p.stat().st_size == receipt['size']
    assert hashlib.file_digest(f, 'sha256').hexdigest() == receipt['sha256']
print('Compressed image matches local download receipt; not a vendor checksum.')
PY
if [[ ! -f "$raw" ]]; then
    lbzip2 -n 8 -dc "$archive" > "$raw.partial"
    mv "$raw.partial" "$raw"
    chmod a-w "$raw"
fi
python3 "$project/scripts/inspect_image.py" "$raw" --hash --output "$project/reports/steamframe-image.json"
fi
[[ -f "$raw" && -f "$project/reports/steamframe-image.json" ]]
loops=()
mounts=()
cleanup() {
    for ((i=${#mounts[@]}-1; i>=0; i--)); do sudo -n umount "${mounts[i]}" || true; done
    for loop in "${loops[@]}"; do sudo -n losetup -d "$loop" || true; done
}
trap cleanup EXIT
for name in rootfs-A var-A home; do
    mountpoint="$work/reference/$name"
    mkdir -p "$mountpoint"
    if mountpoint -q "$mountpoint"; then
        echo "Already mounted: $mountpoint"
        continue
    fi
    read -r offset size < <(python3 - "$project/reports/steamframe-image.json" "$name" <<'PY'
import json, sys
p = next(p for p in json.load(open(sys.argv[1]))['partitions'] if p['name'] == sys.argv[2])
print(p['offset'], p['size'])
PY
)
    loop=$(sudo -n losetup --find --show --read-only --offset "$offset" --sizelimit "$size" "$raw")
    loops+=("$loop")
    if [[ "$name" == rootfs-A ]]; then
        options=ro,rescue=nologreplay
        fstype=btrfs
    else
        options=ro,noload
        fstype=ext4
    fi
    if ! sudo -n mount -t "$fstype" -o "$options" "$loop" "$mountpoint"; then
        if [[ "$name" == home ]]; then
            # WSL's ext4 lacks CONFIG_UNICODE; the official home uses casefold.
            # Read it using debugfs, without changing any filesystem feature bits.
            homecopy="$work/reference/home-extracted"
            sudo -n mkdir -p "$homecopy"
            sudo -n debugfs -R "rdump / $homecopy" "$loop" > "$project/reports/home-extraction.log" 2>&1
            echo "Read home via debugfs (casefold unsupported by WSL kernel)."
            continue
        fi
        sudo -n dmesg | tail -15
        exit 1
    fi
    mounts+=("$mountpoint")
    echo "$loop" > "$work/reference/$name.loop"
    echo "Mounted read-only: $name"
done
reference="$work/steamframe-rootfs"
sudo -n mkdir -p "$reference"
sudo -n rsync -aHAX --numeric-ids --filter='-x btrfs.*' "$work/reference/rootfs-A/" "$reference/"
sudo -n rsync -aHAX --numeric-ids --filter='-x btrfs.*' "$work/reference/var-A/" "$reference/var/"
sudo -n rsync -aHAX --numeric-ids --filter='-x btrfs.*' "${homecopy:-$work/reference/home}/" "$reference/home/"
sudo -n python3 "$project/scripts/audit_rootfs.py" "$reference" --output "$project/reports/steamframe-rootfs.json"
