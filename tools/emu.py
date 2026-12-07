"""Interactive Pure-ASM Firmware Emulator & Virtual LoRa Mesh Runner.

Runs the ACTUAL pure-assembly firmware modules (crypto/, core/, proto/, ota/,
ble/, hal/i2c_sensors.S) under QEMU user-mode across all 3 CPU ISAs:
  - arm    (qemu-arm-static / ARM Cortex-M4 Thumb-2)
  - rv32   (qemu-riscv32-static / RISC-V RV32IMAC)
  - xtensa (qemu-xtensa-static -cpu dc232b / Xtensa LX7)

Modes:
  1. Single-node Repeater interactive CLI (stdio or --tcp <port>):
       python tools/emu.py --arch arm --role repeater
  2. Single-node Companion TCP binary bridge ('<'/'>' framing):
       python tools/emu.py --arch arm --role companion --tcp 5555
  3. Multi-node Virtual LoRa Mesh (even mixing ARM + RV32 + Xtensa!):
       python tools/emu.py --mesh --mesh-demo
       python tools/emu.py --mesh --tcp-base 5550 --topology chain
"""
import argparse
import hashlib
import queue
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import toolchain  # noqa: E402

# Host <-> QEMU emulator mux protocol constants (must match tests/emu_hal.h)
EMU_MAGIC        = 0xA5
EMU_MSG_SER_IN   = 0x01
EMU_MSG_RADIO_RX = 0x02
EMU_MSG_TICK     = 0x03
EMU_MSG_CONFIG   = 0x04
EMU_MSG_QUIT     = 0x05

EMU_MSG_SER_OUT  = 0x81
EMU_MSG_RADIO_TX = 0x82
EMU_MSG_READY    = 0x83
EMU_MSG_LOG      = 0x84
EMU_MSG_PONG     = 0x85

ARCH_ID_MAP = {1: "arm", 2: "rv32", 3: "xtensa"}
ROLE_ID_MAP = {1: "companion", 2: "repeater"}

# Packet header type names for airlink logging
PKT_TYPE_NAMES = {
    0x00: "REQ", 0x01: "RESPONSE", 0x02: "TXT_MSG", 0x03: "ACK",
    0x04: "ADVERT", 0x05: "GRP_TXT", 0x06: "GRP_DATA", 0x07: "ANON_REQ",
    0x08: "PATH", 0x09: "TRACE", 0x0A: "MULTIPART", 0x0B: "CONTROL",
    0x0F: "RAW_CUSTOM",
}
ROUTE_NAMES = {0: "T_FLOOD", 1: "FLOOD", 2: "DIRECT", 3: "T_DIRECT"}


def _emu_sources(arch: str, role: str) -> list[str]:
    def rel(sub: str):
        return [str(p.relative_to(ROOT).as_posix()) for p in toolchain.list_arch_sources(arch, sub)]

    crypto = rel("crypto")
    core = rel("core")
    ota = rel("ota")
    ble = rel("ble")
    proto_all = rel("proto")
    proto_no_ui = [p for p in proto_all if not Path(p).name.startswith(("sensors_gps_ui", "ui_"))]

    rt_c = [str(p.relative_to(ROOT).as_posix()) for p in sorted((ROOT / "src" / "runtime").glob("*.c"))] if (ROOT / "src" / "runtime").exists() else []
    common = [
        *crypto,
        *core,
        *proto_no_ui,
        *ota,
        *ble,
        *rt_c,
        f"tests/emu_crt0_{arch}.S",
        "tests/test_runtime.c",
        "tests/emu_hal.c",
    ]
    if role == "repeater":
        common.append(str(toolchain.resolve_module_source(arch, "hal", "i2c_sensors").relative_to(ROOT).as_posix()))
        common.append("tests/emu_repeater.c")
    elif role == "companion":
        common.append("tests/emu_companion.c")
    else:
        raise ValueError(f"Unknown role: {role}")
    return common


