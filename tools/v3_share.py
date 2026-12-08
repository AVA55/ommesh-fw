#!/usr/bin/env python3
"""
Heltec V3 / ESP32 Remote Serial Bridge (run on the friend's PC).

Usage:
  python v3_share.py
  python v3_share.py COM5
  python v3_share.py /dev/ttyUSB0 --token <TOKEN>

Requirements:
  Python 3.8+ and pyserial (auto-install prompt if missing).
  No VPN, no open ports, no admin rights, no esptool needed on the friend's PC.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import platform
import secrets
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse

# =============================================================================
# Pre-configured relay settings (edit DEFAULT_TOKEN before sending if desired)
# =============================================================================
DEFAULT_URL = "wss://agent.ommesh.ru/serial-relay/agent"
DEFAULT_TOKEN = ""

# =============================================================================
# Wire protocol constants (must match remote_serial_relay.py)
# =============================================================================
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

MSG_OPEN = 0x01
MSG_DATA = 0x02
MSG_CLOSE = 0x03
MSG_INFO = 0x04

OP_CONT = 0x0
OP_TEXT = 0x1
OP_BIN = 0x2
OP_CLOSE = 0x8
OP_PING = 0x9
OP_PONG = 0xA

DEFAULT_RESET_DELAY = 0.05


def _ensure_pyserial():
    try:
        import serial  # noqa: F401
        import serial.rfc2217  # noqa: F401
        import serial.tools.list_ports  # noqa: F401
        return
    except ImportError:
        pass

    print("Библиотека 'pyserial' не установлена.")
    ans = input("Установить pyserial автоматически (pip install pyserial)? [Y/n]: ").strip().lower()
    if ans in ("", "y", "yes", "д", "да"):
        cmd = [sys.executable, "-m", "pip", "install", "--user", "pyserial"]
        print("Выполняю:", " ".join(cmd))
        rc = subprocess.call(cmd)
        if rc != 0:
            # Retry without --user (e.g. inside virtualenv)
            rc = subprocess.call([sys.executable, "-m", "pip", "install", "pyserial"])
        if rc == 0:
            print("pyserial установлен! Продолжаем...\n")
            return
    print("Не удалось установить pyserial. Установите вручную: pip install pyserial")
    _pause_if_windows()
    sys.exit(1)


def _pause_if_windows() -> None:
    if os.name == "nt" and sys.stdin and sys.stdin.isatty():
        try:
            input("\nНажмите Enter для выхода...")
        except EOFError:
            pass


def _xor_mask(data: bytes, mask: bytes) -> bytes:
    n = len(data)
    if n == 0:
        return b""
    full_mask = (mask * ((n // 4) + 1))[:n]
    return (int.from_bytes(data, "big") ^ int.from_bytes(full_mask, "big")).to_bytes(n, "big")


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("WebSocket connection closed")
        buf.extend(chunk)
    return bytes(buf)


class WebSocketClient:
    """Minimal RFC 6455 WebSocket client using only Python stdlib."""

    def __init__(self, url: str, token: str, insecure: bool = False):
        self.url = url
        self.token = token
        self.insecure = insecure
        self.sock: socket.socket | None = None
        self._write_lock = threading.Lock()
        self.closed = False

    def connect(self) -> None:
        parsed = urlparse(self.url)
        scheme = parsed.scheme.lower()
        if scheme not in ("ws", "wss"):
            raise ValueError(f"Unsupported URL scheme: {scheme!r} (expected ws:// or wss://)")

        host = parsed.hostname
        if not host:
            raise ValueError(f"Missing host in URL: {self.url!r}")
        port = parsed.port or (443 if scheme == "wss" else 80)

        qs = dict(parse_qsl(parsed.query))
        if self.token:
            qs["token"] = self.token
        path = parsed.path or "/"
        if qs:
            path = f"{path}?{urlencode(qs)}"

        raw_sock = socket.create_connection((host, port), timeout=15.0)
        try:
            raw_sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:
            pass

        if scheme == "wss":
            if self.insecure:
                ctx = ssl._create_unverified_context()
            else:
                ctx = ssl.create_default_context()
            sock: socket.socket = ctx.wrap_socket(raw_sock, server_hostname=host)
        else:
            sock = raw_sock

        ws_key = base64.b64encode(secrets.token_bytes(16)).decode("ascii")
        host_hdr = f"{host}:{port}" if parsed.port else host
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host_hdr}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {ws_key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n"
            f"User-Agent: ommesh-v3-share/1.0\r\n"
            f"\r\n"
        )
        sock.sendall(req.encode("ascii"))

        # Read HTTP response headers
        resp_buf = bytearray()
        while b"\r\n\r\n" not in resp_buf:
            chunk = sock.recv(1)
            if not chunk:
                sock.close()
                raise ConnectionError("Server closed connection during WebSocket handshake")
            resp_buf.extend(chunk)
            if len(resp_buf) > 16384:
                sock.close()
                raise ConnectionError("HTTP response header too large")

        header_text = resp_buf.decode("latin-1")
        lines = header_text.split("\r\n")
        status_line = lines[0]
        if " 101 " not in status_line:
            sock.close()
            raise ConnectionError(f"WebSocket handshake failed: {status_line}")

        headers = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        expected_accept = base64.b64encode(
            hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()
        ).decode("ascii")
        if headers.get("sec-websocket-accept") != expected_accept:
            sock.close()
            raise ConnectionError("Invalid Sec-WebSocket-Accept from server")

        sock.settimeout(None)
        self.sock = sock
        self.closed = False

    def send_frame(self, opcode: int, payload: bytes = b"") -> None:
        if self.closed or self.sock is None:
            raise ConnectionError("WebSocket is closed")
        n = len(payload)
        mask = secrets.token_bytes(4)
        header = bytearray([0x80 | (opcode & 0x0F)])
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", n))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", n))
        header.extend(mask)
        masked_payload = _xor_mask(payload, mask)
        frame = bytes(header) + masked_payload
        with self._write_lock:
            if self.closed or self.sock is None:
                raise ConnectionError("WebSocket is closed")
            self.sock.sendall(frame)

    def send_binary(self, payload: bytes) -> None:
        self.send_frame(OP_BIN, payload)

    def send_ping(self, payload: bytes = b"v3") -> None:
        self.send_frame(OP_PING, payload)

    def recv_message(self) -> tuple[int, bytes] | None:
        assert self.sock is not None
        frag_opcode: int | None = None
        frag_chunks: list[bytes] = []

        while True:
            hdr = _recv_exact(self.sock, 2)
            b0, b1 = hdr[0], hdr[1]
            fin = (b0 & 0x80) != 0
            opcode = b0 & 0x0F
            masked = (b1 & 0x80) != 0
            length = b1 & 0x7F

            if length == 126:
                length = struct.unpack("!H", _recv_exact(self.sock, 2))[0]
            elif length == 127:
                length = struct.unpack("!Q", _recv_exact(self.sock, 8))[0]

            mask = _recv_exact(self.sock, 4) if masked else b""
            payload = _recv_exact(self.sock, length) if length else b""
            if masked:
                payload = _xor_mask(payload, mask)

            if opcode == OP_PING:
                try:
                    self.send_frame(OP_PONG, payload[:125])
                except Exception:
                    return None
                continue
            if opcode == OP_PONG:
                continue
            if opcode == OP_CLOSE:
                try:
                    self.send_frame(OP_CLOSE, payload[:2])
                except Exception:
                    pass
                return None

            if opcode == OP_CONT:
                if frag_opcode is None:
                    return None
                frag_chunks.append(payload)
                if fin:
                    return frag_opcode, b"".join(frag_chunks)
            else:
                if fin:
                    return opcode, payload
                frag_opcode = opcode
                frag_chunks = [payload]

    def close(self) -> None:
        if self.closed:
            return
        self.closed = True
        sock = self.sock
        self.sock = None
        if sock is not None:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except Exception:
                pass
            try:
                sock.close()
            except Exception:
                pass


# =============================================================================
# ESP32 local reset strategies (matches esptool / esp_rfc2217_server)
# =============================================================================

def _unix_set_dtr_rts(ser, dtr: bool, rts: bool) -> None:
    import fcntl
    import termios

    TIOCMGET = getattr(termios, "TIOCMGET", 0x5415)
    TIOCMSET = getattr(termios, "TIOCMSET", 0x5418)
    TIOCM_DTR = getattr(termios, "TIOCM_DTR", 0x002)
    TIOCM_RTS = getattr(termios, "TIOCM_RTS", 0x004)

    status = struct.unpack("I", fcntl.ioctl(ser.fileno(), TIOCMGET, struct.pack("I", 0)))[0]
    if dtr:
        status |= TIOCM_DTR
    else:
        status &= ~TIOCM_DTR
    if rts:
        status |= TIOCM_RTS
    else:
        status &= ~TIOCM_RTS
    fcntl.ioctl(ser.fileno(), TIOCMSET, struct.pack("I", status))


def _esp_download_reset(ser, delay: float = DEFAULT_RESET_DELAY) -> None:
    if os.name != "nt" and hasattr(ser, "fileno"):
        try:
            _unix_set_dtr_rts(ser, False, False)
            _unix_set_dtr_rts(ser, True, True)
            _unix_set_dtr_rts(ser, False, True)  # IO0=HIGH, EN=LOW
            time.sleep(0.1)
            _unix_set_dtr_rts(ser, True, False)  # IO0=LOW, EN=HIGH
            time.sleep(delay)
            _unix_set_dtr_rts(ser, False, False)  # IO0=HIGH
            ser.dtr = False
            return
        except Exception:
            pass
    # ClassicReset (Windows and fallback)
    ser.dtr = False  # IO0=HIGH
    ser.rts = True   # EN=LOW, chip in reset
    time.sleep(0.1)
    ser.dtr = True   # IO0=LOW
    ser.rts = False  # EN=HIGH, chip out of reset
    time.sleep(delay)
    ser.dtr = False  # IO0=HIGH, done


def _esp_hard_reset(ser) -> None:
    ser.rts = True   # EN=LOW
    time.sleep(0.1)
    ser.rts = False  # EN=HIGH


def _build_esp_port_manager_class():
    import serial.rfc2217 as rfc

    class EspPortManager(rfc.PortManager):
        """Intercepts esptool RFC2217 DTR/RTS commands and runs reset locally."""

        def __init__(self, serial_port, connection, esp_reset: bool = True):
            self.esp_reset = esp_reset
            self.is_download_mode = False
            self._rts_was_on = False
            super().__init__(serial_port, connection, logger=None)

        def _telnet_process_subnegotiation(self, suboption):
            if (
                self.esp_reset
                and suboption[0:1] == rfc.COM_PORT_OPTION
                and suboption[1:2] == rfc.SET_CONTROL
            ):
                cmd = suboption[2:3]
                if cmd == rfc.SET_CONTROL_DTR_OFF:
                    self.is_download_mode = False
                    self.serial.dtr = False
                    self.rfc2217_send_subnegotiation(rfc.SERVER_SET_CONTROL, cmd)
                    return
                elif cmd == rfc.SET_CONTROL_RTS_ON and not self.is_download_mode:
                    self._rts_was_on = True
                    self.rfc2217_send_subnegotiation(rfc.SERVER_SET_CONTROL, cmd)
                    return
                elif cmd == rfc.SET_CONTROL_RTS_OFF and not self.is_download_mode:
                    if self._rts_was_on:
                        self._rts_was_on = False
                        print("[RST] Выполнен Hard Reset платы (перезапуск прошивки)")
                        t = threading.Thread(target=_esp_hard_reset, args=(self.serial,), daemon=True)
                        t.start()
                    else:
                        self.serial.rts = False
                    self.rfc2217_send_subnegotiation(rfc.SERVER_SET_CONTROL, cmd)
                    return
                elif cmd == rfc.SET_CONTROL_DTR_ON and not self.is_download_mode:
                    self.is_download_mode = True
                    self._rts_was_on = False
                    print("[RST] Перевод ESP32 в режим прошивки (Download Mode)")
                    t = threading.Thread(target=_esp_download_reset, args=(self.serial,), daemon=True)
                    t.start()
                    self.rfc2217_send_subnegotiation(rfc.SERVER_SET_CONTROL, cmd)
                    return
                elif cmd in (
                    rfc.SET_CONTROL_DTR_ON,
                    rfc.SET_CONTROL_RTS_ON,
                    rfc.SET_CONTROL_RTS_OFF,
                ):
                    self.rfc2217_send_subnegotiation(rfc.SERVER_SET_CONTROL, cmd)
                    return
            super()._telnet_process_subnegotiation(suboption)

    return EspPortManager


class SerialSessionBridge:
    """Bridges one remote RFC2217 client session over an existing WebSocket."""

    def __init__(self, ser, ws: WebSocketClient, esp_reset: bool = True):
        self.serial = ser
        self.ws = ws
        self.alive = True
        self._write_lock = threading.Lock()

        EspPortManager = _build_esp_port_manager_class()
        self.rfc2217 = EspPortManager(self.serial, self, esp_reset=esp_reset)

        self._t_read = threading.Thread(target=self._reader_loop, name="serial->ws", daemon=True)
        self._t_poll = threading.Thread(target=self._poller_loop, name="modem-poll", daemon=True)
        self._t_read.start()
        self._t_poll.start()

    def write(self, data: bytes) -> None:
        """Called by PortManager and _reader_loop to send raw RFC2217 bytes to client."""
        if not self.alive or not data:
            return
        with self._write_lock:
            if not self.alive:
                return
            try:
                self.ws.send_binary(bytes([MSG_DATA]) + data)
            except Exception:
                self.alive = False

    def on_net_data(self, data: bytes) -> None:
        if not self.alive or not data:
            return
        filtered = b"".join(self.rfc2217.filter(data))
        if filtered:
            self.serial.write(filtered)

    def _reader_loop(self) -> None:
        while self.alive:
            try:
                n = getattr(self.serial, "in_waiting", 0) or 1
                data = self.serial.read(n)
                if data:
                    self.write(b"".join(self.rfc2217.escape(data)))
            except Exception as exc:
                if self.alive:
                    print(f"[!] Ошибка чтения COM-порта: {exc}")
                    self.alive = False
                    try:
                        self.ws.send_binary(bytes([MSG_CLOSE]))
                    except Exception:
                        pass
                break

    def _poller_loop(self) -> None:
        while self.alive:
            time.sleep(0.5)
            if not self.alive:
                break
            try:
                self.rfc2217.check_modem_lines()
            except Exception:
                break

    def stop(self) -> None:
        if not self.alive:
            return
        self.alive = False
        self._t_read.join(timeout=1.5)
        self._t_poll.join(timeout=1.5)


def _select_port_interactive() -> tuple[str, str]:
    import serial.tools.list_ports

    while True:
        ports = list(serial.tools.list_ports.comports())
        if not ports:
            print("\nCOM-порты не найдены!")
            print("  1. Подключите Heltec V3 кабелем USB-C (с передачей данных, не только зарядка).")
            print("  2. На Windows убедитесь, что стоит драйвер Silicon Labs CP210x.")
            ans = input("Нажмите Enter для повторного поиска (или введите имя порта / q для выхода): ").strip()
            if ans.lower() == "q":
                sys.exit(0)
            if ans:
                return ans, "manual"
            continue

        print("\nНайденные последовательные порты:")
        recommended_idx: int | None = None
        for i, p in enumerate(ports, 1):
            vid_pid = f"{p.vid:04X}:{p.pid:04X}" if (p.vid is not None and p.pid is not None) else ""
            desc = p.description or ""
            is_cp210x = (p.vid == 0x10C4) or ("cp210" in desc.lower())
            is_esp = (p.vid == 0x303A) or ("ch340" in desc.lower()) or ("ch910" in desc.lower())
            tag = ""
            if is_cp210x:
                tag = "  <-- Heltec V3 (CP210x)"
                if recommended_idx is None:
                    recommended_idx = i
            elif is_esp:
                tag = "  <-- ESP32 / USB-UART"
                if recommended_idx is None:
                    recommended_idx = i
            vp_str = f" [{vid_pid}]" if vid_pid else ""
            print(f"  [{i}] {p.device:<12} {desc}{vp_str}{tag}")

        default_idx = recommended_idx if recommended_idx is not None else (1 if len(ports) == 1 else None)
        if default_idx is not None:
            prompt = f"\nВыберите номер порта [{default_idx}] (или введите COMx / r — обновить): "
        else:
            prompt = "\nВыберите номер порта (или введите COMx / r — обновить): "

        choice = input(prompt).strip()
        if choice.lower() == "r":
            continue
        if choice == "" and default_idx is not None:
            p = ports[default_idx - 1]
            return p.device, p.description or ""
        if choice.isdigit():
            idx = int(choice)
            if 1 <= idx <= len(ports):
                p = ports[idx - 1]
                return p.device, p.description or ""
            print(f"Нет порта под номером {idx}.")
            continue
        if choice:
            return choice, "manual"


def run_agent(
    ser,
    port_name: str,
    port_desc: str,
    url: str,
    token: str,
    esp_reset: bool = True,
    insecure: bool = False,
    stop_event: threading.Event | None = None,
) -> None:
    base_settings = ser.get_settings()
    attempt = 0

    while stop_event is None or not stop_event.is_set():
        ws = WebSocketClient(url=url, token=token, insecure=insecure)
        bridge: SerialSessionBridge | None = None
        ka_stop = threading.Event()
        try:
            attempt += 1
            if attempt == 1:
                print(f"[..] Подключение к relay: {url}")
            ws.connect()
            attempt = 0
            print(f"[OK] Подключено к relay! Порт {port_name} готов. Ждём подключения...")
            print("     (Не закрывайте это окно. Для выхода нажмите Ctrl+C.)")

            info = {
                "port": port_name,
                "desc": port_desc,
                "os": platform.system(),
                "host": platform.node(),
            }
            ws.send_binary(bytes([MSG_INFO]) + json.dumps(info, ensure_ascii=False).encode("utf-8"))

            def _keepalive():
                while not ka_stop.wait(20.0):
                    try:
                        ws.send_ping(b"v3")
                    except Exception:
                        break

            threading.Thread(target=_keepalive, name="ws-ka", daemon=True).start()

            while stop_event is None or not stop_event.is_set():
                msg = ws.recv_message()
                if msg is None:
                    break
                opcode, payload = msg
                if opcode != OP_BIN or not payload:
                    continue
                mtype = payload[0]
                body = payload[1:]

                if mtype == MSG_OPEN:
                    if bridge is not None:
                        bridge.stop()
                        bridge = None
                    print("\n[>>] Удалённый клиент подключился (прошивка / консоль)")
                    try:
                        ser.reset_input_buffer()
                        ser.reset_output_buffer()
                    except Exception:
                        pass
                    bridge = SerialSessionBridge(ser, ws, esp_reset=esp_reset)

                elif mtype == MSG_DATA:
                    if bridge is not None and body:
                        bridge.on_net_data(body)

                elif mtype == MSG_CLOSE:
                    if bridge is not None:
                        bridge.stop()
                        bridge = None
                    try:
                        ser.dtr = False
                        ser.rts = False
                        ser.apply_settings(base_settings)
                    except Exception:
                        pass
                    print("[<<] Клиент отключился. Порт свободен, ждём следующего подключения...")

        except KeyboardInterrupt:
            raise
        except Exception as exc:
            print(f"[!] Соединение с relay прервано: {exc}")
        finally:
            ka_stop.set()
            if bridge is not None:
                bridge.stop()
                bridge = None
            ws.close()
            try:
                ser.dtr = False
                ser.rts = False
                ser.apply_settings(base_settings)
            except Exception:
                pass

        if stop_event is not None and stop_event.is_set():
            break
        print("[..] Повторное подключение через 3 сек...")
        time.sleep(3.0)


def main() -> None:
    p = argparse.ArgumentParser(description="Share a local COM/USB-UART port over WSS relay")
    p.add_argument("port", nargs="?", default="", help="Serial port (e.g. COM5 or /dev/ttyUSB0)")
    p.add_argument("--url", default=os.environ.get("V3_SHARE_URL", DEFAULT_URL), help="Relay WSS URL")
    p.add_argument("--token", default=os.environ.get("V3_SHARE_TOKEN", DEFAULT_TOKEN), help="Relay secret token")
    p.add_argument("--baud", type=int, default=115200, help="Initial baudrate (default 115200)")
    p.add_argument("--no-esp-reset", action="store_true", help="Disable local ESP32 DTR/RTS reset handling")
    p.add_argument("--insecure", action="store_true", help="Skip TLS certificate verification")
    args = p.parse_args()

    print("=== Heltec V3 Remote Serial Share (ommesh) ===")
    _ensure_pyserial()
    import serial

    token = args.token.strip()
    if not token:
        token = input("Введите код доступа (token): ").strip()
        if not token:
            print("Токен не указан. Выход.")
            _pause_if_windows()
            sys.exit(1)

    if args.port:
        port_name, port_desc = args.port, ""
    else:
        port_name, port_desc = _select_port_interactive()

    print(f"\n[..] Открываю {port_name}...")
    ser = serial.serial_for_url(port_name, do_not_open=True)
    ser.baudrate = args.baud
    ser.timeout = 0.2
    ser.dtr = False
    ser.rts = False

    try:
        ser.open()
    except Exception as exc:
        print(f"[ОШИБКА] Не удалось открыть порт {port_name}: {exc}")
        print("Проверьте, не занят ли порт другой программой (монитор порта, веб-флешер и т.д.).")
        _pause_if_windows()
        sys.exit(1)

    print(f"[OK] Порт {port_name} открыт.")
    try:
        run_agent(
            ser=ser,
            port_name=port_name,
            port_desc=port_desc,
            url=args.url,
            token=token,
            esp_reset=not args.no_esp_reset,
            insecure=args.insecure,
        )
    except KeyboardInterrupt:
        print("\nЗавершение работы...")
    finally:
        try:
            ser.dtr = False
            ser.rts = False
            ser.close()
        except Exception:
            pass


if __name__ == "__main__":
    main()
