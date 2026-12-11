#!/bin/sh
# Run from any directory; valid synthetic record, no real device or fault injection.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for arch in ARM RV32 XTENSA; do
    "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -ffunction-sections -fdata-sections \
        -D"ARCH_$arch" -Isrc/include tests/test_fault_marker_host.c src/hal/fault_marker.c \
        src/runtime/str.c -Wl,--gc-sections -o "$tmp/$arch"
    printf '%s: ' "$arch"
    "$tmp/$arch"
done
