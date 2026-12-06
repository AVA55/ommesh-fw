"""Hardware-in-the-Loop (HIL) Smoke Verification Tool for ommesh-fw Physical Boards.

Verifies the real hardware layers that QEMU cannot emulate:
  - USB CDC-ACM / UART / USB-Serial-JTAG responsiveness (Companion binary & Repeater CLI)
  - Live I2C sensor discovery (`sensor scan`) & readings (`sensors`) + post-scan liveness
    (catches I2C bus hangs, TWIM/OLED bus collisions, watchdog resets)
  - Live 2.4 GHz BLE NUS advertising, connect, GATT RX/TX notification roundtrip,
    and disconnect -> auto-re-advertise -> reconnect cycle via `bleak`

Examples:
  python tools/hil_smoke.py --list
  python tools/hil_smoke.py --list --ble-scan
  python tools/hil_smoke.py --port COM7
  python tools/hil_smoke.py --port COM7 --expect-sensor BME280 --expect-sensor INA219
  python tools/hil_smoke.py --ble MeshCore- --ble-reconnects 2
  python tools/hil_smoke.py --port COM7 --ble MeshCore-MyNode
"""
import argparse
import asyncio
import json
import struct
import sys
import time
from pathlib import Path

try:
    import serial
    import serial.tools.list_ports
except ImportError:
    serial = None

try:
    from bleak import BleakClient, BleakScanner
except ImportError:
    BleakClient = None
    BleakScanner = None

NUS_SVC_UUID = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
NUS_RX_UUID  = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
NUS_TX_UUID  = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"

CMD_APP_START            = 0x01
CMD_GET_BATT_AND_STORAGE = 0x14
CMD_DEVICE_QUERY         = 0x16
RESP_CODE_SELF_INFO      = 0x05
RESP_CODE_BATT_STORAGE   = 0x0C
RESP_CODE_DEVICE_INFO    = 0x0D

# Known MCU / USB-UART VIDs used by our 10 supported boards
KNOWN_VIDS = {
    0x303A,  # Espressif (ESP32-S3 / ESP32-C6 native USB-JTAG)
    0x239A,  # Adafruit (nRF52840 ProMicro / T-Echo / T114)
    0x1915,  # Nordic Semiconductor (nRF52840)
    0x10C4,  # Silicon Labs CP210x (Heltec V3/V4/Paper)
    0x1A86,  # WCH CH340/CH9102
    0x0403,  # FTDI
}


class SmokeResult:
    def __init__(self):
        self.checks = []
        self.failed = 0

    def ok(self, name: str, detail: str = ""):
        self.checks.append({"status": "PASS", "name": name, "detail": detail})
        suffix = f" — {detail}" if detail else ""
        print(f"[PASS] {name}{suffix}")

    def fail(self, name: str, detail: str = ""):
        self.failed += 1
        self.checks.append({"status": "FAIL", "name": name, "detail": detail})
        suffix = f" — {detail}" if detail else ""
        print(f"[FAIL] {name}{suffix}")

    def info(self, msg: str):
        print(f"[INFO] {msg}")


# =============================================================================
# USB Serial Helpers (Companion Binary Framing + Repeater CLI)
# =============================================================================

def usb_send_binary(ser, payload: bytes, timeout: float = 2.0) -> bytes | None:
    """Send '<' + u16_le(len) + payload and read '>' + u16_le(len) + resp."""
    ser.reset_input_buffer()
    hdr = b"<" + struct.pack("<H", len(payload)) + payload
    ser.write(hdr)
    ser.flush()

    deadline = time.monotonic() + timeout
    buf = bytearray()
    while time.monotonic() < deadline:
        chunk = ser.read(ser.in_waiting or 1)
        if chunk:
            buf.extend(chunk)
            # Scan for '>' frame start
            while True:
                idx = buf.find(b">")
                if idx < 0:
                    buf.clear()
                    break
                if idx > 0:
                    del buf[:idx]
                if len(buf) < 3:
                    break
                flen = struct.unpack_from("<H", buf, 1)[0]
                if flen == 0 or flen > 512:
                    del buf[0]
                    continue
                if len(buf) < 3 + flen:
                    break
                return bytes(buf[3 : 3 + flen])
    return None


