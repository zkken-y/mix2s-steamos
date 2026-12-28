#!/usr/bin/env bash
# Reuse this computer's already patched polaris kernel in an independent tree.
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
source_tree=${1:?Usage: snapshot_kernel.sh /path/to/the-patched-polaris-kernel}
dest="$work/kernel-7.2.8"
[[ -f "$source_tree/arch/arm64/boot/Image.gz" && -f "$source_tree/.config" ]]
[[ ! -e "$dest" ]] || { echo "Snapshot already exists: $dest" >&2; exit 1; }
mkdir -p "$work" "$project/reports"
cp -a --reflink=auto "$source_tree" "$dest"
cp "$dest/.config" "$project/config/kernel-local-baseline.config"
sha256sum "$source_tree/arch/arm64/boot/Image.gz" "$source_tree/arch/arm64/boot/dts/qcom/sdm845-xiaomi-polaris.dtb" "$source_tree/.config" > "$project/reports/local-kernel-source.sha256"
printf '%s\n' "Kernel snapshot: $dest"
