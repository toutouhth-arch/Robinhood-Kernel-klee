#!/usr/bin/env python3
"""
Robinhood Kernel - build a flashable boot.img for klee.

Same layout as the stock klee boot.img: boot header v4, page size 4096,
LZ4 (legacy) kernel, no ramdisk, 64 MiB partition with an AVB hash footer
that carries the stock boot properties.

Usage: mkboot.py <Image.lz4> <stock_props_file> <avbtool.py> <out boot.img>
"""
import os
import struct
import subprocess
import sys

PAGE = 4096
HEADER_SIZE = 1584
PARTITION_SIZE = 64 * 1024 * 1024


def pad(data):
    return data + b"\0" * ((PAGE - len(data) % PAGE) % PAGE)


def main():
    kernel_path, props_path, avbtool, out = sys.argv[1:5]
    kernel = open(kernel_path, "rb").read()
    if kernel[:4] != bytes.fromhex("02214c18"):
        sys.exit("kernel is not LZ4 legacy (same format as stock)")

    header = b"ANDROID!"
    header += struct.pack("<4I", len(kernel), 0, 0, HEADER_SIZE)
    header += b"\0" * 16          # reserved
    header += struct.pack("<I", 4)  # header version
    header += b"\0" * 1536        # cmdline (empty, same as stock)
    header += struct.pack("<I", 0)  # boot signature size
    assert len(header) == HEADER_SIZE

    with open(out, "wb") as f:
        f.write(pad(header))
        f.write(pad(kernel))

    cmd = [sys.executable, avbtool, "add_hash_footer", "--image", out,
           "--partition_name", "boot", "--partition_size", str(PARTITION_SIZE)]
    for line in open(props_path):
        line = line.strip()
        if line and not line.startswith("#"):
            cmd += ["--prop", line]
    subprocess.run(cmd, check=True)
    size = os.path.getsize(out)
    if size != PARTITION_SIZE:
        sys.exit("boot.img size %d, expected %d" % (size, PARTITION_SIZE))
    print("boot.img OK (%d bytes)" % size)


if __name__ == "__main__":
    main()