def usb_send_cli(ser, cmd: str, timeout: float = 2.0, settle: float = 0.30) -> str:
    """Send a Repeater CLI line and collect response lines until quiet."""
    ser.reset_input_buffer()
    ser.write((cmd + "\r\n").encode("utf-8"))
    ser.flush()

    deadline = time.monotonic() + timeout
    last_rx = time.monotonic()
    buf = bytearray()
    while time.monotonic() < deadline:
        waiting = ser.in_waiting
        if waiting:
            buf.extend(ser.read(waiting))
            last_rx = time.monotonic()
        else:
            if buf and (time.monotonic() - last_rx) >= settle:
                break
            time.sleep(0.02)
    return buf.decode("utf-8", errors="replace").strip()


def run_usb_companion_smoke(ser, port: str, res: SmokeResult):
    tag = f"usb:{port}:companion"

    # 1. CMD_DEVICE_QUERY (0x16, app_target_ver=3)
    resp = usb_send_binary(ser, bytes([CMD_DEVICE_QUERY, 0x03]))
    if not resp or resp[0] != RESP_CODE_DEVICE_INFO:
        res.fail(f"{tag}:device_query", f"bad response: {resp!r}")
        return
    fw_ver = resp[1] if len(resp) > 1 else 0
    txt = resp[2:].decode("utf-8", errors="replace").replace("\x00", " ").strip()
    res.ok(f"{tag}:device_query", f"fw_ver={fw_ver} info={txt[:60]!r}")

    # 2. CMD_APP_START (0x01, ver=3, reserved[6], app_name)
    app_start = bytes([CMD_APP_START, 0x03, 0, 0, 0, 0, 0, 0]) + b"hil_smoke"
    resp = usb_send_binary(ser, app_start, timeout=3.0)
    if not resp or resp[0] != RESP_CODE_SELF_INFO:
        got_repr = repr(resp[:8]) if resp else "None (timeout)"
        res.fail(f"{tag}:app_start", f"expected SELF_INFO(5), got {got_repr}")
    else:
        pub_hex = resp[4:10].hex() if len(resp) >= 10 else "?"
        res.ok(f"{tag}:app_start", f"SELF_INFO len={len(resp)} pub={pub_hex}...")

    # 3. CMD_GET_BATT_AND_STORAGE (0x14)
    resp = usb_send_binary(ser, bytes([CMD_GET_BATT_AND_STORAGE]))
    if not resp or resp[0] != RESP_CODE_BATT_STORAGE or len(resp) < 3:
        res.fail(f"{tag}:batt_storage", f"bad response: {resp!r}")
    else:
        batt_mv = struct.unpack_from("<H", resp, 1)[0]
        if batt_mv > 6500:
            res.fail(f"{tag}:batt_storage", f"insane batt_mv={batt_mv}")
        else:
            res.ok(f"{tag}:batt_storage", f"batt={batt_mv} mV (len={len(resp)})")

    # 4. Repeat DEVICE_QUERY to confirm main loop stayed healthy
    resp2 = usb_send_binary(ser, bytes([CMD_DEVICE_QUERY, 0x03]))
    if resp2 and resp2[0] == RESP_CODE_DEVICE_INFO:
        res.ok(f"{tag}:liveness_recheck", "responsive after all queries")
    else:
        res.fail(f"{tag}:liveness_recheck", "no response on follow-up query")


