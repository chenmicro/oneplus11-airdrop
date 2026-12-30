# SPDX-License-Identifier: GPL-2.0-only
"""Check that kernel modules fit the phone: every symbol they import must have the phone's checksum.

usage: check.py <phone.symvers> <extra.symvers> <module.ko>...
"""

import os
import struct
import sys


def sections(data):
    """Return the ELF sections of a 64-bit little-endian file as {name: (offset, size)}."""
    table = struct.unpack_from("<Q", data, 0x28)[0]
    entry_size, count, names = struct.unpack_from("<HHH", data, 0x3A)
    headers = [
        struct.unpack_from("<IIQQQQIIQQ", data, table + i * entry_size) for i in range(count)
    ]
    names_at = headers[names][4]

    def name(offset):
        return data[names_at + offset : data.index(b"\0", names_at + offset)].decode()

    return {name(h[0]): (h[4], h[5]) for h in headers}


def imports(path):
    """Return {symbol: checksum} of a module."""
    with open(path, "rb") as file:
        data = file.read()
    offset, size = sections(data)["__versions"]
    result = {}
    for at in range(offset, offset + size, 64):
        symbol = data[at + 8 : at + 64].split(b"\0")[0].decode()
        result[symbol] = struct.unpack_from("<Q", data, at)[0] & 0xFFFFFFFF
    return result


def known_checksums(paths):
    known = {}
    for path in paths:
        with open(path) as file:
            for line in file:
                checksum, symbol = line.split("\t")[:2]
                known.setdefault(symbol, int(checksum, 16))
    return known


def main():
    known = known_checksums(sys.argv[1:3])
    failed = False
    for path in sys.argv[3:]:
        symbols = imports(path)
        different = [s for s, c in symbols.items() if s in known and known[s] != c]
        unknown = [s for s in symbols if s not in known]
        print(f"{os.path.basename(path)}: {len(symbols)} imports, {different=}, {unknown=}")
        failed = failed or bool(different or unknown) or not symbols
    sys.exit(failed)


main()
