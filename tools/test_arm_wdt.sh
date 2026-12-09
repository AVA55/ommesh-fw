#!/usr/bin/env bash
# Independent ARM QEMU register smoke test; no board or hardware is touched.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); trap 'rm -rf -- "$t"' EXIT
for name in tests/crt0_arm arch/arm/hal/clock_rtc tests/test_wdt_mmio_arm; do
  "${LLVM_BIN:+$LLVM_BIN/}clang" --target=arm-none-eabi -mcpu=cortex-m4 \
    -mfpu=fpv4-sp-d16 -mfloat-abi=hard -mthumb -Iinclude -c "$name.S" -o "$t/${name##*/}.o"
done
# Keep the mock in a distinct segment; never map over the emulator's stack.
cat >"$t/test.ld" <<'LD'
PHDRS { code PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); wdt PT_LOAD FLAGS(6); }
SECTIONS {
  .text 0x10000 : { *(.text*) } :code
  .bss 0x20000 (NOLOAD) : { *(.bss*) } :data
  .wdt_mock 0x40010000 (NOLOAD) : { *(.wdt_mock) } :wdt
}
LD
"${LLVM_BIN:+$LLVM_BIN/}ld.lld" -m armelf -e _start -T "$t/test.ld" "$t"/*.o -o "$t/wdt.elf"
"${QEMU_ARM:-qemu-arm}" "$t/wdt.elf"