def run_usb_repeater_smoke(
    ser,
    port: str,
    res: SmokeResult,
    expect_sensors: list[str],
    check_wifi: bool,
):
    tag = f"usb:{port}:repeater"

    # 1. Version
    ver = usb_send_cli(ser, "ver")
    if not ver or "Unknown" in ver:
        res.fail(f"{tag}:ver", f"unexpected reply: {ver!r}")
        return
    res.ok(f"{tag}:ver", ver.splitlines()[-1][:80])

    # 2. Name & radio config
    name = usb_send_cli(ser, "get name")
    radio = usb_send_cli(ser, "get radio")
    if name and radio:
        res.ok(f"{tag}:config", f"{name.splitlines()[-1]} | {radio.splitlines()[-1]}")
    else:
        res.fail(f"{tag}:config", f"name={name!r} radio={radio!r}")

    # 3. Clock
    clk = usb_send_cli(ser, "clock")
    if clk:
        res.ok(f"{tag}:clock", clk.splitlines()[-1][:60])
    else:
        res.fail(f"{tag}:clock", "empty reply")

    # 4. I2C sensor scan (timeout generous for full 0x08..0x77 probe)
    t0 = time.monotonic()
    scan = usb_send_cli(ser, "sensor scan", timeout=4.0, settle=0.35)
    dt = time.monotonic() - t0
    if not scan:
        res.fail(f"{tag}:sensor_scan", "timed out / empty reply (possible I2C hang!)")
    elif "stuck" in scan.lower():
        res.fail(f"{tag}:sensor_scan", f"I2C bus reported stuck: {scan!r}")
    else:
        res.ok(f"{tag}:sensor_scan", f"{dt:.2f}s -> {scan.splitlines()[-1][:90]}")
        for exp in expect_sensors:
            if exp.lower() in scan.lower():
                res.ok(f"{tag}:expect_{exp}", "present in sensor scan")
            else:
                res.fail(f"{tag}:expect_{exp}", f"missing from scan: {scan!r}")

    # 5. Live sensor readings
    t0 = time.monotonic()
    rdg = usb_send_cli(ser, "sensors", timeout=4.0, settle=0.35)
    dt = time.monotonic() - t0
    if not rdg or "batt=" not in rdg.lower():
        res.fail(f"{tag}:sensors", f"missing batt=/readings: {rdg!r}")
    else:
        res.ok(f"{tag}:sensors", f"{dt:.2f}s -> {rdg.splitlines()[-1][:90]}")

    # 6. Optional Wi-Fi/MQTT status check
    if check_wifi:
        wf = usb_send_cli(ser, "get wifi")
        mq = usb_send_cli(ser, "get mqtt")
        res.ok(f"{tag}:wifi_mqtt", f"{wf.splitlines()[-1] if wf else '-'} | {mq.splitlines()[-1] if mq else '-'}")

    # 7. Post-I2C liveness re-check (proves sensor I2C didn't wedge OLED/TWIM/WDT!)
    ver2 = usb_send_cli(ser, "ver")
    if ver2 and ver2 == ver:
        res.ok(f"{tag}:post_i2c_liveness", "CLI still responsive & unchanged after I2C poll")
    elif ver2:
        res.ok(f"{tag}:post_i2c_liveness", f"responsive: {ver2.splitlines()[-1][:60]}")
    else:
        res.fail(f"{tag}:post_i2c_liveness", "board stopped responding after sensor poll!")


