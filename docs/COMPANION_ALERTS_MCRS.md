# T096 companion alert proposal

This opt-in accessory feature changes no LoRa packet or standard companion
opcode. Only ARM Heltec T096 companion images advertise it. Other boards,
repeaters and older clients continue to use their existing behavior.

* Piezo A: D31/P0.31; piezo B: D29/P0.29, T096 only. Use a passive
  transducer suitable for this GPIO load. For single-ended operation use
  A and ground. For bridge operation put the transducer across A/B;
  neither pin may be grounded. D45/P1.13 is a separate active-high LED
  output with an appropriate series resistor, high impedance when idle.
  Use D45 only if the optional U8 SPI flash is not fitted and D45 is unused.
* Tiny uses approximately 3,000 Hz and 3,367 Hz with a 55/45/75 ms
  note/gap/note rhythm. The two D45
  flashes and the gap are each 500 ms. PWM1 and PWM2 run independently,
  so RF TX does not stretch either D45 pulse or skip the second Tiny
  note. The upstream receive-ACK scheduler and timing stay unchanged.

## MCRS commands

INFO bits 18 (profile), 19 (opt-in fixed D45), 20 (Tiny pattern 0), 21
(BLE focus), and 24 (offline reminder) announce these commands.
Bits 22 and 23 are not advertised. There is no reliable mailbox,
read-ack feature, or change to the standard message pull frames.

`70 06 <schema> <op>` reads (op 0) or stops (op 3). SET (1) and local
preview (2) append seven bytes: LED (0 off, 1 stock, 2 D45), buzzer mode
(0 off, 1 single-ended, 2 bridge), pattern (0 Tiny, 1 two, 2 three pulses),
quiet-from and quiet-to minutes since local midnight (each little-endian
u16; ffff/ffff disables quiet hours). Schema 1 cannot address D45; schema 2
can. Reply: `70 06 <schema> <op> <outputs> <durable> <seven-profile-bytes>`.
Outputs bits 0/1/2/3 are stock LED/single/bridge/D45. A v1 editor reading
D45 sees off; saving that projection does not implicitly discard D45.
A successful SET can still be volatile until a GET confirms durability.

`70 07 01` (BLE only) clears private chat focus. Appending a full 32-byte
peer key sets or refreshes a 12-second focus lease. Reply `70 07 01`.
Focus and preview never write flash. Focus suppresses only sound for
that private chat, not its LED or other senders. Disconnect clears focus.
Normal channel chatter, reactions, ACK and packet retries do not trigger
the alert. Only admitted private text or exact group mentions do. Quiet
hours suppress automatic sound; an explicit local preview is allowed.

`70 08 01 00` reads the reminder interval; `70 08 01 01 <minutes LE16>`
writes it. Reply: `70 08 01 <op> <minutes LE16> <durable>`.
0 turns repeat off; 1–1440 minutes set the interval (default 15).
Repeat uses the selected buzzer sound without flashing. It requires a
configured buzzer, no active BLE link, and an eligible notification still
in the standard device inbox. Quiet hours are respected. Connecting pauses
reminders without removing messages; upon disconnect the interval starts
again if a qualifying message remains. Successful standard BLE pull
notification submission removes just that entry; backpressure retains it.
A blocked pull retries for up to 500 ms while the same central is connected;
a subsequent sync request or reconnect can fetch an entry still queued.
USB pulls also remove their transferred entries. An entry evicted by the
existing queue policy can no longer trigger reminders. This is not a
confirmation that Android committed or read a message, and the RAM inbox
does not survive reboot. No message is written to flash by this feature.

Native T096 preference pairs use additive tagged rows and confirmed
readback; an occupied unrecognized or invalid sector prevents alert writes.
Existing unsupported/foreign layouts report the setting as volatile. All
other storage and OTA paths use the stock firmware's unchanged HAL.
