#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
archive=${1:?Usage: prepare_kernel.sh /path/to/linux-7.2.8.tar.xz}
dest=${MIX2S_KERNEL_DIR:-$work/kernel-repro}
[[ ! -e "$dest" ]] || { echo "Source directory already exists: $dest" >&2; exit 1; }
python3 - "$project" "$archive" <<'PY'
import hashlib, json, pathlib, sys
project, archive = map(pathlib.Path, sys.argv[1:])
source = json.loads((project/'config/sources.json').read_text())['kernel']
for path, expected in ((archive, source['archive_sha256']),
                       (project/source['patch'], source['patch_sha256']),
                       (project/source['config'], source['config_sha256'])):
    with path.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != expected:
            raise ValueError(f'Source hash mismatch: {path.name}')
print('Kernel archive, patch and config match pinned local source manifest')
PY
mkdir -p "$dest"
tar -xJf "$archive" -C "$dest" --strip-components=1
patch --batch -p1 -d "$dest" < "$project/kernel/polaris-7.2.8.patch"
cp "$project/config/kernel-polaris.config" "$dest/.config"
touch "$dest/.polaris-hardware"
echo "Prepared: $dest"
echo "Build with: MIX2S_KERNEL_DIR=$dest bash $project/scripts/build_kernel.sh"
