#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Packs the module. The zip has no Wi-Fi firmware, because that belongs to Samsung and Qualcomm:
# add it with tools/add-firmware.sh.
# usage: tools/build-module.sh <folder with the three .ko files and opflags> <out.zip>

set -euo pipefail
in=$(cd "$1" && pwd)
mkdir -p "$(dirname "$2")"
out=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cp -R "$repo/module/." "$tmp/"
mkdir -p "$tmp/ko" "$tmp/fw"
cp "$in/kiwi_v2-s24.ko" "$in/wonder-s24.ko" "$in/mhifix.ko" "$tmp/ko/"
cp "$in/opflags" "$tmp/bin/"
cp "$repo/LICENSE" "$tmp/"
echo "Wi-Fi firmware goes here, see tools/add-firmware.sh" >"$tmp/fw/README"

cd "$tmp"
find . \( -name .DS_Store -o -name '._*' \) -delete
# the installer changes or removes customize.sh and module.prop, so they are not listed
sums=$(find . -type f ! -name customize.sh ! -name module.prop |
	sed 's|^\./||' | LC_ALL=C sort | xargs shasum -a 256)
echo "$sums" >SHA256SUMS
shasum -a 256 -c SHA256SUMS >/dev/null
cat "$repo/tools/firmware.sha256" >>SHA256SUMS
rm -f "$out"
zip -qrX "$out" .
shasum -a 256 "$out"
