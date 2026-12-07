# AGENTS.md — MeshCore Pure Assembly Guide

This repository (`meshcore_asm`) is a **100% pure hand-written assembly** implementation of MeshCore (MeshCore-RS 0.9.0-dev.28 / v1.19 wire parity) across **3 CPU ISAs** (`arm`, `rv32`, `xtensa`) and **10 hardware boards**.

---

## 1. Fast Navigation (Start Here!)

**Rule: Never scan multi-thousand-line `.S`/`.inc` files from line 1.** Always narrow to the exact 80–150 line window in 1–2 tool calls first:

1. **End-to-end subsystem flows & 10-board pinout matrix**: read `docs/FLOWS.md` (~200 lines) to locate the exact pipeline (button/UI/display, radio, BLE/serial, companion, repeater, OTA, flash, GPS/TimeSync).
2. **Instant cross-ISA lookup (`tools/symbol_index.py`)**:
   ```powershell
   python tools/symbol_index.py <symbol_or_regex>                 # exact file:Lstart-Lend across arm/rv32/xtensa
   python tools/symbol_index.py --refs <symbol_or_regex>          # all callers/address refs + enclosing function
   python tools/symbol_index.py --outline <func> --arch arm       # section notes, .L labels & calls inside huge functions
   python tools/symbol_index.py --board all                       # 10-board summary (ISA, MCU, BTN, display, board.S)
   python tools/symbol_index.py --board t114                      # full board_config/g_board_cfg + board_init calls
   python tools/symbol_index.py --const <pattern>                 # search .equ/.set/#define across include/ and arch/
   python tools/symbol_index.py --file repeater_cli               # list all globals in matching .S file(s)
   python tools/symbol_index.py --largest 20                      # largest functions to watch/decompose
   python tools/symbol_index.py --write-doc                       # regenerate docs/SYMBOL_MAP.md after moving/adding symbols
   ```
3. **Static references**: `docs/SYMBOL_MAP.md` (cross-ISA symbol map), `docs/ABI_SPEC.md`, and `docs/PHASE2_MESHCORE_RS_SPEC.md`.

---

## 2. Repository Layout & Modular Structure

All three architectures under `arch/{arm,rv32,xtensa}/` share a mirrored subsystem layout (auto-discovered via `glob("*.S")` by `tools/toolchain.py` and `tools/verify_all.py`):

| Directory | Contents |
|---|---|
| `crypto/` | `sha256.S`, `sha512.S`, `aes128.S`, `ed25519.S` |
| `core/` | `packet.S`, `advert.S`, `radio_math.S`, `mesh.S`, `repeater_cli.S`, `repeater_storage.S`, `repeater_admin.S`, `companion.S` → `companion/{comp_state,comp_frame,comp_rx,comp_storage,comp_ota_check}.inc` |
| `ota/` | `inflate.S`, `release.S`, `inplace.S`, `ota.S` → `ota/{ota_state,ota_helpers,ota_req,ota_fwstate}.inc` |
| `ble/` | `p256.S`, `ble_crypto.S`, `att.S`, `smp.S` |
| `proto/` | `mcrs_ext.S`, `region_room.S`, `timesync.S`, `bridge_net.S`, `storage_fs.S`, `lpp_sensors.S`, `gps_nmea.S`, `ui_engine.S` → `ui/{ui_state,ui_canvas,ui_format,ui_render}.inc` → `ui/screens/scr_{home,messages,nodes,radio,gps,ota,advert,repeater,ble_pin}.inc` |
| `radio/` | `sx1262.S` (ARM & Xtensa), `lr2021.S` (RV32) |
| `hal/` | MCU startup, clocks, SPI/I2C/UART/USB, flash/RNG, `softdevice_svc.S` → `sd/{sd_soc,sd_ble_init,sd_ble_poll}.inc` (ARM) |
| `app/` | `app_common.S` (shared FlashOps/OTA/display runtime), `app_companion.S`, `app_repeater.S` |
| `include/` | Shared constants (`meshcore_consts.inc`, `ble_consts.inc`, `ota_consts.inc`, `proto_consts.inc`, `ui_consts.inc`) & `rodata/*.inc` |
| `boards/` | Per-board linker scripts, pinouts, and standalone nRF52840 installers (`promicro`, `t-echo`) |
| `tests/` | Unified freestanding C test suites (`test_crypto.c`, `test_protocol.c`, `test_ota.c`, `test_ble.c`, `test_rs_ext.c`, `test_proto_parity.c`, `test_ui_ota.c`) + `crt0_<isa>.S` |