def build_emu_elf(arch: str, role: str) -> Path:
    """Build (or retrieve cached) QEMU emulator ELF for (arch, role)."""
    out_elf = ROOT / "build" / "emu" / f"emu_{role}_{arch}" / f"emu_{role}_{arch}.elf"
    srcs = _emu_sources(arch, role)
    toolchain.build_qemu_elf(arch, srcs, out_elf)
    return out_elf


def estimate_lora_airtime_ms(pkt_len: int, bw_hz: int, sf: int, cr: int, preamble: int = 16) -> float:
    """Approximate Semtech LoRa packet airtime in milliseconds."""
    if bw_hz <= 0 or sf < 5 or sf > 12:
        return 50.0
    t_sym = (1 << sf) / float(bw_hz) * 1000.0
    t_pre = (preamble + 4.25) * t_sym
    de = 1 if (sf >= 11 and bw_hz <= 125000) else 0
    num = max(8 * pkt_len - 4 * sf + 28 + 16, 0)
    den = 4 * (sf - 2 * de)
    n_pay = 8 + max(int((num + den - 1) // den) * max(cr, 5), 0)
    return t_pre + n_pay * t_sym


class EmuNode:
    """Managed live QEMU process running pure-ASM MeshCore firmware."""

    def __init__(
        self,
        arch: str,
        role: str,
        name: str | None = None,
        seed: bytes | None = None,
        board_id: int = 0,
        batt_mv: int = 3920,
        verbose: bool = False,
        elf_path: Path | None = None,
    ):
        self.arch = arch
        self.role = role
        self.name = name or f"{role[:4]}-{arch}"
        self.seed = seed if seed is not None else hashlib.sha256(f"{arch}:{role}:{self.name}".encode()).digest()
        self.board_id = board_id
        self.batt_mv = batt_mv
        self.verbose = verbose
        self.elf_path = elf_path or build_emu_elf(arch, role)

        self.pub_key = b""
        self.reported_board = 0
        self.proc: subprocess.Popen | None = None
        self._rx_thread: threading.Thread | None = None
        self._err_thread: threading.Thread | None = None
        self._write_lock = threading.Lock()
        self._closed = False

        # Queues & callbacks
        self._ready_q: queue.Queue[dict] = queue.Queue()
        self._pong_q: queue.Queue[tuple[int, int]] = queue.Queue()
        self._serial_buf = bytearray()
        self._serial_cond = threading.Condition()
        self.on_radio_tx = None      # callback(node, radio_tx_dict)
        self.on_serial_out = None    # callback(node, raw_bytes)

        self._rx_frames_buf = bytearray()  # companion '>' frame parser buffer
        self._push_queue: queue.Queue[bytes] = queue.Queue()
        self._resp_queue: queue.Queue[bytes] = queue.Queue()

    def start(self, timeout: float = 15.0) -> dict:
        cmd = toolchain.qemu_cmd(self.arch, self.elf_path)
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            bufsize=0,
        )
        self._rx_thread = threading.Thread(target=self._reader_loop, daemon=True)
        self._rx_thread.start()
        self._err_thread = threading.Thread(target=self._stderr_loop, daemon=True)
        self._err_thread.start()

        # Wait for initial boot READY
        boot_info = self._ready_q.get(timeout=timeout)
        # Apply requested config (name, seed, board_id, batt_mv)
        name_b = self.name.encode("utf-8")[:31]
        cfg = (
            struct.pack("<BHB", self.board_id, self.batt_mv, len(self.seed))
            + self.seed
            + struct.pack("<B", len(name_b))
            + name_b
        )
        self._send_bus(EMU_MSG_CONFIG, cfg)
        info = self._ready_q.get(timeout=timeout)
        self.pub_key = info["pub_key"]
        self.reported_board = info["board_id"]
        return info

    def stop(self):
        if self._closed:
            return
        self._closed = True
        try:
            if self.proc and self.proc.poll() is None:
                self._send_bus(EMU_MSG_QUIT, b"")
                try:
                    self.proc.wait(timeout=1.0)
                except subprocess.TimeoutExpired:
                    self.proc.kill()
                    self.proc.wait(timeout=1.0)
        except Exception:
            if self.proc:
                try:
                    self.proc.kill()
                except Exception:
                    pass

    def __enter__(self):
        self.start()
        return self

    def __exit__(self, *_exc):
        self.stop()

    def _send_bus(self, msg_type: int, payload: bytes):
        if not self.proc or not self.proc.stdin:
            return
        frame = struct.pack("<BBH", EMU_MAGIC, msg_type, len(payload)) + payload
        with self._write_lock:
            try:
                self.proc.stdin.write(frame)
                self.proc.stdin.flush()
            except OSError:
                pass

    def _read_exact(self, n: int) -> bytes | None:
        assert self.proc and self.proc.stdout
        out = bytearray()
        while len(out) < n:
            chunk = self.proc.stdout.read(n - len(out))
            if not chunk:
                return None
            out.extend(chunk)
        return bytes(out)

    def _stderr_loop(self):
        assert self.proc and self.proc.stderr
        for line in iter(self.proc.stderr.readline, b""):
            if self.verbose:
                txt = line.decode("utf-8", errors="replace").rstrip()
                if txt:
                    print(f"[{self.name}/stderr] {txt}", file=sys.stderr)

    def _reader_loop(self):
        while not self._closed:
            b = self._read_exact(1)
            if not b:
                break
            if b[0] != EMU_MAGIC:
                continue
            hdr = self._read_exact(3)
            if not hdr:
                break
            mtype = hdr[0]
            plen = struct.unpack_from("<H", hdr, 1)[0]
            payload = self._read_exact(plen) if plen else b""
            if payload is None:
                break

            if mtype == EMU_MSG_READY and len(payload) >= 36:
                nlen = payload[35]
                info = {
                    "pub_key": payload[:32],
                    "role": ROLE_ID_MAP.get(payload[32], str(payload[32])),
                    "board_id": payload[33],
                    "arch": ARCH_ID_MAP.get(payload[34], str(payload[34])),
                    "name": payload[36 : 36 + nlen].decode("utf-8", errors="replace"),
                }
                self._ready_q.put(info)
            elif mtype == EMU_MSG_SER_OUT:
                with self._serial_cond:
                    self._serial_buf.extend(payload)
                    self._serial_cond.notify_all()
                if self.on_serial_out:
                    self.on_serial_out(self, payload)
                self._feed_bin_frames(payload)
            elif mtype == EMU_MSG_RADIO_TX and len(payload) >= 12:
                freq_hz, bw_hz, sf, cr, tx_pwr, pkt_len = struct.unpack_from("<IIBBbB", payload, 0)
                raw = payload[12 : 12 + pkt_len]
                tx = {
                    "freq_hz": freq_hz,
                    "bw_hz": bw_hz,
                    "sf": sf,
                    "cr": cr,
                    "tx_power": tx_pwr,
                    "raw": raw,
                }
                if self.on_radio_tx:
                    self.on_radio_tx(self, tx)
            elif mtype == EMU_MSG_PONG and len(payload) >= 8:
                now_ms, rtc_sec = struct.unpack_from("<II", payload, 0)
                self._pong_q.put((now_ms, rtc_sec))
            elif mtype == EMU_MSG_LOG and self.verbose:
                print(f"[{self.name}/log] {payload.decode('utf-8', errors='replace')}", file=sys.stderr)

    def _feed_bin_frames(self, data: bytes):
        self._rx_frames_buf.extend(data)
        buf = self._rx_frames_buf
        while True:
            idx = buf.find(b">")
            if idx < 0:
                if len(buf) > 1024:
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
            body = bytes(buf[3 : 3 + flen])
            del buf[: 3 + flen]
            if body and body[0] >= 0x80:
                self._push_queue.put(body)
            else:
                self._resp_queue.put(body)

    # ---------- High-level Serial & Radio API ----------

    def send_serial_raw(self, data: bytes):
        self._send_bus(EMU_MSG_SER_IN, data)

    def read_serial_raw(self, timeout: float = 0.5) -> bytes:
        deadline = time.monotonic() + timeout
        with self._serial_cond:
            while not self._serial_buf:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    return b""
                self._serial_cond.wait(rem)
            out = bytes(self._serial_buf)
            self._serial_buf.clear()
            return out

    def drain_serial(self):
        with self._serial_cond:
            self._serial_buf.clear()
        self._rx_frames_buf.clear()
        while not self._resp_queue.empty():
            self._resp_queue.get_nowait()

    def drain_pushes(self) -> list[bytes]:
        out = []
        while not self._push_queue.empty():
            out.append(self._push_queue.get_nowait())
        return out

    def send_binary_cmd(self, payload: bytes, timeout: float = 2.0) -> bytes | None:
        """Send '<' + u16_le + payload and return next non-push '>' response body."""
        while not self._resp_queue.empty():
            self._resp_queue.get_nowait()
        frame = b"<" + struct.pack("<H", len(payload)) + payload
        self.send_serial_raw(frame)
        try:
            return self._resp_queue.get(timeout=timeout)
        except queue.Empty:
            return None

    def wait_push(self, predicate=None, timeout: float = 3.0) -> bytes | None:
        """Wait for an unsolicited push frame (>= 0x80) matching predicate."""
        deadline = time.monotonic() + timeout
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                return None
            try:
                pkt = self._push_queue.get(timeout=rem)
            except queue.Empty:
                return None
            if predicate is None or predicate(pkt):
                return pkt

    def send_cli(self, cmd: str, timeout: float = 2.0, settle: float = 0.08) -> str:
        """Send a Repeater CLI line and collect text output until quiet."""
        self.drain_serial()
        self.send_serial_raw((cmd + "\r\n").encode("utf-8"))
        out = bytearray()
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            wait_t = settle if out else min(0.3, max(0.01, deadline - time.monotonic()))
            chunk = self.read_serial_raw(timeout=wait_t)
            if chunk:
                out.extend(chunk)
            elif out:
                break
        return out.decode("utf-8", errors="replace").strip()

    def inject_radio_rx(self, raw_pkt: bytes, rssi_dbm: int = -72, snr_db: float = 8.5):
        snr_x4 = max(-128, min(127, int(round(snr_db * 4.0))))
        rssi_c = max(-128, min(0, int(rssi_dbm)))
        msg = struct.pack("<bbB", rssi_c, snr_x4, len(raw_pkt)) + raw_pkt
        self._send_bus(EMU_MSG_RADIO_RX, msg)

    def tick(self, now_ms: int, rtc_sec: int, wait_pong: bool = True):
        self._send_bus(EMU_MSG_TICK, struct.pack("<II", now_ms & 0xFFFFFFFF, rtc_sec & 0xFFFFFFFF))
        if wait_pong:
            try:
                return self._pong_q.get(timeout=2.0)
            except queue.Empty:
                return None
        return None


class VirtualLoRaBus:
    """Simulated RF Airlink connecting 2+ QEMU EmuNode instances.

    Supports full-mesh or custom adjacency topology (e.g. chain A <-> R <-> B),
    verifies LoRa modulation compatibility (freq/BW/SF/CR), estimates airtime,
    simulates per-link RSSI/SNR, and records a full packet trace.
    """

    def __init__(self, topology: str = "full", verbose: bool = False):
        self.topology = topology
        self.verbose = verbose
        self.nodes: list[EmuNode] = []
        self.links: dict[tuple[str, str], tuple[int, float]] = {}  # (a,b) -> (rssi_dbm, snr_db)
        self.trace: list[dict] = []
        self._lock = threading.Lock()
        self._seq = 0

    def add_node(self, node: EmuNode):
        self.nodes.append(node)
        node.on_radio_tx = self._on_tx

    def set_link(self, name_a: str, name_b: str, rssi_dbm: int = -72, snr_db: float = 8.5):
        self.links[(name_a, name_b)] = (rssi_dbm, snr_db)
        self.links[(name_b, name_a)] = (rssi_dbm, snr_db)

    def build_chain_topology(self, rssi_dbm: int = -74, snr_db: float = 7.5):
        """Connect nodes linearly: nodes[0] <-> nodes[1] <-> nodes[2] ..."""
        self.topology = "custom"
        self.links.clear()
        for i in range(len(self.nodes) - 1):
            self.set_link(self.nodes[i].name, self.nodes[i + 1].name, rssi_dbm, snr_db)

    def _can_hear(self, src: EmuNode, dst: EmuNode) -> tuple[bool, int, float]:
        if src is dst:
            return False, -120, -20.0
        if self.topology == "full":
            return True, -68, 9.5
        pair = (src.name, dst.name)
        if pair in self.links:
            rssi, snr = self.links[pair]
            return True, rssi, snr
        return False, -120, -20.0

    def _on_tx(self, src: EmuNode, tx: dict):
        raw = tx["raw"]
        air_ms = estimate_lora_airtime_ms(len(raw), tx["bw_hz"], tx["sf"], tx["cr"])
        hdr = raw[0] if raw else 0
        rtype = ROUTE_NAMES.get(hdr & 0x03, str(hdr & 0x03))
        ptype = PKT_TYPE_NAMES.get((hdr >> 2) & 0x0F, f"0x{(hdr >> 2) & 0x0F:X}")
        path_len = raw[1] if len(raw) > 1 else 0

        deliveries = []
        with self._lock:
            self._seq += 1
            seq = self._seq
            for dst in self.nodes:
                ok, rssi, snr = self._can_hear(src, dst)
                if ok:
                    deliveries.append((dst, rssi, snr))
            rec = {
                "seq": seq,
                "src": src.name,
                "src_arch": src.arch,
                "dsts": [d.name for d, _, _ in deliveries],
                "ptype": ptype,
                "route": rtype,
                "path_len": path_len,
                "len": len(raw),
                "freq_hz": tx["freq_hz"],
                "sf": tx["sf"],
                "bw_hz": tx["bw_hz"],
                "airtime_ms": round(air_ms, 1),
                "raw": raw,
            }
            self.trace.append(rec)

        if self.verbose:
            dst_s = ",".join(rec["dsts"]) or "(none)"
            print(
                f"[RF #{seq:02d}] {src.name}({src.arch}) -> [{dst_s}] "
                f"{ptype}/{rtype} path=0x{path_len:02X} {len(raw)}B "
                f"{tx['freq_hz']/1e6:.3f}MHz SF{tx['sf']} air={air_ms:.1f}ms"
            )

        # Deliver on a background thread to avoid re-entrant reader deadlocks
        def _deliver():
            for dst, rssi, snr in deliveries:
                dst.inject_radio_rx(raw, rssi_dbm=rssi, snr_db=snr)

        threading.Thread(target=_deliver, daemon=True).start()


def serve_tcp_bridge(node: EmuNode, host: str, port: int):
    """Expose EmuNode virtual serial port over a raw TCP socket."""
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((host, port))
    srv.listen(4)
    print(f"[EMU] {node.name} ({node.arch}/{node.role}) pub={node.pub_key[:6].hex()} listening on tcp://{host}:{port}", flush=True)

    clients: list[socket.socket] = []
    cl_lock = threading.Lock()

    def on_ser(_node, data: bytes):
        with cl_lock:
            dead = []
            for c in clients:
                try:
                    c.sendall(data)
                except OSError:
                    dead.append(c)
            for c in dead:
                clients.remove(c)
                try:
                    c.close()
                except OSError:
                    pass

    node.on_serial_out = on_ser

    def accept_loop():
        while True:
            try:
                conn, addr = srv.accept()
            except OSError:
                break
            print(f"[EMU] {node.name}: TCP client connected from {addr[0]}:{addr[1]}")
            with cl_lock:
                clients.append(conn)
            threading.Thread(target=client_rx, args=(conn,), daemon=True).start()

    def client_rx(conn: socket.socket):
        try:
            while True:
                data = conn.recv(1024)
                if not data:
                    break
                node.send_serial_raw(data)
        except OSError:
            pass
        finally:
            with cl_lock:
                if conn in clients:
                    clients.remove(conn)
            try:
                conn.close()
            except OSError:
                pass

    t = threading.Thread(target=accept_loop, daemon=True)
    t.start()
    return srv


def run_repeater_repl(node: EmuNode):
    print(f"[EMU] Interactive Repeater CLI ({node.arch}, pub={node.pub_key[:6].hex()}). Type 'quit' to exit.")
    while True:
        try:
            line = input(f"{node.name}> ").strip()
        except (EOFError, KeyboardInterrupt):
            break
        if not line:
            continue
        if line.lower() in ("quit", "exit"):
            break
        reply = node.send_cli(line)
        print(reply if reply else "(no reply)")


def run_tri_isa_mesh_demo(verbose: bool = True) -> int:
    """End-to-end Tri-ISA Virtual LoRa Mesh Demo:
    ARM Companion (Alice) <-> RV32 Repeater (Relay) <-> Xtensa Companion (Bob).
    Proves cross-ISA LoRa TX/RX, multi-hop relay forwarding, MCRS v2 PEER_DATA +
    PUSH_MCRS [0xE0, 0x03] + auto-ACK + PUSH_SEND_CONFIRMED, and remote LoRa Admin!
    """
    print("=== Building & Booting Tri-ISA Virtual LoRa Mesh (ARM <-> RV32 <-> Xtensa) ===")
    bus = VirtualLoRaBus(verbose=verbose)
    alice = EmuNode("arm", "companion", name="Alice-ARM", verbose=False)
    relay = EmuNode("rv32", "repeater", name="Relay-RV32", verbose=False)
    bob   = EmuNode("xtensa", "companion", name="Bob-Xtensa", verbose=False)

    bus.add_node(alice)
    bus.add_node(relay)
    bus.add_node(bob)
    bus.build_chain_topology(rssi_dbm=-76, snr_db=7.0)  # Alice <-> Relay <-> Bob (no direct A<->B!)

    try:
        for n in (alice, relay, bob):
            info = n.start()
            print(f"[BOOT] {info['name']:<12} arch={info['arch']:<6} role={info['role']:<9} pub={info['pub_key'][:6].hex()}...")

        # 1. Verify Repeater CLI + live virtual I2C sensors on RV32 Relay
        ver = relay.send_cli("ver")
        scan = relay.send_cli("sensor scan")
        rdg = relay.send_cli("sensors")
        print(f"[CLI ] Relay ver   : {ver}")
        print(f"[CLI ] Relay scan  : {scan}")
        print(f"[CLI ] Relay sensor: {rdg}")

        # 2. Register contacts: Bob on Alice, Alice on Bob, Relay on Alice
        def add_contact(host: EmuNode, peer: EmuNode, adv_type: int):
            # CMD_ADD_UPDATE_CONTACT (9): 148B = cmd(1)+pub(32)+type(1)+flags(1)+oplen(1)+opath(64)+name(32)+last_adv(4)+lat(4)+lon(4)+last_mod(4)
            name_b = peer.name.encode("utf-8")[:31].ljust(32, b"\x00")
            body = (
                bytes([9])
                + peer.pub_key
                + bytes([adv_type, 0, 0xFF])
                + bytes(64)
                + name_b
                + struct.pack("<IiiI", 1740000000, 0, 0, 1740000000)
            )
            resp = host.send_binary_cmd(body)
            assert resp and resp[0] == 0, f"ADD_CONTACT failed on {host.name}: {resp!r}"

        add_contact(alice, bob, 1)
        add_contact(bob, alice, 1)
        add_contact(alice, relay, 2)

        # 3. MCRS v2 PEER_DATA from Alice (ARM) -> Relay (RV32) -> Bob (Xtensa)
        alice.drain_pushes()
        bob.drain_pushes()
        app_id = 0xBEEF
        payload = b"Hello-Tri-ISA-MCRS!"
        send_body = (
            bytes([0x70, 0x01, 0])  # CMD_MCRS, SUB_SEND_PEER_DATA, attempt=0
            + struct.pack("<I", 1740000100)
            + bob.pub_key[:6]
            + struct.pack("<H", app_id)
            + payload
        )
        sent = alice.send_binary_cmd(send_body)
        assert sent and len(sent) >= 11 and sent[0] == 0x70 and sent[1] == 0x01, f"SUB_SEND_PEER_DATA failed: {sent!r}"
        flood_flag = sent[2]
        ack_tag, est_ms = struct.unpack_from("<II", sent, 3)
        print(f"[MCRS] Alice(ARM) sent PEER_DATA -> flood={flood_flag} ack_tag=0x{ack_tag:08X} est={est_ms}ms")

        # Wait for Bob (Xtensa) to emit PUSH_MCRS [0xE0, 0x03]
        push = bob.wait_push(lambda p: len(p) >= 2 and p[0] == 0xE0 and p[1] == 0x03, timeout=3.0)
        assert push is not None, "Bob(Xtensa) did not receive PUSH_MCRS [0xE0, 0x03]!"
        print(f"[MCRS] Bob(Xtensa) received PUSH_MCRS: {push.hex()}")

        # Sync peer data from Bob (Xtensa)
        sync = bob.send_binary_cmd(bytes([0x70, 0x02]))
        assert sync and len(sync) >= 17 and sync[0] == 0x70 and sync[1] == 0x02, f"SUB_SYNC_PEER_DATA failed: {sync!r}"
        snr_x4 = struct.unpack_from("<b", sync, 2)[0]
        sender_pfx = sync[3:9]
        path_len = sync[9]
        ts, rx_app_id, rx_len = struct.unpack_from("<IHB", sync, 10)
        rx_payload = sync[17 : 17 + rx_len]
        assert sender_pfx == alice.pub_key[:6], f"sender_prefix mismatch: {sender_pfx.hex()}"
        assert rx_app_id == app_id, f"app_id mismatch: 0x{rx_app_id:04X}"
        assert rx_payload == payload, f"payload mismatch: {rx_payload!r}"
        assert path_len >= 1, f"expected >= 1 relay hop, got path_len={path_len}"
        print(
            f"[MCRS] Bob(Xtensa) synced PEER_DATA: from={sender_pfx.hex()} "
            f"hops={path_len} snr={snr_x4/4.0:.2f}dB appId=0x{rx_app_id:04X} payload={rx_payload!r}"
        )

        # Wait for Alice (ARM) to receive PUSH_SEND_CONFIRMED (0x82) via Relay (RV32)
        ack_push = alice.wait_push(lambda p: len(p) >= 9 and p[0] == 0x82, timeout=3.0)
        assert ack_push is not None, "Alice(ARM) did not receive PUSH_SEND_CONFIRMED (0x82)!"
        got_tag, rtt_ms = struct.unpack_from("<II", ack_push, 1)
        assert got_tag == ack_tag, f"ACK tag mismatch: got=0x{got_tag:08X} exp=0x{ack_tag:08X}"
        print(f"[ACK ] Alice(ARM) confirmed delivery: ack_tag=0x{got_tag:08X} rtt={rtt_ms}ms")

        # 4. Remote LoRa Admin Login + Status from Alice (ARM) -> Relay (RV32)
        alice.drain_pushes()
        login_cmd = bytes([26]) + relay.pub_key + b"meshcore"
        lresp = alice.send_binary_cmd(login_cmd)
        assert lresp and lresp[0] == 6, f"CMD_SEND_LOGIN failed: {lresp!r}"
        lpush = alice.wait_push(lambda p: len(p) >= 2 and p[0] == 0x85, timeout=3.0)
        assert lpush is not None, "Alice(ARM) did not receive PUSH_LOGIN_SUCCESS (0x85) from Relay(RV32)!"
        print(f"[ADM ] Alice(ARM) logged into Relay(RV32) over LoRa -> PUSH_LOGIN_SUCCESS ({len(lpush)}B)")

        # Status request over LoRa
        sresp = alice.send_binary_cmd(bytes([27]) + relay.pub_key)
        assert sresp and sresp[0] == 6, f"CMD_SEND_STATUS_REQ failed: {sresp!r}"
        spush = alice.wait_push(lambda p: len(p) >= 10 and p[0] == 0x87, timeout=3.0)
        assert spush is not None, "Alice(ARM) did not receive PUSH_STATUS_RESPONSE (0x87)!"
        print(f"[ADM ] Alice(ARM) got Relay(RV32) PUSH_STATUS_RESPONSE ({len(spush)}B)")

        print(f"\n[PASS] TRI-ISA VIRTUAL LORA MESH DEMO PASSED ({len(bus.trace)} RF packets routed across ARM/RV32/Xtensa)!")
        return 0
    finally:
        for n in (alice, relay, bob):
            n.stop()


def main():
    ap = argparse.ArgumentParser(description="Interactive Pure-ASM Firmware Emulator & Virtual LoRa Mesh")
    ap.add_argument("--arch", choices=("arm", "rv32", "xtensa"), default="arm", help="CPU architecture (default: arm)")
    ap.add_argument("--role", choices=("companion", "repeater"), default="repeater", help="Firmware role")
    ap.add_argument("--name", default=None, help="Node name")
    ap.add_argument("--tcp", type=int, default=0, help="Expose virtual serial on TCP port (e.g. 5555)")
    ap.add_argument("--host", default="127.0.0.1", help="TCP bind address (default: 127.0.0.1)")
    ap.add_argument("--mesh", action="store_true", help="Launch multi-node Virtual LoRa Mesh")
    ap.add_argument("--mesh-demo", action="store_true", help="Run automated Tri-ISA Virtual LoRa Mesh demo and exit")
    ap.add_argument(
        "--nodes",
        default="arm:companion:Alice-ARM,rv32:repeater:Relay-RV32,xtensa:companion:Bob-Xtensa",
        help="Comma-separated arch:role:name list for --mesh",
    )
    ap.add_argument("--topology", choices=("full", "chain"), default="chain", help="Virtual RF topology for --mesh")
    ap.add_argument("--tcp-base", type=int, default=5550, help="Starting TCP port for --mesh nodes")
    ap.add_argument("-v", "--verbose", action="store_true", help="Verbose RF and emulator logs")
    args = ap.parse_args()

    if args.mesh_demo:
        sys.exit(run_tri_isa_mesh_demo(verbose=True))

    if args.mesh:
        bus = VirtualLoRaBus(topology=args.topology, verbose=True)
        nodes = []
        for spec in args.nodes.split(","):
            parts = [p.strip() for p in spec.split(":")]
            arch = parts[0]
            role = parts[1] if len(parts) > 1 else "companion"
            name = parts[2] if len(parts) > 2 else f"{role}-{arch}"
            n = EmuNode(arch, role, name=name, verbose=args.verbose)
            bus.add_node(n)
            nodes.append(n)
        if args.topology == "chain":
            bus.build_chain_topology()
        servers = []
        try:
            for idx, n in enumerate(nodes):
                n.start()
                servers.append(serve_tcp_bridge(n, args.host, args.tcp_base + idx))
            print("[EMU] Virtual LoRa Mesh running. Press Ctrl+C to stop.")
            while True:
                time.sleep(0.5)
        except KeyboardInterrupt:
            pass
        finally:
            for s in servers:
                s.close()
            for n in nodes:
                n.stop()
        return

    node = EmuNode(args.arch, args.role, name=args.name, verbose=args.verbose)
    try:
        info = node.start()
        if args.tcp:
            srv = serve_tcp_bridge(node, args.host, args.tcp)
            print("[EMU] Running TCP bridge. Press Ctrl+C to stop.")
            try:
                while True:
                    time.sleep(0.5)
            except KeyboardInterrupt:
                pass
            finally:
                srv.close()
        elif args.role == "repeater":
            run_repeater_repl(node)
        else:
            print(f"[EMU] Companion booted: {info}")
            print("Tip: pass --tcp 5555 to expose '<'/'>' binary framing over TCP, or --mesh-demo for full mesh test.")
    finally:
        node.stop()


if __name__ == "__main__":
    main()
