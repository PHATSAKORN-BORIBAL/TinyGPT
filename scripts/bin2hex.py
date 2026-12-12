#!/usr/bin/env python3
"""Convert a raw little-endian binary into a $readmemh file of 32-bit words.

The file ends with an address marker for the last word of the memory so that
$readmemh does not warn about a short file ("Not enough words").

    bin2hex.py in.bin out.hex --words 4096
"""
import argparse
import struct
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("binary")
    ap.add_argument("out")
    ap.add_argument("--words", type=int, required=True, help="depth of the target memory in 32-bit words")
    a = ap.parse_args()

    data = open(a.binary, "rb").read()
    data += b"\0" * (-len(data) % 4)
    words = [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)]
    if len(words) > a.words:
        sys.exit(f"error: {a.binary} has {len(words)} words, the memory holds only {a.words}")
    with open(a.out, "w") as f:
        for i, w in enumerate(words):
            f.write(f"{w:08x}\n")
        if len(words) < a.words:
            f.write(f"@{a.words - 1:08X} 00000000   // pad to the end of a {a.words}-word memory\n")


if __name__ == "__main__":
    main()
