#!/usr/bin/env python3
"""Download a pinned artifact in resumable HTTP ranges; never execute it."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import shutil
import time
import urllib.request


def download(url, destination, expected_size, workers=8):
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        raise ValueError(f"Destination already exists: {destination}")
    with urllib.request.urlopen(urllib.request.Request(url, method="HEAD"), timeout=60) as response:
        size = int(response.headers["Content-Length"])
        etag = response.headers.get("ETag")
        modified = response.headers.get("Last-Modified")
    if size != expected_size:
        raise ValueError(f"Remote size changed: {size} != {expected_size}")
    chunks = destination.with_name(destination.name + ".parts")
    chunks.mkdir(exist_ok=True)
    manifest = chunks / "source.json"
    identity = {"url": url, "size": size, "etag": etag, "last_modified": modified, "workers": workers}
    if manifest.exists() and json.loads(manifest.read_text()) != identity:
        raise ValueError("Partial download source changed; preserve it and use a new destination")
    manifest.write_text(json.dumps(identity, indent=2) + "\n")
    chunk_size = (size + workers - 1) // workers

    def fetch(index):
        first = index * chunk_size
        last = min(size, first + chunk_size) - 1
        path = chunks / f"{index:03}.part"
        for attempt in range(6):
            done = path.stat().st_size if path.exists() else 0
            if done == last - first + 1:
                return path
            if done > last - first + 1:
                raise ValueError(f"Oversized partial file: {path}")
            start = first + done
            headers = {"Range": f"bytes={start}-{last}", "Accept-Encoding": "identity"}
            if etag:
                headers["If-Range"] = etag
            try:
                request = urllib.request.Request(url, headers=headers)
                with urllib.request.urlopen(request, timeout=90) as response:
                    if response.status != 206 or response.headers.get("Content-Range") != f"bytes {start}-{last}/{size}":
                        raise ValueError("Server did not honor exact range; refusing to append")
                    if etag and response.headers.get("ETag") != etag:
                        raise ValueError("Remote ETag changed during download")
                    remaining = last - start + 1
                    with path.open("ab") as target:
                        while remaining:
                            data = response.read(min(1024 * 1024, remaining))
                            if not data:
                                raise OSError("Short HTTP range response")
                            target.write(data)
                            remaining -= len(data)
                print(f"chunk {index + 1}/{workers} complete", flush=True)
                return path
            except (OSError, TimeoutError) as exc:
                if attempt == 5:
                    raise
                print(f"chunk {index + 1}: retry after {type(exc).__name__}", flush=True)
                time.sleep(min(2 ** attempt, 15))

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as executor:
        paths = list(executor.map(fetch, range(workers)))
    assembling = destination.with_name(destination.name + ".assembling")
    with assembling.open("wb") as target:
        for path in paths:
            with path.open("rb") as source:
                shutil.copyfileobj(source, target, 4 * 1024 * 1024)
    if assembling.stat().st_size != size:
        raise ValueError("Assembled artifact size mismatch")
    digest = hashlib.sha256()
    with assembling.open("rb") as source:
        for data in iter(lambda: source.read(4 * 1024 * 1024), b""):
            digest.update(data)
    os.replace(assembling, destination)
    result = dict(identity, sha256=digest.hexdigest(), checksum_authority="local measurement, not a vendor checksum")
    destination.with_name(destination.name + ".receipt.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, default=Path(__file__).resolve().parents[1] / "config/sources.json")
    parser.add_argument("--destination", type=Path, required=True)
    parser.add_argument("--workers", type=int, choices=range(1, 17), default=8)
    args = parser.parse_args()
    source = json.loads(args.sources.read_text())["recovery"]
    download(source["url"], args.destination, source["size"], args.workers)