---

## 3. Fast Verification Workflow

Use targeted QEMU runs during iteration, then run the full matrix before committing:

```powershell
# Fast inner loop — single subsystem across all 3 ISAs (~13-20s in parallel):
python tools/verify_all.py --only-qemu --suite ble
python tools/verify_all.py --only-qemu --suite rs-ext,proto-parity
python tools/verify_all.py --only-qemu --arch arm --suite protocol

# Build & validate specific board(s) only:
python tools/verify_all.py --only-build --board promicro,xiao-c6,heltec-v4

# Full end-to-end verification (purity + 30 QEMU suites + 18 firmware images + 2 installers, cached in build/.objcache/):
python tools/verify_all.py

# Interactive pure-ASM QEMU emulator (Companion TCP bridge / Repeater CLI / Tri-ISA virtual LoRa mesh):
python tools/emu.py --arch arm --role companion --tcp 5555
python tools/emu.py --arch xtensa --role repeater
python tools/emu.py --mesh-demo

# End-to-end meshnet/MCRS v2/v3 & powersaving protocol conformance (emulator OR live USB boards):
python tools/proto_conformance.py --emu all
python tools/proto_conformance.py --emu-mesh
python tools/proto_conformance.py --port auto
```

Key flags on `tools/verify_all.py`:
- `--arch arm,rv32,xtensa` — restrict architectures
- `--suite crypto|protocol|ota|ble|rs-ext|proto-parity|ui-ota|wifi|sensors|ble-drv` (or `<arch>-<suite>`)
- `--board <name>` — restrict board firmware builds
- `--only-qemu` / `--only-build` / `--skip-purity` / `--no-cache`
- `-j N` — parallel worker count (default `min(6, cpu_count)`; use `-j 1` for sequential logs)

---

## 4. Non-Negotiable Rules & Invariants

1. **100% Pure Assembly in Firmware Trees**:
   - `arch/`, `boards/`, and `include/` must contain **ZERO** `.c`, `.cc`, `.cpp`, `.h`, or `.rs` files (enforced by `verify_all.py` purity check).
2. **Tri-ISA Parity**:
   - Protocol/crypto/OTA/BLE/UI changes must be kept in sync across `arch/arm/`, `arch/rv32/`, and `arch/xtensa/` with identical public symbol names (`mc_*`) and identical filenames.
3. **Xtensa `dc232b` + ESP32-S3 Compatibility**:
   - **NEVER** emit `muluh`, `mulsh`, `quou`, or `remu` in any Xtensa `.S` file (verified automatically by `verify_xtensa_disasm` in `verify_all.py`). Use `mull` on 16-bit limbs or shift-add helpers.
4. **Shared Constants Sync**:
   - Constants live in `include/*_consts.inc`. After modifying them, regenerate `tests/mc_consts.h`:
     ```powershell
     python tools/gen_c_consts.py
     ```
5. **Calling Conventions & Linker Hygiene**:
   - **ARM Thumb-2**: AAPCS (`r0-r3` args, `r4-r11,lr` callee-saved, 8-byte aligned `sp`); mark every function `.thumb_func` and `.type <name>, %function`.
   - **RV32IMAC**: ILP32 (`a0-a7` args, `s0-s11,ra` callee-saved, 16-byte aligned `sp`); use `.globl` and `.type <name>, @function`.
   - **Xtensa LX7**: Windowed ABI (`entry sp, <frame>=16*k`, incoming args `a2..a7`, outgoing `a10..a15` before `call8`, return `a2` via `retw.n`).
   - Put functions in individual `.section .text.<name>, "ax", ...` sections so `--gc-sections` works cleanly, and declare `.weak` for optional cross-module calls used in minimal QEMU suites (e.g., `protocol` does not link `timesync.S` or `storage_fs.S`).
6. **Keep Modules Small & Readable**:
   - Prefer splitting files before they exceed ~1,000–1,200 lines (both `toolchain.py` and `verify_all.py` auto-discover `*.S` in `crypto`, `core`, `ota`, `ble`, `proto`, `hal`).
   - Add a short `/* Register map: r5=..., r6=... */` comment at the top of long (>150L) functions/loops so readers don't have to trace callee-saved registers across hundreds of lines.
   - Prefer **1 instruction per line** (avoid packing multiple instructions with `;` in `rv32`/`xtensa`) so assembler diagnostics, diffs, and edits stay unambiguous.
   - After adding, renaming, or splitting `.S` files, run `python tools/symbol_index.py --write-doc`.
