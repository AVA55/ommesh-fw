# MeshCore Pure Assembly (`meshcore_asm`)

100% hand-written assembly port of [meshcore-rs](https://github.com/cm4ker/meshcore-rs) (**MeshCore v1.18** wire-compatible LoRa mesh firmware) targeting **all 10 devices** across **3 CPU architectures**:

- **ARM Cortex-M4F (Thumb-2)** — nRF52840 (`promicro`, `t-echo`, `t114`, `t096`, `mesh-pocket`)
- **RISC-V RV32IMAC** — ESP32-C6 (`xiao-c6` + Semtech LR2021)
- **Xtensa LX7** — ESP32-S3 (`heltec-v4`, `heltec-v3`, `heltec-paper`, `t3s3`)

Zero C, zero C++, zero Rust in firmware images: **79 pure `.S` files (37,580 lines)** plus **10 board linker scripts**.

---

## Verified Firmware Images (18 Images / 10 Boards / 3 ISAs)

Every image includes full hand-written **SHA-256, HMAC-SHA256, SHA-512, AES-128-ECB, Ed25519, X25519 ECDH**, MeshCore v1.18 packet/advert/routing/CLI/companion-v14 protocol core, radio driver (**SX1262** or **LR2021**), bare-metal MCU HAL, display init, and exact board pinouts from `meshcore_rust`:

| Firmware Image | Arch / MCU | Radio | `.text` | `.data` | `.bss` | Packaged Size | Package & Verification |
|---|---|---|---:|---:|---:|---:|---|
| `promicro-repeater` | ARM / nRF52840 | SX1262 | 16,048 B | 0 | 4,480 B | 16,112 B | UF2 (63 blks, `0x26000`, `MCRS-NRF` OK) |
| `promicro-companion` | ARM / nRF52840 | SX1262 | 15,240 B | 0 | 4,620 B | 15,304 B | UF2 (60 blks, `0x26000`, `MCRS-NRF` OK) |
| `t-echo-repeater` | ARM / nRF52840 | SX1262 | 16,064 B | 0 | 4,480 B | 16,128 B | UF2 (63 blks, `0x26000`, `MCRS-NRF` OK) |
| `t-echo-companion` | ARM / nRF52840 | SX1262 | 15,256 B | 0 | 4,620 B | 15,320 B | UF2 (60 blks, `0x26000`, `MCRS-NRF` OK) |
| `t114-repeater` | ARM / nRF52840 | SX1262 | 16,040 B | 0 | 4,480 B | 16,104 B | UF2 (63 blks, `0x26000`, `MCRS-NRF` OK) |
| `t114-companion` | ARM / nRF52840 | SX1262 | 15,232 B | 0 | 4,620 B | 15,296 B | UF2 (60 blks, `0x26000`, `MCRS-NRF` OK) |
| `t096-companion` | ARM / nRF52840 | SX1262 + KCT8103L | 15,264 B | 0 | 4,620 B | 15,328 B | UF2 (60 blks, `0x26000`, `MCRS-NRF` OK) |
| `mesh-pocket-companion` | ARM / nRF52840 | SX1262 | 15,236 B | 0 | 4,620 B | 15,300 B | UF2 (60 blks, `0x26000`, `MCRS-NRF` OK) |
| `xiao-c6-repeater` | RV32 / ESP32-C6 | LR2021 | 16,388 B | 0 | 3,020 B | 16,464 B | ESP32-C6 image (`esptool` valid) |
| `xiao-c6-companion` | RV32 / ESP32-C6 | LR2021 | 15,400 B | 0 | 3,148 B | 15,488 B | ESP32-C6 image (`esptool` valid) |
| `heltec-v4-repeater` | Xtensa / ESP32-S3 | SX1262 + FEM | 16,208 B | 0 | 3.9 KB* | 80,000 B* | ESP32-S3 image (`esptool` valid) |
| `heltec-v4-companion` | Xtensa / ESP32-S3 | SX1262 + FEM | 15,488 B | 0 | 4.1 KB* | 79,552 B* | ESP32-S3 image (`esptool` valid) |
| `heltec-v3-repeater` | Xtensa / ESP32-S3 | SX1262 | 16,192 B | 0 | 3.9 KB* | 79,984 B* | ESP32-S3 image (`esptool` valid) |
| `heltec-v3-companion` | Xtensa / ESP32-S3 | SX1262 | 15,488 B | 0 | 4.1 KB* | 79,552 B* | ESP32-S3 image (`esptool` valid) |
| `heltec-paper-repeater` | Xtensa / ESP32-S3 | SX1262 | 16,192 B | 0 | 3.9 KB* | 79,984 B* | ESP32-S3 image (`esptool` valid) |
| `heltec-paper-companion` | Xtensa / ESP32-S3 | SX1262 | 15,488 B | 0 | 4.1 KB* | 79,552 B* | ESP32-S3 image (`esptool` valid) |
| `t3s3-repeater` | Xtensa / ESP32-S3 | SX1262 | 16,176 B | 0 | 3.9 KB* | 79,968 B* | ESP32-S3 image (`esptool` valid) |
| `t3s3-companion` | Xtensa / ESP32-S3 | SX1262 | 15,472 B | 0 | 4.1 KB* | 79,536 B* | ESP32-S3 image (`esptool` valid) |

*\*Note on ESP32-S3 image size: the linker reserves a 64 KiB MMU page alignment gap between DROM (`0x3C000020`) and IROM (`0x42010020`) for ESP32-S3 cache mapping; actual code+rodata is ~15.5–16.2 KiB and actual `.dram0.bss` is ~4 KiB.*

---

## Crypto Engine Size Comparison (Pure ASM, Byte-Exact vs `meshcore_rust`)

| Architecture | `sha256.o` | `aes128.o` | `sha512.o` | `ed25519.o` | Total Crypto `.text` |
|---|---:|---:|---:|---:|---:|
| **ARM Thumb-2** (`umaal` F_{2^255-19}) | 1,150 B | 1,660 B | 1,816 B | 4,252 B | **8,878 B** |
| **Xtensa LX7** (16-bit limb `mull` F_{2^255-19}) | 1,146 B | 1,697 B | 1,758 B | 4,344 B | **8,945 B** |
| **RISC-V RV32IMAC** (`mul`/`mulhu` F_{2^255-19}) | 1,798 B | 1,714 B | 2,250 B | 5,348 B | **11,110 B** |

---

## Layout

```text
docs/ABI_SPEC.md          Calling conventions, struct layouts, ABI contract
include/meshcore_consts.inc  Shared GAS constants across ARM, RV32, Xtensa
arch/{arm,rv32,xtensa}/
  crypto/                 sha256.S, aes128.S, sha512.S, ed25519.S
  core/                   packet.S, advert.S, radio_math.S, mesh.S, repeater.S, companion.S
  radio/                  sx1262.S (ARM & Xtensa), lr2021.S (RV32)
  hal/                    Bare-metal nRF52840 / ESP32-C6 / ESP32-S3 peripheral drivers
  app/                    app_repeater.S, app_companion.S
boards/<board>/           board.S (pinouts from meshcore_rust) + linker.ld
tests/{arm,rv32,xtensa}/  Standalone QEMU crypto & integrated protocol+radio suites
tools/
  toolchain.py            Cross-assembler, linker, QEMU runner, UF2 & ESP packager
  elf2uf2.py              Adafruit nRF52840 UF2 + MCRS-NRF trailer generator
  gen_vectors.py          Golden test vector generator synced with meshcore_rust
  verify_all.py           Full source purity + 6 QEMU suites + 18-image build & validation
```

---

## Build & Verify

```powershell
# Run EVERYTHING: purity check + all 6 live QEMU suites + build & verify all 18 firmware images
python tools/verify_all.py

# Build a single board / role
python tools/toolchain.py build --board promicro --role repeater
python tools/toolchain.py build --board xiao-c6 --role companion
python tools/toolchain.py build --board heltec-v4 --role repeater
```

## Scope Notes vs Full `meshcore_rust`

This pure-assembly firmware implements the **complete bare-metal LoRa mesh core**:
- Full byte-exact cryptography (SHA-256, HMAC-SHA256, SHA-512, AES-128-ECB, `encrypt_then_mac`/`mac_then_decrypt`, Ed25519 `orlp` keys/sign/verify, X25519 ECDH with small-order/off-curve rejection)
- MeshCore v1.18 wire packets, transport codes, 1/2/3-byte hop paths, dedup ring buffer, flood/direct/TRACE routing, signed ADVERTs, LoRa airtime math
- Repeater text CLI + Companion v14 binary serial framing
- Full SX1262 (+ Heltec V4 / T096 FEM) and Semtech LR2021 SPI radio drivers
- Bare-metal startup, clock/RTC/SYSTIMER, WDT, GPIO/SPI/I2C, UART/USB-JTAG, TRNG, display init, and SoftDevice S140 SVC hooks

Not ported into bare-metal assembly (requires proprietary binary blobs on ESP32 or multi-hundred-KB stacks): Wi-Fi/TCP/MQTT/SNTP, full BLE GATT/SMP host stack, delta zlib/bsdiff OTA, GPS NMEA parsing, and full U8g2 Russian UI layout engine.
