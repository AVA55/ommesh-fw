<div align="center">

<img src="docs/images/hero-banner.jpg" alt="ommesh-fw — Bare-Metal Assembly Firmware for Ommesh" width="100%" />

<br />

# 🦊 ommesh-fw — Прошивка Ommesh на чистом ассемблере

**Полная прошивка с поддержкой протокола [MeshCore](https://github.com/meshcore-dev/MeshCore) и расширений [meshcore-rs](https://github.com/cm4ker/meshcore-rs), реализованная с нуля на чистом ассемблере сразу под 3 процессорные архитектуры и 10 аппаратных плат.**

> Версии `ommesh-fw` нумеруются последовательно (`1`, `2`, `3`, …) с сохранением обратной совместимости по протоколу. Сопоставление каждой версии с коммитами поддержки протокола публикуется на **[fw.ommesh.ru](https://fw.ommesh.ru)** (и в [`compat.json`](compat.json)).

[![Pure Assembly](https://img.shields.io/badge/Language-100%25_Pure_Assembly-00d8ff?style=for-the-badge&logo=assemblyscript&logoColor=white)](#архитектура-и-структура-исходников)
[![Zero C/C++/Rust](https://img.shields.io/badge/C_%2F_C%2B%2B_%2F_Rust-0_Lines-ff5f56?style=for-the-badge)](#архитектура-и-структура-исходников)
[![Architectures](https://img.shields.io/badge/ISAs-ARM_Thumb--2_%7C_RISC--V_RV32_%7C_Xtensa_LX7-2ecc71?style=for-the-badge)](#-три-процессорные-архитектуры--единый-протокол)
[![QEMU Verified](https://img.shields.io/badge/QEMU_Suites-15%2F15_PASS_(311_Checks)-f39c12?style=for-the-badge)](#сборка-и-проверка)
[![Silicon & RF Tested](https://img.shields.io/badge/Live_868_MHz_RF-Verified_on_Silicon-9b59b6?style=for-the-badge)](#-проверено-на-живом-железе-и-в-реальном-эфире)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=for-the-badge)](LICENSE)

*123 файла `.S` (~119 400 строк чистого ассемблера) • 12 линкер-скриптов • 20 готовых образов прошивок • в **5–23 раза компактнее** оригинала*

</div>

---

## ✨ Зачем и что это такое?

**ommesh-fw** — это бескомпромиссная bare-metal прошивка для экосистемы [Ommesh](https://ommesh.ru) (совместимая по радиоэфиру, флеш-разделам `MCRS` и USB/BLE-протоколу с сетью MeshCore и [meshcore-rs](https://github.com/cm4ker/meshcore-rs)), в которой **нет ни одной строчки C, C++, Rust или сторонних рантайм-библиотек**:

- **Никакого HAL-блоата и аллокаторов кучи:** прямое управление регистрами периферии (`USBD`, `SPIM` EasyDMA, `TWIM`, `SAADC`, `NVMC`, `QSPI`, `RNG`, `RTC`, `WDT`, `ST7735`, `SSD1306`) и детерминированные таблицы фиксированного размера в SRAM.
- **52–55 КБ на всю прошивку целиком** — включая криптографию `Ed25519`/`X25519`/`P-256`/`AES-128`/`SHA-256`/`SHA-512`, стек `BLE LESC`, дельта-обновления `OTA (bsdiff40 + zlib)`, `Room Server`, `MQTT/WebSocket/JWT`, драйверы `SX1262`/`LR2021`, датчики `CayenneLPP` и русский графический интерфейс!
- **Чтение родных настроек `meshcore-rs` из флеш-памяти:** при прошивке поверх `meshcore-rs` узел сам читает разделы `MCRS` (`Identity`, `Prefs`, `Channels`, `Clock`) и журнал контактов `MCLG`, мгновенно выходя в эфир со старым ключом, именем, частотой и всеми каналами.
- **Все исправления ошибок `meshcore-rs` (`dev.14..dev.28`) перенесены побитово** и покрыты автоматическими тестами под QEMU для всех трёх архитектур.

<div align="center">
  <img src="docs/images/size-comparison.jpg" alt="Firmware Size Comparison — ommesh-fw up to 23x smaller" width="100%" />
</div>

---

## 🧩 Три процессорные архитектуры — единый протокол

<div align="center">
  <img src="docs/images/mascot-tri-isa.jpg" alt="ARM Thumb-2 • RISC-V RV32IMAC • Xtensa LX7 Mascots" width="92%" />
</div>

Каждая подсистема реализована нативно на трёх разных системах команд с общими константами протокола (`include/meshcore_consts.inc`) и идентичным поведением на уровне каждого байта эфира:

| Архитектура | Целевые МК | Ассемблер / ABI | Трансиверы | Платы |
|---|---|---|---|---|
| **ARM Cortex-M4F** (`Thumb-2`) | Nordic **nRF52840** | `clang --target=thumbv7em-none-eabihf` (AAPCS) | Semtech `SX1262` (+ FEM `KCT8103L`) | `ProMicro (Faketec)`, `LilyGO T-Echo`, `Heltec T114`, `Heltec T096`, `Heltec Mesh Pocket` |
| **RISC-V** (`RV32IMAC`) | Espressif **ESP32-C6** | `clang --target=riscv32-unknown-none-elf` (`ilp32`) | Semtech `LR2021` | `Seeed XIAO ESP32-C6 + Core2021-HF` |
| **Xtensa** (`LX7`) | Espressif **ESP32-S3** | `xtensa-esp32s3-elf-gcc` (`call8` Windowed ABI\*) | Semtech `SX1262` (+ FEM `GC1109`/`KCT8103L`) | `Heltec V4`, `Heltec V3`, `Heltec Wireless Paper`, `LilyGo T3-S3` |

> *\*На Xtensa LX7 все 256-битные умножения поля `Curve25519` / `P-256` и деления написаны строго через 16-битные половинки без опкодов `muluh`/`mulsh`/`quou`/`remu`, гарантируя 100% совместимость как с реальным кремнием ESP32-S3, так и с `qemu-xtensa`.*

---

## 🛡️ Bare-Metal криптография, BLE LESC и дельта-OTA

<div align="center">
  <img src="docs/images/mascot-crypto-ota.jpg" alt="Bare-Metal Cryptography & Over-The-Air Updates" width="92%" />
</div>

### 🔐 Криптографическое ядро (без единой внешней зависимости)
- **Симметричное шифрование эфира:** `AES-128-ECB` (единый `S-box` на LoRa и BLE SMP без дублирования ПЗУ) + усечённый 2-байтный `HMAC-SHA256` (`Encrypt-then-MAC` / `MAC-then-Decrypt`), `SHA-256` и `SHA-512` (FIPS 180-4 / RFC 2104).
- **Идентичность и ключи MeshCore:** `Ed25519` в расширенном формате `orlp/ed25519` (совместимая генерация ключей, подпись и верификация `ADVERT` и `MCFW`-релизов) + конвертация точек Эдвардса в Монтгомери и лестница Монтгомери `X25519` для личных сообщений (`TXT_MSG`), `ANON_REQ` и `PATH`.
- **Стек Bluetooth LE Secure Connections (`ble/`):** константное по времени скалярное умножение на кривой **NIST P-256** (с отсевом внекривых точек и `DEBUG_PUBLIC_KEY`), функции `AES-CMAC`, `f4`, `f5`, `f6`, `g2`, `ah`, сервис **Nordic UART (ATT/GATT)**, 20-раундовый `SMP Passkey` пейринг, хранилище на 4 бонда с разрешением `RPA` по `IRK` и экспоненциальный локаут `60..3600 с`.

### 🪂 Обновления по воздуху (OTA `0xF0..0xF6`) и автономные установщики
- Потоковый декомпрессор **RFC 1950/1951 DEFLATE / zlib** (включая корректную обработку пустых и односимвольных деревьев расстояний `zopfli`, `dev.28`) + патчер **`bsdiff40`** + проверка подписи релиза `MCFW` по закреплённым ключам `fw.root` / `fw.owner`.
- **In-place планировщик секторов (`MCIP` / `MCRS-IP1`):** расчёт графа перемещения 4 КБ секторов с обратным планом отката, защитой от потери питания в любой точке записи и 3-загрузочным автоматом пробного запуска (`Trial Boot FSM`).
- **Два ультракомпактных автономных установщика для nRF52840:**
  - `promicro-installer` @ `0xEA000` — всего **2 676 байт** (22% от лимита 12 КБ);
  - `t-echo-installer` @ `0xED000` (QSPI XIP + NVMC) — всего **2 216 байт** (18% от лимита 12 КБ).

### 📡 Полный стек MeshCore + расширения `meshcore-rs`
- **Репитер и Room Server:** маршрутизация `FLOOD` / `DIRECT` / `TRANSPORT_FLOOD` / `TRACE` / `MULTIPART`, детектор петель, лимит 63 хопов, расширяемый фильтр дубликатов (`seen.size 160..512`), общий бюджет эфира `dutycycle 1..99` между репитером и комнатой, динамический `CR` по `SNR` (`4/5`..`4/8`), региональные хэштег-коды (`#Europe`, `#Russia` и др.), встроенный `Room Server` (до 8 подписчиков, кольцо на 16 постов), защита от перебора пароля (10 попыток / 10 минут).
- **Компаньон (протокол v14 + MCRS v3 `0x70`):** групповые каналы (`GRP_TXT`), личные сообщения с авто-подтверждением (`TXT_MSG` + `ACK`), бинарные датаграммы `PEER_DATA (0x38)` до 150 байт, 32-слотовая таблица ожидаемых `ACK` (8 основных + 24 буферных), `flood.guard`, `rtpath`, пагинация `SUB_ACL_PAGE`.
- **Сеть, время, датчики и экран:** `ESP-NOW` бридж (`LVSITANOS` + Fletcher-16), `MQTT 3.1.1` поверх `WebSocket` (RFC 6455) с авторизацией по `Ed25519 JWT`, подписанная синхронизация времени `meshcore-time/1`, отказоустойчивое NOR-хранилище (`MCRS` / `MCLG`, миграция ключей из `LittleFS v1`, коды сбоев `E01..E08`), кодек `CayenneLPP` (`INA219`, `INA226`, `BME280`, `SHT3x/4x`, `DS3231`, линейные регистровые датчики), когерентный NMEA GPS-парсер и русский страничный интерфейс для `SSD1306` OLED, `ST7735` IPS TFT и e-paper.

---

## 📻 Проверено на живом железе и в реальном эфире

Помимо автоматических проверок в QEMU, прошивка **ommesh-fw** прошла боевую проверку на реальной плате **Heltec Mesh Node T096 (nRF52840 + SX1262 + KCT8103L + ST7735 160×80)** в живой городской сети MeshCore (`868.731 МГц / BW 62.5 кГц / SF7 / CR 4/7`):

- **Bare-metal USB 2.0 CDC-ACM (`USBD`):** мгновенная энумерация в Windows с обходом аппаратных errata nRF52840 (`171 / 187 / 199`) и автоматическим сбросом в UF2-загрузчик по `1200-baud touch` (`GPREGRET = 0x57`) — перепрошивка за 6 секунд без нажатия кнопок.
- **Цветной экран ST7735 160×80 и навигация кнопкой:** русские страницы (`ДОМ`, `СООБЩ`, `РЯДОМ`, `РАДИО`, `GPS`, `АДВЕРТ`), отрисовка кириллицы и эмодзи-иконки `🔥`, живой вольтметр АКБ через `SAADC`.
- **Бесшовный подхват флеш-памяти `meshcore-rs`:** автоматическая загрузка профиля `PKIO 🔥`, всех 9 пользовательских каналов и 95 контактов без единой перезаписи пользовательских секторов.
- **Двусторонний радиообмен в живой сети:**
  - Приём и расшифровка реальных канальных сообщений (`GRP_TXT`, `SNR +12.5..+13.0 dB`) от узлов сети и ретрансляция городскими репитерами;
  - Передача канальных сообщений и `Self-Advert` через усилитель `KCT8103L`, подтверждённая приёмом на эталонной ноде `meshcore-rs` (`SNR +11.75 dB`) и эхом городских репитеров;
  - Двусторонний обмен личными сообщениями по **`X25519 ECDH`** (`TXT_MSG`) с автоматической генерацией и приёмом эфирных `ACK`.

---

## 📦 Матрица поддерживаемых плат и прошивок (10 устройств / 20 образов)

<div align="center">
  <img src="docs/images/hardware-matrix.jpg" alt="ommesh-fw Supported Hardware Matrix — 10 Boards / 3 ISAs" width="100%" />
</div>

<details>
<summary><b>📊 Развернуть точную побайтовую таблицу всех 20 бинарных сборок (<code>.text</code> / <code>.data</code> / <code>.bss</code>)</b></summary>

<br />

| Образ прошивки | Архитектура / МК | Радиочасть | `.text` | `.data` | `.bss` | Итоговый образ | Компактнее `meshcore-rs` | Статус верификации |
|---|---|---|---:|---:|---:|---:|---:|---|
| `promicro-repeater` | ARM / nRF52840 | SX1262 | 52 340 B | 72 B | 61 120 B | **52 484 B** | ~4.9× | UF2 206 blks, `CRC16=0`, `MCRS-NRF` OK |
| `promicro-companion` | ARM / nRF52840 | SX1262 | 55 612 B | 76 B | 58 296 B | **55 756 B** | ~4.8× | UF2 218 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-repeater` | ARM / nRF52840 | SX1262 + QSPI | 52 356 B | 72 B | 61 120 B | **52 500 B** | ~6.1× | UF2 206 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-companion` | ARM / nRF52840 | SX1262 + QSPI | 55 628 B | 76 B | 58 296 B | **55 772 B** | ~5.6× | UF2 218 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t114-repeater` | ARM / nRF52840 | SX1262 | 52 332 B | 72 B | 61 120 B | **52 476 B** | ~5.0× | UF2 205 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t114-companion` | ARM / nRF52840 | SX1262 | 55 604 B | 76 B | 58 296 B | **55 748 B** | ~4.8× | UF2 218 blks, `CRC16=0`, `MCRS-NRF` OK |
| `t096-companion` | ARM / nRF52840 | SX1262 + KCT8103L | 55 644 B | 76 B | 58 296 B | **55 788 B** | ~4.8× | **Проверен в живом эфире 868 МГц** + UF2 OK |
| `mesh-pocket-companion` | ARM / nRF52840 | SX1262 | 55 608 B | 76 B | 58 296 B | **55 752 B** | ~4.9× | UF2 218 blks, `CRC16=0`, `MCRS-NRF` OK |
| `xiao-c6-repeater` | RV32 / ESP32-C6 | Semtech LR2021 | 53 028 B | 0 B | 123 792 B | **53 104 B** | **~21×** | ESP32-C6 `esptool image_info` valid |
| `xiao-c6-companion` | RV32 / ESP32-C6 | Semtech LR2021 | 45 364 B | 0 B | 117 168 B | **45 440 B** | **~23×** | ESP32-C6 `esptool image_info` valid |
| `heltec-v4-repeater` | Xtensa / ESP32-S3 | SX1262 + FEM | 49 616 B | 0 B | 55.8 KB\* | **110 720 B\*** | ~16× | ESP32-S3 `esptool image_info` valid |
| `heltec-v4-companion` | Xtensa / ESP32-S3 | SX1262 + FEM | 47 744 B | 0 B | 55.2 KB\* | **109 504 B\*** | ~16× | ESP32-S3 `esptool image_info` valid |
| `heltec-v3-repeater` | Xtensa / ESP32-S3 | SX1262 | 49 616 B | 0 B | 55.8 KB\* | **110 720 B\*** | ~13× | ESP32-S3 `esptool image_info` valid |
| `heltec-v3-companion` | Xtensa / ESP32-S3 | SX1262 | 47 744 B | 0 B | 55.2 KB\* | **109 504 B\*** | ~13× | ESP32-S3 `esptool image_info` valid |
| `heltec-paper-repeater` | Xtensa / ESP32-S3 | SX1262 | 49 632 B | 0 B | 55.8 KB\* | **110 720 B\*** | ~13× | ESP32-S3 `esptool image_info` valid |
| `heltec-paper-companion` | Xtensa / ESP32-S3 | SX1262 | 47 760 B | 0 B | 55.2 KB\* | **109 504 B\*** | ~13× | ESP32-S3 `esptool image_info` valid |
| `t3s3-repeater` | Xtensa / ESP32-S3 | SX1262 | 49 616 B | 0 B | 55.8 KB\* | **110 704 B\*** | ~9× | ESP32-S3 `esptool image_info` valid |
| `t3s3-companion` | Xtensa / ESP32-S3 | SX1262 | 47 744 B | 0 B | 55.2 KB\* | **109 488 B\*** | ~8.5× | ESP32-S3 `esptool image_info` valid |
| `promicro-installer` | ARM / nRF52840 | NVMC | 2 676 B | 0 B | 4 240 B | **2 676 B** | 22% от 12 КБ | Автономный загрузчик @ `0xEA000` |
| `t-echo-installer` | ARM / nRF52840 | QSPI + NVMC | 2 216 B | 0 B | 7 984 B | **2 216 B** | 18% от 12 КБ | Автономный загрузчик @ `0xED000` |

*\*В образах ESP32-S3 присутствует выравнивание страницы MMU 64 КБ между сегментами DROM (`0x3C000020`) и IROM (`0x42010020`); реальный размер машинного кода и констант составляет всего **47.7–49.6 КБ**.*

</details>

---

## 🗺️ Архитектура и структура исходников

```mermaid
flowchart TB
    subgraph HW["10 аппаратных плат (boards/*)"]
        NRF["nRF52840 (ARM Thumb-2)<br/>ProMicro • T-Echo • T114 • T096 • MeshPocket"]
        C6["ESP32-C6 (RISC-V RV32IMAC)<br/>XIAO ESP32-C6"]
        S3["ESP32-S3 (Xtensa LX7)<br/>Heltec V4 • V3 • Paper • LilyGo T3-S3"]
    end

    subgraph HAL["Bare-Metal HAL & Радиодрайверы (arch/*/hal, radio)"]
        PERIPH["USBD CDC-ACM • SPIM EasyDMA • TWIM • SAADC<br/>NVMC / QSPI • TRNG • RTC / WDT • ST7735 / SSD1306"]
        RADIOS["Semtech SX1262 (+ FEM KCT8103L / GC1109)<br/>Semtech LR2021"]
    end

    subgraph CORE["Чистое ассемблерное ядро MeshCore (arch/*/crypto, core, ble, ota, proto)"]
        CRYPTO["Криптография<br/>SHA-256/512 • HMAC • AES-128<br/>Ed25519 • X25519 • NIST P-256"]
        MESH["Маршрутизация и роли<br/>Packet Codec • SeenTable • Flood/Direct/Trace<br/>Repeater CLI • Companion v14 • Room Server"]
        EXT["Протоколы и хранилище<br/>BLE LESC NUS • OTA (zlib + bsdiff40 + MCIP)<br/>MCRS v3 • Regions • TimeSync • MQTT/WS/JWT<br/>NOR Safe Store • CayenneLPP • Русский UI"]
    end

    HW --> HAL --> CORE
```

```text
include/
  meshcore_consts.inc     # Единые константы пакетов, структур, команд v14, MCRS v3, OTA и регистров радио
arch/
  arm/                    # ARM Cortex-M4F (Thumb-2) — 31 ассемблерный модуль (.S)
  rv32/                   # RISC-V RV32IMAC (ESP32-C6) — 26 ассемблерных модулей (.S)
  xtensa/                 # Xtensa LX7 (ESP32-S3) — 26 ассемблерных модулей (.S)
    ├── crypto/           # sha256.S, sha512.S, aes128.S, ed25519.S (Curve25519 + X25519)
    ├── core/             # packet.S, advert.S, radio_math.S, mesh.S, repeater.S, companion.S
    ├── ble/              # p256.S, ble_crypto.S (CMAC/f4/f5/f6/g2/ah), att_smp.S (NUS + LESC)
    ├── ota/              # inflate.S (DEFLATE/zlib), release.S (MCFW), inplace.S (MCIP), ota.S
    ├── proto/            # mcrs_ext.S, region_room.S, storage_fs.S, sensors_gps_ui.S
    ├── radio/            # sx1262.S, lr2021.S
    ├── hal/              # startup.S, clock_rtc.S, gpio_spim.S, uart_usb.S, nvmc_rng.S, twim_display.S
    └── app/              # app_repeater.S, app_companion.S
boards/                   # Конфигурации пинов, линкер-скрипты (.ld) и установщики для всех 10 плат
tests/                    # 15 автономных тестовых наборов под QEMU (ARM, RV32, Xtensa — 311 проверок)
tools/
  toolchain.py            # Сборщик для 3 архитектур (LLVM clang/lld + xtensa-esp-elf + esptool)
  elf2uf2.py              # Генератор UF2 с MCRS-NRF SHA-256 трейлером и zero-CRC компенсацией (CRC16 == 0)
  verify_all.py           # Полный конвейер проверки чистоты кода, 15 QEMU-наборов и сборки всех 20 прошивок
docs/
  ABI_SPEC.md             # Спецификация регистровых конвенций и структур в памяти для ARM/RV32/Xtensa
  PHASE2_MESHCORE_RS_SPEC.md # Карта соответствия подсистем и багфиксов meshcore-rs 0.9.0-dev.28
```

---

## 🚀 Сборка и проверка

### 1. Полная сборка всех 20 прошивок + прогон всех 15 QEMU-сюитов
```powershell
python tools/verify_all.py
```
Скрипт проверяет отсутствие любых `.c/.cpp/.h/.rs` файлов в дереве исходников, собирает и исполняет в QEMU (`qemu-arm-static`, `qemu-riscv32-static`, `qemu-xtensa-static`) все **15 тестовых наборов (311 криптографических, протокольных, BLE, OTA и аппаратно-моковых проверок)**, а затем собирает и валидирует все **20 бинарных образов** в `dist/`.

### 2. Сборка отдельной платы и роли
```powershell
# Heltec Mesh Node T096 (nRF52840 Companion -> dist/t096-companion.uf2)
python tools/toolchain.py build --board t096 --role companion

# nRF52840 Pro Micro / Faketec (Repeater -> dist/promicro-repeater.uf2)
python tools/toolchain.py build --board promicro --role repeater

# Seeed XIAO ESP32-C6 + LR2021 (Repeater -> dist/xiao-c6-repeater.bin)
python tools/toolchain.py build --board xiao-c6 --role repeater

# Heltec WiFi LoRa 32 V4 (ESP32-S3 Companion -> dist/heltec-v4-companion.bin)
python tools/toolchain.py build --board heltec-v4 --role companion
```

### 3. Прошивка плат nRF52840 по UF2
Переведите плату в UF2-режим (двойное нажатие `RST` либо автоматический `1200-baud touch` на COM-порту) и скопируйте готовый файл `dist/<board>-<role>.uf2` на появившийся USB-накопитель (`HT-n5262G`, `FTHR840`, `TECHOBOOT` и т.д.). Все разделы настроек `meshcore-rs` (`0x9C000..0xE9FFF`) сохраняются нетронутыми!

---

## 📄 Лицензия и благодарности

Проект распространяется под лицензией **[MIT](LICENSE)**.
Создано на основе протокола [MeshCore](https://github.com/meshcore-dev/MeshCore) и архитектуры [meshcore-rs](https://github.com/cm4ker/meshcore-rs).
