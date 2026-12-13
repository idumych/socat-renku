#!/usr/bin/env python3
"""Write the nightly's MBR layout into a disk image (stand-in for sfdisk).

EFI partition at LBA 8192 (65536 sectors, type 0xef), BFS filling the rest
from LBA 73728 (type 0xeb) - the layout haiku-arm64-vm.sh expects, and that
its `put` command reads back from partition 2's LBA field.
"""
import struct, sys

path, total_bytes = sys.argv[1], int(sys.argv[2])
sectors = total_bytes // 512
parts = [(0x00, 0xef, 8192, 65536), (0x00, 0xeb, 73728, sectors - 73728)]

table = b""
for status, ptype, start, size in parts:
    # CHS fields: the conventional "use LBA instead" filler
    table += struct.pack("<B3sB3sII", status, b"\xfe\xff\xff", ptype,
                         b"\xfe\xff\xff", start, size)
table += b"\0" * 16 * (4 - len(parts))

with open(path, "r+b") as f:
    f.seek(446); f.write(table)
    f.seek(510); f.write(b"\x55\xaa")
print(f"MBR written: EFI 8192+65536, BFS 73728+{sectors - 73728} ({sectors} sectors)")
