#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Puts the Galaxy S24 Wi-Fi firmware into the module zip, on your own computer. It belongs to
# Samsung and Qualcomm: keep the finished zip to yourself.
# usage: tools/add-firmware.sh <module.zip> [airdrop-S918WVLU8GZIF-2.tar.gz]
# Without the second file it is downloaded from the s23-ultra-tweaks project.

set -euo pipefail
url=https://github.com/dtechterminal/s23-ultra-tweaks/releases/download/payloads-S918WVLU8GZIF
file=airdrop-S918WVLU8GZIF-2.tar.gz
sha256=deed1ee54334dbbf6086d2aa0d194183006826913a662900377f3760d7966e1c

full_path() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
zip=$(full_path "$1")
archive=${2:+$(full_path "$2")}
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

if [ -n "$archive" ]; then
	cp "$archive" $file
else
	curl -fL --retry 3 -o $file $url/$file
fi
echo "$sha256  $file" | shasum -a 256 -c -
tar xzf $file fw/amss20.bin fw/phy_ucode20.elf fw/regdb.bin
shasum -a 256 -c "$here/firmware.sha256"

out=${zip%.zip}-with-firmware.zip
cp "$zip" "$out"
zip -qX "$out" fw/amss20.bin fw/phy_ucode20.elf fw/regdb.bin
echo "Ready to install: $out"