def probe_usb_port(
    port: str,
    baud: int,
    role: str,
    res: SmokeResult,
    expect_sensors: list[str],
    check_wifi: bool,
):
    if serial is None:
        res.fail(f"usb:{port}", "pyserial not installed (`pip install pyserial`)")
        return
    try:
        # Native nRF52840 USB CDC needs DTR=True for multi-packet TX; UART bridges keep DTR=False
        port_vid = None
        for p in serial.tools.list_ports.comports():
            if p.device.upper() == port.upper():
                port_vid = p.vid
                break
        ser = serial.Serial()
        ser.port = port
        ser.baudrate = baud
        ser.timeout = 0.15
        ser.write_timeout = 1.0
        ser.dtr = port_vid in (0x239A, 0x1915)
        ser.rts = False
        ser.open()
    except Exception as e:
        res.fail(f"usb:{port}:open", str(e))
        return

    try:
        # Flush any buffered boot/log traffic without resetting board
        time.sleep(0.2)
        ser.reset_input_buffer()

        detected = role
        if detected == "auto":
            # Both Companion and Repeater answer CMD_DEVICE_QUERY (for web-flasher);
            # distinguish Companion by checking CMD_GET_BATT_AND_STORAGE (0x14).
            resp_q = usb_send_binary(ser, bytes([CMD_DEVICE_QUERY, 0x03]), timeout=1.0)
            if resp_q and resp_q[0] == RESP_CODE_DEVICE_INFO:
                resp_b = usb_send_binary(ser, bytes([CMD_GET_BATT_AND_STORAGE]), timeout=1.0)
                if resp_b and resp_b[0] == RESP_CODE_BATT_STORAGE:
                    detected = "companion"
            if detected == "auto":
                # Clear any partial CLI line left by the binary probe before sending `ver`
                ser.write(b"\r\n")
                ser.flush()
                time.sleep(0.2)
                ser.reset_input_buffer()
                ver = usb_send_cli(ser, "ver", timeout=1.5)
                if ver and ("ommesh" in ver.lower() or "meshcore" in ver.lower() or ">" in ver):
                    detected = "repeater"
                elif resp_q and resp_q[0] == RESP_CODE_DEVICE_INFO:
                    detected = "companion"
                else:
                    res.fail(f"usb:{port}:autodetect", f"neither Companion binary nor Repeater CLI replied (raw={ver!r})")
                    return

        res.info(f"{port}: detected role={detected}")
        if detected == "companion":
            run_usb_companion_smoke(ser, port, res)
        else:
            run_usb_repeater_smoke(ser, port, res, expect_sensors, check_wifi)
    finally:
        ser.close()


# =============================================================================
# BLE NUS Smoke Tests (via bleak)
# =============================================================================

async def ble_scan_devices(timeout: float = 5.0):
    if BleakScanner is None:
        raise RuntimeError("bleak not installed (`pip install bleak`)")
    found = await BleakScanner.discover(timeout=timeout, return_adv=True)
    matches = []
    for addr, (dev, adv) in found.items():
        name = dev.name or adv.local_name or ""
        uuids = [u.lower() for u in (adv.service_uuids or [])]
        if NUS_SVC_UUID in uuids or "meshcore" in name.lower():
            matches.append((dev, adv, name))
    return matches


