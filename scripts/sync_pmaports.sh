#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
mkdir -p "$work"
readarray -t source < <(python3 - "$project/config/sources.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))['pmaports']
print(s['url'])
print(s['commit'])
PY
)
repo="$work/pmaports"
if [[ ! -d "$repo/.git" ]]; then
    git init "$repo"
    git -C "$repo" remote add origin "${source[0]}"
fi
git -C "$repo" remote set-url origin "${source[0]}"
if ! git -C "$repo" cat-file -e "${source[1]}^{commit}" 2>/dev/null; then
    git -C "$repo" fetch --depth=1 origin "${source[1]}"
fi
git -C "$repo" sparse-checkout init --cone
git -C "$repo" sparse-checkout set device/archived/device-xiaomi-polaris device/archived/firmware-xiaomi-polaris device/community/linux-nura-qcom-sdm845 device/community/soc-qcom
git -C "$repo" checkout --detach "${source[1]}"
git -C "$repo" rev-parse HEAD
find "$repo/device" -maxdepth 3 -type f
