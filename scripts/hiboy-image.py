#!/usr/bin/env python3
"""hiboy-image.py <image.trx> <output.trx>

The same image under the name that hiboy's Padavan for the L1c expects, so that its web page
accepts it for the first switch. Its upload check compares the name in the image header and
the size, then the checksums. Only the name and the header checksum change.
"""
import struct
import sys
import zlib

NAME = b"RT-N14U-GPIO-1-youku1-1"  # as in hiboy's own RT-N14U-GPIO-1-youku1-128M image
LIMIT = 0xF00000  # its firmware partition: 16 MB less 0x50000 and 0xB0000 for its settings


def crc(header):
    return zlib.crc32(header[:4] + bytes(4) + header[8:64])


data = bytearray(open(sys.argv[1], "rb").read())
magic, stored = struct.unpack(">II", data[:8])
size, body = struct.unpack(">I", data[12:16])[0], struct.unpack(">I", data[24:28])[0]
if magic != 0x27051956 or stored != crc(data) or size + 64 != len(data) or body != zlib.crc32(data[64:]):
    sys.exit("::error::hiboy-image: the image header is not valid")
if len(data) > LIMIT:
    print(f"::warning::no image for hiboy's web page: {len(data) - LIMIT} bytes too big for it")
    sys.exit(0)
data[36:60] = NAME.ljust(24, b"\0")
data[4:8] = struct.pack(">I", crc(data))
open(sys.argv[2], "wb").write(data)
print(f"OK {sys.argv[2]}: {LIMIT - len(data)} bytes below hiboy's limit")
