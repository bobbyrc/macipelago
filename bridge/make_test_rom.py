"""Writes a 64 KiB GBA ROM that counts forever in EWRAM, with Emerald's ROM-name marker at 0x108.

Lets live_check.py run without any commercial ROM. Usage: python3 make_test_rom.py out.gba
"""

import struct
import sys

rom = bytearray(0x10000)
rom[0:4] = struct.pack("<I", 0xEA00002E)  # b 0xC0, past the header
rom[0xA0:0xAC] = b"BRIDGETEST\0\0"
rom[0xAC:0xB0] = b"BTST"
rom[0xB0:0xB2] = b"01"
rom[0xB2] = 0x96
rom[0xBD] = (-(sum(rom[0xA0:0xBD]) + 0x19)) & 0xFF  # header complement check
# Count forever into EWRAM 0x02000000, so a live check can tell whether the CPU ran between two reads.
rom[0xC0:0xD4] = struct.pack("<5I",
                             0xE3A00402,  # mov r0, #0x02000000
                             0xE3A01000,  # mov r1, #0
                             0xE2811001,  # loop: add r1, r1, #1
                             0xE5801000,  # str r1, [r0]
                             0xEAFFFFFC)  # b loop
rom[0x108:0x108 + 23] = b"pokemon emerald version"  # where the Emerald client reads the ROM name
open(sys.argv[1], "wb").write(rom)
