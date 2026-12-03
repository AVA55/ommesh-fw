# MeshCore-RS Pure Assembly (`meshcore_asm`)

100% hand-written assembly port of [meshcore-rs](https://github.com/cm4ker/meshcore-rs) (**v0.9.0-dev.28 / MeshCore v1.18** wire-compatible LoRa mesh firmware + OTA + BLE LESC + MCRS v3 + all upstream bug fixes) targeting **all 10 devices** across **3 CPU architectures**:

- **ARM Cortex-M4F (Thumb-2)** — nRF52840 (`promicro`, `t-echo`, `t114`, `t096`, `mesh-pocket`) + standalone installers (`promicro-installer` @ `0xEA000`, `t-echo-installer` @ `0xED000`)
- **RISC-V RV32IMAC** — ESP32-C6 (`xiao-c6` + Semtech LR2021)
- **Xtensa LX7** — ESP32-S3 (`heltec-v4`, `heltec-v3`, `heltec-paper`, `t3s3`)

Zero C, zero C++, zero Rust in firmware images: **123 pure `.S` files (115,878 lines) + 12 linker scripts**.

---

## Verified Firmware Matrix (20 Binaries / 10 Boards / 3 ISAs)

Every firmware image links **all** `meshcore-rs` subsystems live (verified via `nm` symbol retention, 15 live QEMU test suites / 310 checks, zero-CRC UF2, and `esptool image_info`):
- **Crypto**: SHA-256, HMAC-SHA256, SHA-512, AES-128-ECB (shared between LoRa & BLE — no duplicate S-box, `dev.28`), Ed25519 (`orlp`), X25519 ECDH
- **OTA & Installers**: RFC 1950/1951 streaming DEFLATE/zlib (incl. `zopfli` empty/1-symbol distance trees, `dev.28`), IEEE CRC-32, `bsdiff40`, Ed25519 signed `MCFW` release envelopes, `MCIP`/`MCRS-IP1` in-place page planner + reverse rollback plan + power-loss resume, OTA `0xF0..0xF6` (#25 `NoRollbackSpace`, #29 3-boot rollback FSM, #40 pause/resume + adaptive RTT backoff, #47 session ownership), `.mcrs` metadata, plus standalone pure-ASM `promicro-installer` & `t-echo-installer`
- **BLE Host (`firmware/ble`)**: constant-time NIST P-256 ECDH (rejects `DEBUG_PUBLIC_KEY` & off-curve), AES-CMAC / `f4`/`f5`/`f6`/`g2`/`ah` / RPA, Nordic UART Service ATT/GATT, 20-round SMP LESC passkey pairing + 4-bond IRK + 60s..3600s lockout backoff, PRNG seeded from hardware TRNG
- **Protocol, Storage, Sensors, GPS, UI & Bug Fixes (`dev.14..28`)**: MCRS v3 (`0x70`: `SUB_INFO`, `PEER_DATA 0x38` <=150B, `SUB_ACL_PAGE 0x04` #31), 32-slot ACK, `flood.guard`, `rtpath`, `seen.size` 160..512, `flood.ttl`, shared Room+Repeater `dutycycle` `1..99` (#23/#28), `dyncr`, regions, Room Server, signed TimeSync (`meshcore-time/1`), ESP-NOW bridge (`LVSITANOS`), MQTT 3.1.1 / WebSocket / Ed25519 JWT, power-fail-safe storage (`LOG_MAGIC` last #54/#55/#51, `save_pair` #59, rescue magic zero #61/#62, `nWRITE<=2` #26/#33), LittleFS v1 `_main.id` migrator, crash codes `E01..E08`, CayenneLPP + INA219 (`0x399F`)/INA226 (unsigned u16 power #42 + `DIE_ID 0x2261` #43 + triggered #34)/BME280/SHT3x-4x/DS3231 (#37)/linear descriptor, coherent RMC-only GPS (#48), role-split Russian UI + #20 SSD1306 clear while `0xAE` OFF, #22 empty reset, #32/#50 63-hop caps, #46/#53 SPI flush, #52 LR2021 CAD, #57/#49 frame checks, #58 ADVERT unsigned tail rejection, and nRF52840 Errata 87 FPU sleep fix.

| Binary | Arch / MCU | Radio | `.text` | `.data` | `.bss` | Packaged `.bin` | vs `meshcore-rs` | Verification |
|---|---|---|---:|---:|---:|---:|---:|---|
| `promicro-repeater` | ARM / nRF52840 | SX1262 | 49,356 B | 64 B | 38,024 B | 49,492 B | ~5.2× smaller | UF2 194 blks, `CRC16=0`, `MCRS-NRF` OK |
| `promicro-companion` | ARM / nRF52840 | SX1262 | 47,380 B | 68 B | 34,984 B | 47,520 B | ~5.6× smaller | UF2 186 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-repeater` | ARM / nRF52840 | SX1262 | 49,372 B | 64 B | 38,024 B | 49,508 B | ~6.5× smaller | UF2 194 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-companion` | ARM / nRF52840 | SX1262 | 47,396 B | 68 B | 34,984 B | 47,536 B | ~6.6× smaller | UF2 186 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t114-repeater` | ARM / nRF52840 | SX1262 | 49,348 B | 64 B | 38,024 B | 49,484 B | ~5.3× smaller | UF2 194 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t114-companion` | ARM / nRF52840 | SX1262 | 47,372 B | 68 B | 34,984 B | 47,512 B | ~5.6× smaller | UF2 186 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t096-companion` | ARM / nRF52840 | SX1262 + KCT8103L | 47,404 B | 68 B | 34,984 B | 47,544 B | ~5.6× smaller | UF2 186 blks, `CRC16=0`, `MCRS-NRF` OK |
| `mesh-pocket-companion` | ARM / nRF52840 | SX1262 | 47,376 B | 68 B | 34,984 B | 47,516 B | ~5.7× smaller | UF2 186 blks, `CRC16=0`, `MCRS-NRF` OK |
| `xiao-c6-repeater` | RV32 / ESP32-C6 | LR2021 | 53,028 B | 0 | 123,792 B | 53,104 B | ~21× smaller | ESP32-C6 `esptool` valid |
| `xiao-c6-companion` | RV32 / ESP32-C6 | LR2021 | 45,364 B | 0 | 117,168 B | 45,440 B | ~23× smaller | ESP32-C6 `esptool` valid |
| `heltec-v4-repeater` | Xtensa / ESP32-S3 | SX1262 + FEM | 49,616 B | 0 | 55.8 KB\* | 110,720 B\* | ~16× smaller | ESP32-S3 `esptool` valid |
| `heltec-v4-companion` | Xtensa / ESP32-S3 | SX1262 + FEM | 47,744 B | 0 | 55.2 KB\* | 109,504 B\* | ~16× smaller | ESP32-S3 `esptool` valid |
| `heltec-v3-repeater` | Xtensa / ESP32-S3 | SX1262 | 49,616 B | 0 | 55.8 KB\* | 110,720 B\* | ~13× smaller | ESP32-S3 `esptool` valid |
| `heltec-v3-companion` | Xtensa / ESP32-S3 | SX1262 | 47,744 B | 0 | 55.2 KB\* | 109,504 B\* | ~13× smaller | ESP32-S3 `esptool` valid |
| `heltec-paper-repeater` | Xtensa / ESP32-S3 | SX1262 | 49,632 B | 0 | 55.8 KB\* | 110,720 B\* | ~13× smaller | ESP32-S3 `esptool` valid |
| `heltec-paper-companion` | Xtensa / ESP32-S3 | SX1262 | 47,760 B | 0 | 55.2 KB\* | 109,504 B\* | ~13× smaller | ESP32-S3 `esptool` valid |
| `t3s3-repeater` | Xtensa / ESP32-S3 | SX1262 | 49,616 B | 0 | 55.8 KB\* | 110,704 B\* | ~9× smaller | ESP32-S3 `esptool` valid |
| `t3s3-companion` | Xtensa / ESP32-S3 | SX1262 | 47,744 B | 0 | 55.2 KB\* | 109,488 B\* | ~8.5× smaller | ESP32-S3 `esptool` valid |
| `promicro-installer` | ARM / nRF52840 | NVMC | 2,676 B | 0 | 4,240 B | 2,676 B | 22% of 12 KB | Standalone @ `0xEA000` |
| `t-echo-installer` | ARM / nRF52840 | QSPI + NVMC | 2,216 B | 0 | 7,984 B | 2,216 B | 18% of 12 KB | Standalone @ `0xED000` |

*\*ESP32-S3 images include a 64 KiB MMU page alignment gap between DROM (`0x3C000020`) and IROM (`0x42010020`); actual code+rodata is 47.7–49.6 KiB and actual `.dram0.bss` is ~55 KiB.*

---

## Build & Verify Everything

```powershell
# Runs source purity + all 15 live QEMU suites (310 checks) + builds & verifies all 20 binaries
python tools/verify_all.py

# Build a single board / role
python tools/toolchain.py build --board promicro --role repeater
python tools/toolchain.py build --board xiao-c6 --role companion
python tools/toolchain.py build --board heltec-v4 --role repeater
```

See [docs/ABI_SPEC.md](docs/ABI_SPEC.md) and [docs/PHASE2_MESHCORE_RS_SPEC.md](docs/PHASE2_MESHCORE_RS_SPEC.md) for the complete architecture, wire formats, and bug-fix mapping.
