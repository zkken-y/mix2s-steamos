#!/usr/bin/env python3
"""Inspect a raw GPT disk image without attaching or mounting it."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import uuid
import zlib


def read_gpt(path):
    path = Path(path)
    size = path.stat().st_size
    with path.open("rb") as source:
        source.seek(512)
        header = source.read(512)
        if header[:8] != b"EFI PART":
            raise ValueError("No GPT signature with 512-byte sectors")
        header_size, expected_crc = struct.unpack_from("<II", header, 12)
        if not 92 <= header_size <= 512:
            raise ValueError("Invalid GPT header size")
        check = bytearray(header[:header_size])
        struct.pack_into("<I", check, 16, 0)
        if zlib.crc32(check) != expected_crc:
            raise ValueError("GPT header CRC mismatch")
        current, backup, first_usable, last_usable = struct.unpack_from("<QQQQ", header, 24)
        entries_lba, count, entry_size, entries_crc = struct.unpack_from("<QIII", header, 72)
        if current != 1 or backup * 512 + 512 > size or first_usable > last_usable:
            raise ValueError("Truncated or invalid GPT image")
        if not 128 <= entry_size <= 4096 or not 1 <= count <= 4096:
            raise ValueError("Unsupported GPT entry dimensions")
        if entries_lba * 512 + count * entry_size > size:
            raise ValueError("GPT entries exceed image")
        source.seek(entries_lba * 512)
        entries = source.read(count * entry_size)
        if zlib.crc32(entries) != entries_crc:
            raise ValueError("GPT partition-array CRC mismatch")
        partitions = []
        for i in range(count):
            entry = entries[i * entry_size:(i + 1) * entry_size]
            if entry[:16] == bytes(16):
                continue
            first, last, flags = struct.unpack_from("<QQQ", entry, 32)
            if first < first_usable or last > last_usable or first > last or (last + 1) * 512 > size:
                raise ValueError(f"Partition {i + 1} is outside image/usable bounds")
            start, length = first * 512, (last - first + 1) * 512
            name = entry[56:128].decode("utf-16-le").split("\0")[0]
            part = {"number": i + 1, "name": name, "offset": start, "size": length,
                    "type_guid": str(uuid.UUID(bytes_le=entry[:16])),
                    "uuid": str(uuid.UUID(bytes_le=entry[16:32])), "flags": flags}
            if length >= 65536 + 4096:
                source.seek(start + 65536)
                superblock = source.read(4096)
                if superblock[64:72] == b"_BHRfS_M":
                    part["filesystem"] = "btrfs"
                    part["btrfs"] = {
                        "total_bytes": struct.unpack_from("<Q", superblock, 112)[0],
                        "used_bytes": struct.unpack_from("<Q", superblock, 120)[0],
                        "sector_size": struct.unpack_from("<I", superblock, 144)[0],
                        "node_size": struct.unpack_from("<I", superblock, 148)[0],
                        "label": superblock[299:555].split(b"\0")[0].decode("utf-8", "replace")}
            partitions.append(part)
        ordered = sorted(partitions, key=lambda p: p["offset"])
        for a, b in zip(ordered, ordered[1:]):
            if a["offset"] + a["size"] > b["offset"]:
                raise ValueError("Overlapping GPT partitions")
    return {"image": path.name, "size": size, "sector_size": 512,
            "primary_gpt_header_crc_valid": True, "partition_array_crc_valid": True,
            "partitions": partitions,
            "limitations": ["Backup GPT and filesystem checksums not validated by this inspector."]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--hash", action="store_true")
    args = parser.parse_args()
    result = read_gpt(args.image)
    if args.hash:
        with args.image.open("rb") as source:
            result["sha256"] = hashlib.file_digest(source, "sha256").hexdigest()
    data = json.dumps(result, indent=2, ensure_ascii=False) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(data)
    print(data)
