# Companion sound & light alerts (MCRS `0x70 06 / 07 / 08`)

This opt-in accessory feature changes no LoRa packet or standard companion
opcode. All **10 companion boards** across **ARM (`nRF52840`)**, **Xtensa
(`ESP32-S3`)**, and **RISC-V (`ESP32-C6`)** advertise exact hardware
capabilities in `MCRS INFO`. Repeaters and older clients continue to use
their existing behavior unchanged.

Illustrated wiring guides for every board are located in
[`docs/alerts/README.md`](alerts/README.md).

## Board pinout & capability matrix

| Board | ISA / MCU | Piezo A (`SINGLE`/`BRIDGE`) | Piezo B (`BRIDGE`) | External LED (+3.3 kΩ) | Onboard LED | `outputs` mask | `INFO` bits |
|---|---|---|---|---|---|---:|---|
| `t096` | ARM / nRF52840 | `P3-3 / D31` (`P0.31`) | `P3-4 / D29` (`P0.29`) | `P3-7 / D45` (`P1.13`)\* | `P0.28` | `0x0F` | `18, 19, 20, 21, 24` |
| `t114` | ARM / nRF52840 | `P2-10 / D31` (`P0.31`) | `P2-11 / D29` (`P0.29`) | `P2-12 / D30` (`P0.30`) | `P1.03` | `0x0F` | `18, 19, 20, 21, 24` |
| `promicro` | ARM / nRF52840 | `Pin 12 / 106` (`P1.06`) | `Pin 8 / 024` (`P0.24`) | `Pad 107` (`P1.07`) | `P0.15` | `0x0F` | `18, 19, 20, 21, 24` |
| `t-echo` | ARM / nRF52840 | `CN1-9` (`P0.06`) | `CN1-7` (`P1.07`) | `CN1-6` (`P1.06`) | `P0.15` | `0x0F` | `18, 19, 20, 21, 24` |
| `mesh-pocket` | ARM / nRF52840 | `P1-5` (`P0.07`) | `P1-6` (`P0.06`) | *(none)* | `P0.13` | `0x07` | `18, 20, 21, 24` |
| `heltec-v3` | Xtensa / ESP32-S3 | `J3-15` (`GPIO4`) | `J3-17` (`GPIO6`) | `J3-18` (`GPIO7`) | `GPIO35` | `0x0F` | `18, 19, 20, 21, 24` |
| `heltec-v4` | Xtensa / ESP32-S3 | `J3-15` (`GPIO4`) | `J3-17` (`GPIO6`) | `J2-13` (`GPIO47`) | `GPIO35` | `0x0F` | `18, 19, 20, 21, 24` |
| `t3s3` | Xtensa / ESP32-S3 | `JP2-12` (`GPIO15`) | `JP2-13` (`GPIO16`) | `JP2-7` (`GPIO47`) | `GPIO37` | `0x0F` | `18, 19, 20, 21, 24` |
| `xiao-c6` | RV32 / ESP32-C6 | `D6` (`GPIO16`) | `D7` (`GPIO17`) | `D4` (`GPIO22`)\*\* | `GPIO15` | `0x0F` | `18, 19, 20, 21, 24` |
| `heltec-paper` | Xtensa / ESP32-S3 | *(none)* | *(none)* | *(none)* | `GPIO18` | `0x01` | `18` |

\* On `t096`, use `D45 (P1.13)` only when optional U8 SPI flash is not fitted.  
\*\* On `xiao-c6`, omit the external LED on `D4 (GPIO22)` if external I2C sensors are wired to `D4/D5`.

## Hardware PWM & electrical details

* **Passive piezo only**: use a passive ceramic/brass piezo transducer suitable
  for direct GPIO drive (never an active buzzer or low-impedance speaker).
  For single-ended operation connect Piezo A and GND; for differential bridge
  operation connect the transducer across Piezo A and Piezo B without grounding
  either pin.
* **External LED**: active-high output with a series resistor (3.3 kΩ starting
  value), placed in high-impedance (input disconnected) state when idle.
* **Tiny rhythm**: ~3,000 Hz (55 ms) → 45 ms gap → ~3,367 Hz (75 ms).
  External LED emits two 500 ms pulses separated by a 500 ms gap.
* **Hardware drivers (`src/hal/alert_pwm.c`)**:
  * **nRF52840 (ARM)**: `PWM1` (2 kHz & Tiny EasyDMA) + `PWM2` (2×500 ms ext LED EasyDMA) run independently of RF TX.
  * **ESP32-S3 (Xtensa)** & **ESP32-C6 (RV32)**: bare-metal `LEDC` hardware PWM clocked from 40 MHz `XTAL_CLK` (`DUTY_RES=8`, `OUT_INV_SEL` hardware inversion on Piezo B for zero-skew differential bridge) + non-blocking millisecond state machine for Tiny and external LED double-flash.

## MCRS commands

`INFO` bits 18 (profile), 19 (opt-in external LED), 20 (Tiny pattern 0), 21
(BLE focus), and 24 (offline reminder) announce supported capabilities per board.
Bits 22 and 23 are not advertised. There is no reliable mailbox, read-ack
feature, or change to standard message pull frames.

* `70 06 <schema> <op>` reads (`op 0`) or stops (`op 3`). `SET (1)` and local
  preview (`2`) append seven bytes: LED (`0` off, `1` stock, `2` external LED),
  buzzer mode (`0` off, `1` single-ended, `2` bridge), pattern (`0` Tiny, `1`
  two, `2` three pulses), quiet-from and quiet-to minutes since local midnight
  (each little-endian `u16`; `ffff`/`ffff` disables quiet hours). Schema 1
  cannot address the external LED; schema 2 can.
  Reply: `70 06 <schema> <op> <outputs> <durable> <seven-profile-bytes>`.
  `outputs` bits `0/1/2/3` are `stock LED / single / bridge / external LED`.
  Requests selecting an unsupported output (e.g., piezo on `heltec-paper`, or
  external LED on `mesh-pocket`) are rejected cleanly with `ERR_UNSUPPORTED`.
* `70 07 01` (BLE only) clears private chat focus. Appending a full 32-byte
  peer key sets or refreshes a 12-second focus lease. Reply `70 07 01`.
  Focus suppresses only sound for that private chat, not LED or other senders.
  Disconnect clears focus.
* `70 08 01 00` reads the offline reminder interval; `70 08 01 01 <minutes LE16>`
  writes it. Reply: `70 08 01 <op> <minutes LE16> <durable>`.
  `0` disables repeat; `1–1440` minutes set the interval (default `15`).
  Repeat uses the configured buzzer sound without flashing when no BLE link is
  active and an eligible message remains in the RAM inbox (respecting quiet hours).

Native preference pairs use additive tagged rows and confirmed readback across
all 3 ISAs; an occupied unrecognized or invalid sector prevents alert writes and
reports the setting as volatile (`durable=0`).
