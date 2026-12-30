#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the Play services settings tool.
# usage: tools/opflags/build.sh <Android NDK folder> <output file> [target]

set -euo pipefail
ndk=$1
out=$(realpath -m "$2")
target=${3:-aarch64-linux-android34}
here=$(cd "$(dirname "$0")" && pwd)
sqlite_url=https://www.sqlite.org/2026/sqlite-amalgamation-3550000.zip
sqlite_sha3=d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
curl -sSfL --retry 5 -o sqlite.zip $sqlite_url
[ "$(openssl dgst -sha3-256 -r sqlite.zip | cut -d' ' -f1)" = $sqlite_sha3 ]
unzip -qoj sqlite.zip '*/sqlite3.c' '*/sqlite3.h'
"$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" --target="$target" -O2 -static -s -Wall \
	-DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_THREADSAFE=0 -I. -o "$out" "$here/opflags.c" sqlite3.c
