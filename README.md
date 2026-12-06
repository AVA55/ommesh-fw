<div align="center">

<img src="docs/images/hero-banner.jpg" alt="ommesh-fw — Bare-Metal Assembly Firmware for Ommesh" width="100%" />

<br />

# 🦊 ommesh-fw — Прошивка Ommesh на чистом ассемблере

**Полная прошивка с поддержкой протокола [MeshCore](https://github.com/meshcore-dev/MeshCore) и расширений [meshcore-rs](https://github.com/cm4ker/meshcore-rs), реализованная с нуля на чистом ассемблере сразу под 3 процессорные архитектуры (`ARM Thumb-2`, `RISC-V RV32`, `Xtensa LX7`).**

> Версии `ommesh-fw` нумеруются последовательно (`1`, `2`, `3`, …) с сохранением обратной совместимости по протоколу. Сопоставление каждой версии с коммитами поддержки протокола публикуется на **[fw.ommesh.ru](https://fw.ommesh.ru)** (и в [`compat.json`](compat.json)).

[![Pure Assembly](https://img.shields.io/badge/Language-100%25_Pure_Assembly-00d8ff?style=for-the-badge&logo=assemblyscript&logoColor=white)](#архитектура-и-структура-исходников)
[![Zero C/C++/Rust](https://img.shields.io/badge/C_%2F_C%2B%2B_%2F_Rust-0_Lines-ff5f56?style=for-the-badge)](#архитектура-и-структура-исходников)
[![Architectures](https://img.shields.io/badge/ISAs-ARM_Thumb--2_%7C_RISC--V_RV32_%7C_Xtensa_LX7-2ecc71?style=for-the-badge)](#-три-процессорные-архитектуры--единый-протокол)
[![QEMU Verified](https://img.shields.io/badge/QEMU-All_Suites_PASS-f39c12?style=for-the-badge)](#сборка-и-проверка)
[![Silicon & RF Tested](https://img.shields.io/badge/Live_868_MHz_RF-Verified_on_Silicon-9b59b6?style=for-the-badge)](#-проверено-на-живом-железе-и-в-реальном-эфире)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=for-the-badge)](LICENSE)

*100% чистый ассемблер (`.S`/`.inc` + `.ld`) • 3 процессорные архитектуры • Zero-Blob Wi-Fi/BLE • в **2–9 раз компактнее** аналогов на Rust/C++*

</div>

---

## ✨ Зачем и что это такое?

**ommesh-fw** — это бескомпромиссная bare-metal прошивка для экосистемы [Ommesh](https://ommesh.ru) (совместимая по радиоэфиру, флеш-разделам `MCRS`/`MCLG` и USB/BLE-протоколу с сетью MeshCore и [meshcore-rs](https://github.com/cm4ker/meshcore-rs)), в которой **нет ни одной строчки C, C++, Rust или бинарных радио-блобов ESP-IDF**:

- **Никакого HAL-блоата и аллокаторов кучи:** прямое управление регистрами периферии (`USBD`, `SPIM` EasyDMA, `TWIM`, `SAADC`/eFuse `ADC`, `TSENS`/`TEMP`, `NVMC`, `QSPI`, `RNG`, `RTC`, `WDT`, `WMAC DMA`, `BLE 5.0` Mask ROM LL, `SSD1306`, `ST7735`, `ST7789`, `SSD1680/1681/1682`) и детерминированные таблицы фиксированного размера в SRAM.
- **В 2–9 раз компактнее аналогов на Rust/C++** — включая полную криптографию (`Ed25519`/`X25519`/`P-256`/`AES-128`/`SHA-256`/`SHA-512`), бесблобовые стеки **Wi-Fi 802.11 + WPA2-PSK + TCP/IP + MQTT** и **BLE 5.0 / S140 LESC**, потоковую дельта-OTA (`bsdiff40 + zlib + MCIP`), `Room Server`, `TimeServe`, драйверы `SX1262`/`LR2021`, датчики `CayenneLPP` и русский графический интерфейс для OLED, TFT и E-Paper.
- **Бесшовный переход с `meshcore-rs`:** при прошивке поверх `meshcore-rs` узел сам читает разделы `MCRS` (`Identity`, `Prefs`, `Channels`, `Clock`), `MCUI v2` и журнал контактов `MCLG`, мгновенно выходя в эфир со старым ключом, именем, частотой и всеми каналами.
- **Актуальная совместимость с протоколом (`compat.json`):** перенесены ключевые изменения `MeshCore` (read-only пароль и сохранённый `ACL`, подписки на телеметрию, периодический GPS и `GpsGuard`, RTC guard, `advert.loc`, `adc.multiplier`, `ble.name`, дробный `tz.offset`, `Scope 0`, фильтрация LoRa без CRC) и `meshcore-rs` (хранилище `MCRS`/`MCLG`, `MCRS v3`, потоковая дельта-OTA, `TimeServe`, `BLE LESC`, внутренняя температура МК в `CayenneLPP`).

<div align="center">
  <img src="docs/images/size-comparison.jpg" alt="Firmware Size Comparison — ommesh-fw up to 9x smaller" width="100%" />
</div>

---

## 🧩 Три процессорные архитектуры — единый протокол

<div align="center">
  <img src="docs/images/mascot-tri-isa.jpg" alt="ARM Thumb-2 • RISC-V RV32IMAC • Xtensa LX7 Mascots" width="92%" />
</div>

Каждая подсистема реализована нативно на трёх разных системах команд с общими константами протокола (`include/*_consts.inc`) и идентичным поведением на уровне каждого байта эфира:

| Архитектура | Целевые МК | Ассемблер / ABI | Трансиверы и 2.4 ГГц | Платы |
|---|---|---|---|---|
| **ARM Cortex-M4F** (`Thumb-2`) | Nordic **nRF52840** | `clang --target=thumbv7em-none-eabihf` (AAPCS) | Semtech `SX1262` (+ FEM `KCT8103L`) • `SoftDevice S140 BLE` | `ProMicro (Faketec)`, `LilyGO T-Echo`, `Heltec T114`, `Heltec T096`, `Heltec Mesh Pocket` |
| **RISC-V** (`RV32IMAC`) | Espressif **ESP32-C6** | `clang --target=riscv32-unknown-none-elf` (`ilp32`) | Semtech `LR2021` • **Zero-Blob Wi-Fi** (Mask ROM PHY + WMAC DMA) | `Seeed XIAO ESP32-C6 + Core2021-HF` |
| **Xtensa** (`LX7`) | Espressif **ESP32-S3** | `xtensa-esp32s3-elf-gcc` (`call8` Windowed ABI\*) | Semtech `SX1262` (+ FEM `GC1109`/`KCT8103L`) • **Zero-Blob Wi-Fi + BLE 5.0** | `Heltec V4`, `Heltec V3`, `Heltec Wireless Paper`, `LilyGo T3-S3` |

> *\*На Xtensa LX7 все 256-битные умножения поля `Curve25519` / `P-256` и деления написаны строго через 16-битные половинки без опкодов `muluh`/`mulsh`/`quou`/`remu`, гарантируя 100% совместимость как с реальным кремнием ESP32-S3, так и с `qemu-xtensa`.*

---

## ✅ Матрица возможностей (`ommesh-fw`)

Сводная карта того, что реализовано в проекте на текущий момент по всем трём процессорным архитектурам:

| Подсистема / Возможность | ARM Cortex-M4F (`nRF52840`) | RISC-V RV32 (`ESP32-C6`) | Xtensa LX7 (`ESP32-S3`) |
|---|:---:|:---:|:---:|
| **Криптография** (`SHA-256/512`, `HMAC`, `AES-128`, `Ed25519`, `X25519` + кеш, `NIST P-256`) | ✅ | ✅ | ✅ |
| **LoRa-радио** (`CAD`, динамический `CR`, фильтрация без CRC, FEM) | ✅ `SX1262` + FEM | ✅ `LR2021` | ✅ `SX1262` + FEM |
| **Роли узла** (`Repeater`, `Room Server`, `Companion v14` + `MCRS v3`) | ✅ | ✅ | ✅ |
| **CLI и удалённый админ** (`REQ`/`ANON_REQ`, `ro.password`, сохранённый `ACL`, `cli_ext`) | ✅ | ✅ | ✅ |
| **Хост-стек BLE LESC** (`ATT/GATT NUS`, `SMP Passkey` 20 раундов, `P-256`, `RPA/IRK`) | ✅ | ✅ | ✅ |
| **Нативный радиоконтроллер BLE на железе** | ✅ `SoftDevice S140` | ⏳ *(хост готов, LL в работе)* | ✅ **Pure-ASM BLE 5.0** *(0 блобов, TDM с Wi-Fi)* |
| **Бесблобовый Wi-Fi 802.11** (STA/AP, `WPA2-PSK`, `ARP`/`IPv4`/`UDP`/`DHCP`/`DNS`/`TCP`) | ➖ *(нет Wi-Fi в SoC)* | ✅ **Pure-ASM WMAC** *(0 блобов)* | ✅ **Pure-ASM WMAC** *(0 блобов)* |
| **Сетевые службы** (`MQTT` uplink с TCP ARQ, `WebSocket/JWT`, `ESP-NOW` бридж) | ➖ *(нет Wi-Fi в SoC)* | ✅ | ✅ |
| **Синхронизация времени** (`TimeSync` по эфиру + шлюз `TimeServe` + `TimeFetch`) | ✅ `TimeSync` + `TimeServe` | ✅ `TimeSync` + `TimeServe` + `TimeFetch` | ✅ `TimeSync` + `TimeServe` + `TimeFetch` |
| **Потоковая дельта-OTA** (`zlib` + `bsdiff40` flash-to-flash, `Ed25519 MCFW`, `MCIP` + откат) | ✅ USB / BLE / LoRa + установщики | ✅ USB / LoRa / Wi-Fi TCP | ✅ USB / BLE / LoRa / Wi-Fi TCP |
| **Отказоустойчивое хранилище** (`MCRS`/`MCLG`, `MCUI v2`, миграция `LittleFS`, крэш-логи) | ✅ + внешняя `QSPI` (T-Echo) | ✅ | ✅ |
| **Русский UI и экраны** (автосон, `2×` шрифты, экраны `OTA` и `BLE PIN`) | ✅ OLED / TFT / E-Paper | ➖ *(headless плата)* | ✅ OLED / E-Paper |
| **GPS и телеметрия** (когерентный `NMEA`, `GpsGuard`, `CayenneLPP`, `ADC` АКБ, `TSENS/TEMP`) | ✅ | ✅ | ✅ |
| **Энергосбережение** (`WFI`/`waiti`, `Modem-Sleep`, 40 МГц idle, гашение дисплея) | ✅ `WFI` + автосон экрана | ✅ `waiti` + `Modem-Sleep` | ✅ `waiti` + `Deep Modem-Sleep` + автосон |
| **Хост-консоль** (Serial / автосброс в загрузчик) | ✅ USB CDC-ACM (`USBD`) | ✅ USB-Serial/JTAG | ✅ USB-Serial/JTAG / UART0 |
| **Автоматическая верификация в QEMU** (единый набор сюитов на каждую ISA) | ✅ PASS | ✅ PASS | ✅ PASS |

*Обозначения: ✅ — реализовано и протестировано • ⏳ — протокольная часть готова, аппаратный контроллер в разработке • ➖ — аппаратно отсутствует на платформе.*

---

## 🛡️ Bare-Metal криптография, бесблобовый Wi-Fi/BLE и дельта-OTA

<div align="center">
  <img src="docs/images/mascot-crypto-ota.jpg" alt="Bare-Metal Cryptography & Over-The-Air Updates" width="92%" />
</div>

### 🔐 Криптографическое ядро (без единой внешней зависимости)
- **Симметричное шифрование эфира:** `AES-128-ECB` (единый `S-box` на LoRa, BLE и Wi-Fi без дублирования ПЗУ) + усечённый 2-байтный `HMAC-SHA256` (`Encrypt-then-MAC` / `MAC-then-Decrypt`), `SHA-256` и `SHA-512` (FIPS 180-4 / RFC 2104).
- **Идентичность и ключи MeshCore:** `Ed25519` в расширенном формате `orlp/ed25519` (совместимая генерация ключей, подпись и верификация `ADVERT` и `MCFW`-релизов) + конвертация точек Эдвардса в Монтгомери и лестница Монтгомери `X25519` с кешированием общих секретов для личных сообщений (`TXT_MSG`), `ANON_REQ` и `PATH`.
- **Стек Bluetooth LE Secure Connections (`ble/`):** константное по времени скалярное умножение на кривой **NIST P-256** (с отсевом внекривых точек и `DEBUG_PUBLIC_KEY`), функции `AES-CMAC`, `f4`, `f5`, `f6`, `g2`, `ah`, сервис **Nordic UART (ATT/GATT)**, 20-раундовый `SMP Passkey` пейринг, хранилище на 4 бонда с разрешением `RPA` по `IRK` и экспоненциальный локаут.
  - На **nRF52840** работает поверх `SoftDevice S140` (`softdevice_svc.S`).
  - На **ESP32-S3** работает собственный **нативный ассемблерный BLE 5.0 контроллер** (`ble_s3.S`), напрямую управляющий Mask ROM Link Layer с одновременным TDM-сосуществованием Wi-Fi и BLE — без единого бинарного `.a`-блоба Espressif.

### 🌐 Zero-Blob Wi-Fi 802.11, WPA2-PSK, TCP/IP и MQTT (`net/`)
- **100% чистый ассемблер без блобов ESP-IDF:** прямые драйверы `wifi_s3.S` (ESP32-S3) и `wifi_c6.S` (ESP32-C6) к Mask ROM PHY и WMAC DMA + энергосберегающий `Deep Modem-Sleep` с автоматическим восстановлением соединения.
- **Полный сетевой стек:** `802.11` STA/AP, аутентификация и шифрование `WPA2-PSK` (`PBKDF2`/`PRF`/`CCMP`), `ARP`, `IPv4`, `ICMP`, `UDP`, `DHCP`, `DNS`, `TCP` с повторной передачей (`ARQ`).
- **Прикладные службы:** `MQTT` аплинк пакетов и статусов узла (и `MQTT 3.1.1` поверх `WebSocket` RFC 6455 с `Ed25519 JWT`), `ESP-NOW` бридж (`LVSITANOS` + Fletcher-16), синхронизация времени `TimeFetch` и доставка обновлений по `Wi-Fi TCP OTA`.

### 🪂 Потоковая дельта-OTA (`0xF0..0xF6`) и автономные установщики
- Потоковый flash-to-flash декомпрессор **RFC 1950/1951 DEFLATE / zlib** (включая корректную обработку пустых и односимвольных деревьев расстояний `zopfli`) + патчер **`bsdiff40`** + проверка подписи релиза `MCFW` по закреплённым ключам `fw.root` / `fw.owner`.
- **In-place планировщик секторов (`MCIP` / `MCRS-IP1`):** расчёт графа перемещения секторов с обратным планом отката, защитой от потери питания в любой точке записи и 3-загрузочным автоматом пробного запуска (`Trial Boot FSM`).
- **Доставка по всем каналам:** USB/Serial, BLE NUS, **LoRa OTA** и **Wi-Fi TCP OTA**.
- **Два ультракомпактных автономных установщика для nRF52840:**
  - `promicro-installer` — в **~4.6× меньше** лимита загрузочного раздела;
  - `t-echo-installer` (QSPI XIP + NVMC) — в **~5.6× меньше** лимита загрузочного раздела.

### 📡 Полный стек MeshCore + расширения `meshcore-rs`
- **Репитер и Room Server:** маршрутизация `FLOOD` / `DIRECT` / `TRANSPORT_FLOOD` / `TRACE` / `MULTIPART`, детектор петель, лимит 63 хопов, настраиваемый фильтр дубликатов (`seen.size`), общий бюджет эфира `dutycycle` между репитером и комнатой, динамический `CR` по `SNR` (`4/5`..`4/8`), региональные хэштег-коды (`#Europe`, `#Russia` и др.), `Scope 0`, встроенный `Room Server`, `ro.password` + сохранённый `ACL`, защита от перебора пароля.
- **Компаньон (протокол v14 + MCRS v3 `0x70`):** групповые каналы (`GRP_TXT`), личные сообщения с авто-подтверждением (`TXT_MSG` + `ACK`), бинарные датаграммы `PEER_DATA (0x38)`, 32-слотовая таблица ожидаемых `ACK`, `flood.guard`, `rtpath`, пагинация `SUB_ACL_PAGE`, реакции, сохранение состояния UI/GPS в `MCUI v2`.
- **Время, датчики и русский UI:** подписанная синхронизация времени `meshcore-time/1` + шлюз `TimeServe`, отказоустойчивое NOR-хранилище (`MCRS` / `MCLG`, миграция ключей из `LittleFS v1`, коды сбоев `E01..E08`), телеметрия `CayenneLPP` по подписке (`INA219`, `INA226`, `BME280`, `SHT3x/4x`, `DS3231`, внутренняя температура МК `TSENS`/`TEMP`, eFuse/oversampled `ADC` АКБ), когерентный NMEA GPS-парсер с `GpsGuard` и русский страничный интерфейс для `SSD1306` OLED, `ST7735`/`ST7789` IPS TFT и `SSD1680`/`SSD1681`/`SSD1682` E-Paper (с двукратными шрифтами на больших экранах и автовыключением).

---

## 📻 Проверено на живом железе и в реальном эфире

Помимо автоматической верификации в QEMU, прошивка **ommesh-fw** проверена на реальных платах в живой городской сети MeshCore (`868 МГц`):

- **Heltec Mesh Node T096 (nRF52840 + SX1262 + KCT8103L + ST7735 160×80):**
  - Bare-metal USB 2.0 CDC-ACM (`USBD`) с обходом errata nRF52840 и автосбросом в UF2 по `1200-baud touch`;
  - Цветной экран `ST7735` с русскими страницами, кириллицей, эмодзи-иконками, автосном и вольтметром АКБ (`SAADC`);
  - Бесшовный подхват профиля `meshcore-rs` (ключ, каналы, контакты) и двусторонний обмен `GRP_TXT`, `Self-Advert` и `X25519` личными сообщениями (`TXT_MSG` + `ACK`) через `KCT8103L`.
- **LilyGO T-Echo (nRF52840 + SX1262 + QSPI + SSD1681 200×200 E-Paper):** внешняя `QSPI` флеш-память, `SoftDevice S140 BLE`, `SSD1681` e-paper с крупными `2×` шрифтами и ёмкостная подсветка фронтальной кнопки.
- **ESP32-S3 (`Heltec V3/V4`, `Heltec Wireless Paper`):** бесблобовый `Wi-Fi` + `MQTT` uplink с `TCP ARQ` и `Deep Modem-Sleep`, одновременный нативный ассемблерный `BLE 5.0` контроллер (TDM), двухпанельный `SSD1682 250×122` e-paper с `HOLD LUT`, eFuse-калиброванный `SAR ADC` АКБ и внутренний датчик температуры `TSENS`.

---

## 📦 Матрица поддерживаемых плат и прошивок

<div align="center">
  <img src="docs/images/hardware-matrix.jpg" alt="ommesh-fw Supported Hardware Matrix" width="100%" />
</div>

<details>
<summary><b>📊 Развернуть полную таблицу сборок (ориентировочный размер и статус верификации)</b></summary>

<br />

| Образ прошивки | Архитектура / МК | Радиочасть | Экран / Периферия | Беспроводные стеки | Компактнее `meshcore-rs` | Статус верификации |
|---|---|---|---|---|---:|---|
| `promicro-repeater` | ARM / nRF52840 | SX1262 | OLED 128×64 (`SSD1306`) | LoRa + `S140 BLE` | **~2.5×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `promicro-companion` | ARM / nRF52840 | SX1262 | OLED 128×64 (`SSD1306`) | LoRa + `S140 BLE` | **~2.3×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-repeater` | ARM / nRF52840 | SX1262 | E-Paper 200×200 (`SSD1681`) + QSPI + GPS | LoRa + `S140 BLE` | **~3.1×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `t-echo-companion` | ARM / nRF52840 | SX1262 | E-Paper 200×200 (`SSD1681`) + QSPI + GPS | LoRa + `S140 BLE` | **~2.7×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `t114-repeater` | ARM / nRF52840 | SX1262 | TFT 240×135 (`ST7789`) | LoRa + `S140 BLE` | **~2.5×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `t114-companion` | ARM / nRF52840 | SX1262 | TFT 240×135 (`ST7789`) | LoRa + `S140 BLE` | **~2.3×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `t096-companion` | ARM / nRF52840 | SX1262 + `KCT8103L` | TFT 160×80 (`ST7735`) | LoRa + `S140 BLE` | **~2.3×** | **Проверен в живом эфире 868 МГц** + UF2 OK |
| `mesh-pocket-companion` | ARM / nRF52840 | SX1262 | E-Paper 250×122 (`SSD1680`) | LoRa + `S140 BLE` | **~2.3×** | UF2, `CRC16=0`, `MCRS-NRF` OK |
| `xiao-c6-repeater` | RV32 / ESP32-C6 | Semtech `LR2021` | Headless + USB-Serial/JTAG | LoRa + **Zero-Blob Wi-Fi** | **~5.8×** | ESP32-C6 `esptool image_info` valid |
| `xiao-c6-companion` | RV32 / ESP32-C6 | Semtech `LR2021` | Headless + USB-Serial/JTAG | LoRa + **Zero-Blob Wi-Fi** | **~5.1×** | ESP32-C6 `esptool image_info` valid |
| `heltec-v4-repeater` | Xtensa / ESP32-S3 | SX1262 + FEM | OLED 128×64 (`SSD1306`) + USB | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~8.6×** | ESP32-S3 `esptool image_info` valid |
| `heltec-v4-companion` | Xtensa / ESP32-S3 | SX1262 + FEM | OLED 128×64 (`SSD1306`) + USB | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~8.6×** | ESP32-S3 `esptool image_info` valid |
| `heltec-v3-repeater` | Xtensa / ESP32-S3 | SX1262 | OLED 128×64 (`SSD1306`) + UART0 | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~7.0×** | ESP32-S3 `esptool image_info` valid |
| `heltec-v3-companion` | Xtensa / ESP32-S3 | SX1262 | OLED 128×64 (`SSD1306`) + UART0 | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~7.0×** | ESP32-S3 `esptool image_info` valid |
| `heltec-paper-repeater` | Xtensa / ESP32-S3 | SX1262 | E-Paper 250×122 (`SSD1682`) + UART0 | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~7.0×** | ESP32-S3 `esptool image_info` valid |
| `heltec-paper-companion` | Xtensa / ESP32-S3 | SX1262 | E-Paper 250×122 (`SSD1682`) + UART0 | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~7.0×** | ESP32-S3 `esptool image_info` valid |
| `t3s3-repeater` | Xtensa / ESP32-S3 | SX1262 | OLED 128×64 (`SSD1306`) + USB | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~4.8×** | ESP32-S3 `esptool image_info` valid |
| `t3s3-companion` | Xtensa / ESP32-S3 | SX1262 | OLED 128×64 (`SSD1306`) + USB | LoRa + **Zero-Blob Wi-Fi + BLE 5.0** | **~4.6×** | ESP32-S3 `esptool image_info` valid |
| `promicro-installer` | ARM / nRF52840 | NVMC | Автономный OTA-загрузчик | — | **~4.6× меньше лимита** | Валидный образ раздела установщика |
| `t-echo-installer` | ARM / nRF52840 | QSPI + NVMC | Автономный OTA-загрузчик | — | **~5.6× меньше лимита** | Валидный образ раздела установщика |

*Кратность указана по итоговому размеру прошивки `.bin` относительно эталонных сборок `meshcore-rs` (без учёта MMU-выравнивания сегментов DROM/IROM на ESP32-S3 чистый машинный код ещё компактнее — до ~11× на Heltec V4).*

</details>

---

## 🗺️ Архитектура и структура исходников

```mermaid
flowchart TB
    subgraph HW["Поддерживаемые платы (boards/*)"]
        NRF["nRF52840 (ARM Thumb-2)<br/>ProMicro • T-Echo • T114 • T096 • MeshPocket"]
        C6["ESP32-C6 (RISC-V RV32IMAC)<br/>XIAO ESP32-C6"]
        S3["ESP32-S3 (Xtensa LX7)<br/>Heltec V4 • V3 • Paper • LilyGo T3-S3"]
    end

    subgraph HAL["Bare-Metal HAL & Радиодрайверы (arch/*/hal, radio)"]
        PERIPH["USBD CDC-ACM • SPIM EasyDMA • TWIM • SAADC / TSENS<br/>NVMC / QSPI • TRNG • RTC / WDT • OLED / TFT / E-Paper"]
        WIRELESS["Semtech SX1262 (+ FEM) • Semtech LR2021<br/>SoftDevice S140 • Zero-Blob Wi-Fi WMAC • Pure-ASM BLE 5.0"]
    end

    subgraph CORE["Чистое ассемблерное ядро (arch/*/crypto, core, ble, net, ota, proto)"]
        CRYPTO["Криптография<br/>SHA-256/512 • HMAC • AES-128<br/>Ed25519 • X25519 • NIST P-256"]
        MESH["Маршрутизация и роли<br/>Packet Codec • SeenTable • Flood/Direct/Trace<br/>Repeater CLI + ACL • Companion v14 • Room Server"]
        NET["Сеть, BLE и OTA<br/>802.11 + WPA2-PSK + TCP/IP + MQTT Uplink<br/>BLE LESC NUS • Streaming OTA (zlib + bsdiff40 + MCIP)"]
        EXT["Службы, хранилище и UI<br/>MCRS v3 • Regions • TimeSync / TimeServe<br/>NOR Safe Store / MCUI v2 • CayenneLPP • GPS • Русский UI"]
    end

    HW --> HAL --> CORE
```

```text
compat.json               # Сопоставление версий ommesh-fw с коммитами MeshCore и meshcore-rs
include/                  # Единые константы протокола (*_consts.inc) и общие таблицы rodata/*.inc
arch/
  arm/                    # ARM Cortex-M4F (Thumb-2, nRF52840)
  rv32/                   # RISC-V RV32IMAC (ESP32-C6)
  xtensa/                 # Xtensa LX7 (ESP32-S3)
    ├── crypto/           # sha256.S, sha512.S, aes128.S, ed25519.S (Curve25519 + X25519)
    ├── core/             # packet.S, advert.S, radio_math.S, mesh.S, repeater_*.S, companion.S,
    │                     #   cli_ext.S, v119_cli.S, gps_periodic.S, telem_push.S
    ├── ble/              # p256.S, ble_crypto.S (CMAC/f4/f5/f6/g2/ah), att.S (NUS), smp.S (LESC)
    ├── net/              # wifi_mac.S, wpa2_crypto.S, net_ip.S, net_tcp.S, wifi_apps.S,
    │                     #   wifi_runtime.S, mqtt_uplink.S (Zero-Blob 802.11 + TCP/IP + MQTT)
    ├── ota/              # inflate.S (DEFLATE/zlib), release.S (MCFW), inplace.S (MCIP), ota.S
    ├── proto/            # mcrs_ext.S, region_room.S, timesync.S, timeserve.S, bridge_net.S,
    │                     #   storage_fs.S, lpp_sensors.S, gps_nmea.S, ui_engine.S (+ ui/screens/*)
    ├── radio/            # sx1262.S (ARM/Xtensa), lr2021.S (RV32)
    ├── hal/              # startup, clock/RTC/WDT, GPIO/SPI/I2C/displays, USB/UART, flash/QSPI/RNG,
    │                     #   softdevice_svc.S (ARM), wifi_c6.S (RV32), wifi_s3.S & ble_s3.S (Xtensa)
    └── app/              # app_common.S, app_repeater.S, app_companion.S
boards/                   # Конфигурации пинов, линкер-скрипты (.ld) и автономные установщики для поддерживаемых плат
tests/                    # Единые автономные тестовые наборы под QEMU (ARM, RV32, Xtensa)
tools/
  toolchain.py            # Сборщик для 3 архитектур (LLVM clang/lld + xtensa-esp-elf + esptool)
  elf2uf2.py              # Генератор UF2 с MCRS-NRF SHA-256 трейлером и zero-CRC компенсацией (CRC16 == 0)
  verify_all.py           # Полный конвейер проверки чистоты кода, всех QEMU-наборов и сборки всех прошивок
  symbol_index.py         # Быстрая кросс-архитектурная навигация по символам, ссылкам и платам
  package_release.py      # Упаковка релизных артефактов для fw.ommesh.ru
docs/
  FLOWS.md                # Карта плат и сквозные потоки подсистем
  SYMBOL_MAP.md           # Кросс-архитектурная карта символов
  ABI_SPEC.md             # Спецификация регистровых конвенций и структур в памяти для ARM/RV32/Xtensa
  PHASE2_MESHCORE_RS_SPEC.md # Карта соответствия подсистем и багфиксов meshcore-rs
```

---

## 🚀 Сборка и проверка

### 1. Полная сборка всех прошивок + прогон всех QEMU-сюитов
```powershell
python tools/verify_all.py
```
Скрипт проверяет отсутствие любых `.c/.cpp/.h/.rs` файлов в дереве исходников, собирает и исполняет в QEMU (`qemu-arm-static`, `qemu-riscv32-static`, `qemu-xtensa-static`) весь кросс-архитектурный набор тестов (криптография, протокол, BLE, Wi-Fi/TCP/MQTT, OTA, UI и аппаратные моки), а затем собирает и валидирует все прошивки и установщики в `dist/` (актуальное число модулей, проверок и образов выводится в итоговой сводке).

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
Переведите плату в UF2-режим (двойное нажатие `RST` либо автоматический `1200-baud touch` на COM-порту) и скопируйте готовый файл `dist/<board>-<role>.uf2` на появившийся USB-накопитель (`HT-n5262G`, `FTHR840`, `TECHOBOOT` и т.д.). Все пользовательские разделы настроек `meshcore-rs` сохраняются нетронутыми!

---

## 📄 Лицензия и благодарности

Проект распространяется под лицензией **[MIT](LICENSE)**.
Создано на основе протокола [MeshCore](https://github.com/meshcore-dev/MeshCore) и архитектуры [meshcore-rs](https://github.com/cm4ker/meshcore-rs).