async def run_ble_smoke(
    target: str,
    ble_role: str,
    reconnects: int,
    scan_timeout: float,
    res: SmokeResult,
):
    if BleakClient is None or BleakScanner is None:
        res.fail("ble:init", "bleak not installed (`pip install bleak`)")
        return

    tag = f"ble:{target}"
    for attempt in range(1, reconnects + 1):
        # 1. Scan for advertising peripheral (verifies initial adv AND auto-re-adv after disconnect!)
        t0 = time.monotonic()
        matches = await ble_scan_devices(timeout=scan_timeout)
        pick = None
        tl = target.lower()
        for dev, adv, name in matches:
            if tl in name.lower() or tl == dev.address.lower():
                pick = (dev, adv, name)
                break
        if pick is None:
            seen = [f"{n} ({d.address})" for d, _, n in matches]
            res.fail(f"{tag}:scan#{attempt}", f"not found in {scan_timeout:.1f}s; seen={seen}")
            return

        dev, adv, name = pick
        res.ok(
            f"{tag}:scan#{attempt}",
            f"found {name!r} ({dev.address}, RSSI={adv.rssi} dBm, {time.monotonic()-t0:.1f}s)",
        )

        # 2. Connect & run NUS RX/TX roundtrip
        rx_q: asyncio.Queue[bytes] = asyncio.Queue()

        def on_notify(_sender, data: bytearray):
            rx_q.put_nowait(bytes(data))

        try:
            async with BleakClient(dev, timeout=12.0) as client:
                if not client.is_connected:
                    res.fail(f"{tag}:connect#{attempt}", "client not connected")
                    return
                await client.start_notify(NUS_TX_UUID, on_notify)

                # Auto-detect companion vs repeater over NUS
                use_role = ble_role
                if use_role == "auto":
                    # Try Companion CMD_DEVICE_QUERY first
                    await client.write_gatt_char(NUS_RX_UUID, bytes([CMD_DEVICE_QUERY, 0x03]), response=True)
                    try:
                        pkt = await asyncio.wait_for(rx_q.get(), timeout=2.5)
                        if pkt and pkt[0] == RESP_CODE_DEVICE_INFO:
                            use_role = "companion"
                            res.ok(f"{tag}:nus_device_query#{attempt}", f"RESP_DEVICE_INFO len={len(pkt)}")
                        else:
                            use_role = "repeater"
                    except asyncio.TimeoutError:
                        use_role = "repeater"

                if use_role == "companion":
                    if ble_role == "companion":
                        await client.write_gatt_char(NUS_RX_UUID, bytes([CMD_DEVICE_QUERY, 0x03]), response=True)
                        pkt = await asyncio.wait_for(rx_q.get(), timeout=3.0)
                        if pkt and pkt[0] == RESP_CODE_DEVICE_INFO:
                            res.ok(f"{tag}:nus_device_query#{attempt}", f"RESP_DEVICE_INFO len={len(pkt)}")
                        else:
                            res.fail(f"{tag}:nus_device_query#{attempt}", f"unexpected: {pkt!r}")
                    # Also query battery over BLE
                    await client.write_gatt_char(NUS_RX_UUID, bytes([CMD_GET_BATT_AND_STORAGE]), response=True)
                    pkt = await asyncio.wait_for(rx_q.get(), timeout=3.0)
                    if pkt and pkt[0] == RESP_CODE_BATT_STORAGE and len(pkt) >= 3:
                        batt = struct.unpack_from("<H", pkt, 1)[0]
                        res.ok(f"{tag}:nus_batt#{attempt}", f"batt={batt} mV")
                    else:
                        res.fail(f"{tag}:nus_batt#{attempt}", f"unexpected: {pkt!r}")
                else:
                    # Repeater CLI over BLE NUS
                    for cli_cmd in ("ver", "sensor scan", "sensors"):
                        while not rx_q.empty():
                            rx_q.get_nowait()
                        await client.write_gatt_char(NUS_RX_UUID, (cli_cmd + "\r\n").encode(), response=True)
                        chunks = bytearray()
                        deadline = time.monotonic() + 3.5
                        while time.monotonic() < deadline:
                            rem = deadline - time.monotonic()
                            try:
                                c = await asyncio.wait_for(rx_q.get(), timeout=min(0.6, max(0.05, rem)))
                                chunks.extend(c)
                            except asyncio.TimeoutError:
                                if chunks:
                                    break
                        txt = chunks.decode("utf-8", errors="replace").strip()
                        if txt:
                            res.ok(f"{tag}:nus_{cli_cmd.replace(' ', '_')}#{attempt}", txt.splitlines()[-1][:80])
                        else:
                            res.fail(f"{tag}:nus_{cli_cmd.replace(' ', '_')}#{attempt}", "no BLE notification reply")

                await client.stop_notify(NUS_TX_UUID)
        except Exception as e:
            res.fail(f"{tag}:session#{attempt}", str(e))
            return

        if attempt < reconnects:
            # Give peripheral time to process disconnect & restart advertising
            await asyncio.sleep(1.5)


def list_hardware(do_ble_scan: bool, scan_timeout: float):
    print("=== USB Serial Ports ===")
    if serial is None:
        print("  (pyserial not installed)")
    else:
        ports = list(serial.tools.list_ports.comports())
        if not ports:
            print("  (none detected)")
        for p in ports:
            vid = f"0x{p.vid:04X}" if p.vid is not None else "----"
            pid = f"0x{p.pid:04X}" if p.pid is not None else "----"
            mark = "*" if p.vid in KNOWN_VIDS else " "
            print(f" {mark} {p.device:<8} VID:PID={vid}:{pid}  {p.description}")

    if do_ble_scan:
        print(f"\n=== BLE MeshCore/NUS Scan ({scan_timeout:.1f}s) ===")
        try:
            matches = asyncio.run(ble_scan_devices(timeout=scan_timeout))
            if not matches:
                print("  (no MeshCore/NUS peripherals found)")
            for dev, adv, name in matches:
                print(f"  {dev.address:<20} RSSI={adv.rssi:>4} dBm  name={name!r}")
        except Exception as e:
            print(f"  BLE scan failed: {e}")


def main():
    ap = argparse.ArgumentParser(description="ommesh-fw Hardware-in-the-Loop (HIL) USB + BLE smoke test")
    ap.add_argument("--list", action="store_true", help="List available USB COM ports (and BLE with --ble-scan)")
    ap.add_argument("--ble-scan", action="store_true", help="Include BLE scan when using --list")
    ap.add_argument("--port", action="append", default=[], help="Serial port (e.g. COM7, or 'auto' for all known board ports)")
    ap.add_argument("--baud", type=int, default=115200, help="Serial baud rate (default 115200)")
    ap.add_argument("--role", choices=("auto", "companion", "repeater"), default="auto", help="Expected USB board role")
    ap.add_argument("--expect-sensor", action="append", default=[], help="Assert sensor name appears in `sensor scan` (repeatable)")
    ap.add_argument("--check-wifi", action="store_true", help="Query `get wifi` and `get mqtt` on Repeater USB boards")
    ap.add_argument("--ble", action="append", default=[], help="BLE device name substring or address to test over NUS (repeatable)")
    ap.add_argument("--ble-role", choices=("auto", "companion", "repeater"), default="auto", help="Expected BLE board role")
    ap.add_argument("--ble-reconnects", type=int, default=2, help="Number of BLE connect->query->disconnect cycles (default 2)")
    ap.add_argument("--scan-timeout", type=float, default=6.0, help="BLE scan timeout in seconds (default 6.0)")
    ap.add_argument("--json-out", type=Path, help="Optional path to save structured JSON HIL report")
    args = ap.parse_args()

    if args.list or (not args.port and not args.ble):
        list_hardware(do_ble_scan=args.ble_scan, scan_timeout=args.scan_timeout)
        if not args.port and not args.ble:
            print("\nTip: run `python tools/hil_smoke.py --port COMx` and/or `--ble MeshCore-` to execute smoke checks.")
        return

    res = SmokeResult()

    # Resolve ports
    ports_to_test = []
    for p in args.port:
        if p.lower() == "auto":
            if serial is None:
                res.fail("usb:auto", "pyserial not installed")
            else:
                auto_ports = [c.device for c in serial.tools.list_ports.comports() if c.vid in KNOWN_VIDS]
                if not auto_ports:
                    res.fail("usb:auto", "no known board USB serial ports found")
                ports_to_test.extend(auto_ports)
        else:
            ports_to_test.append(p)

    for port in ports_to_test:
        probe_usb_port(port, args.baud, args.role, res, args.expect_sensor, args.check_wifi)

    for ble_target in args.ble:
        asyncio.run(run_ble_smoke(ble_target, args.ble_role, args.ble_reconnects, args.scan_timeout, res))

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(
            json.dumps({"failed": res.failed, "checks": res.checks}, indent=2),
            encoding="utf-8",
        )

    total = len(res.checks)
    passed = total - res.failed
    print(f"\n=== HIL SMOKE SUMMARY: {passed}/{total} PASS, {res.failed} FAIL ===")
    sys.exit(1 if res.failed else 0)


if __name__ == "__main__":
    main()
