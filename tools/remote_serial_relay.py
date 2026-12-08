#!/usr/bin/env python3
"""
Minimal zero-dependency WebSocket <-> TCP RFC2217 relay for remote ESP32 flashing & console.

Architecture:
  [Friend's PC: v3_share.py] --(WSS via Caddy)--> [This relay: 127.0.0.1:4777]
  [Your PC: esptool/pyserial] --(SSH -L 2217)---> [This relay: 127.0.0.1:2217]

Protocol inside WebSocket binary frames:
  0x01 + 4B session_id   : OPEN  (relay -> agent: new TCP client connected)
  0x02 + payload         : DATA  (bidirectional raw RFC2217 stream)
  0x03 + 4B session_id   : CLOSE (bidirectional: TCP session ended)
  0x04 + utf8 json       : INFO  (agent -> relay: port/host metadata)
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import hashlib
import hmac
import json
import logging
import os
import secrets
import socket
import struct
import time
from urllib.parse import parse_qs, urlparse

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

log = logging.getLogger("serial_relay")


def _xor_mask(data: bytes, mask: bytes) -> bytes:
    n = len(data)
    if n == 0:
        return b""
    full_mask = (mask * ((n // 4) + 1))[:n]
    return (int.from_bytes(data, "big") ^ int.from_bytes(full_mask, "big")).to_bytes(n, "big")


def _set_nodelay(writer: asyncio.StreamWriter) -> None:
    sock = writer.get_extra_info("socket")
    if sock is not None:
        try:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:
            pass


class WebSocketConn:
    """Minimal RFC 6455 server-side WebSocket connection on top of asyncio streams."""

    def __init__(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
        self.reader = reader
        self.writer = writer
        self._write_lock = asyncio.Lock()
        self.closed = False
        self.last_rx = time.monotonic()

    async def send_frame(self, opcode: int, payload: bytes = b"") -> None:
        if self.closed:
            raise ConnectionError("WebSocket closed")
        n = len(payload)
        header = bytearray([0x80 | (opcode & 0x0F)])
        if n < 126:
            header.append(n)
        elif n < 65536:
            header.append(126)
            header.extend(struct.pack("!H", n))
        else:
            header.append(127)
            header.extend(struct.pack("!Q", n))
        async with self._write_lock:
            if self.closed:
                raise ConnectionError("WebSocket closed")
            self.writer.write(bytes(header) + payload)
            await self.writer.drain()

    async def send_binary(self, payload: bytes) -> None:
        await self.send_frame(OP_BIN, payload)

    async def send_ping(self, payload: bytes = b"ka") -> None:
        await self.send_frame(OP_PING, payload)

    async def recv_message(self) -> tuple[int, bytes] | None:
        """Read one complete (possibly fragmented) WS message. Handles Ping/Pong/Close."""
        frag_opcode: int | None = None
        frag_chunks: list[bytes] = []

        while True:
            try:
                hdr = await self.reader.readexactly(2)
            except (asyncio.IncompleteReadError, ConnectionError, OSError):
                return None

            self.last_rx = time.monotonic()
            b0, b1 = hdr[0], hdr[1]
            fin = (b0 & 0x80) != 0
            opcode = b0 & 0x0F
            masked = (b1 & 0x80) != 0
            length = b1 & 0x7F

            if length == 126:
                length = struct.unpack("!H", await self.reader.readexactly(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", await self.reader.readexactly(8))[0]

            if length > 4 * 1024 * 1024:
                await self.close(1009, "frame too large")
                return None

            mask = await self.reader.readexactly(4) if masked else b""
            payload = await self.reader.readexactly(length) if length else b""
            if masked:
                payload = _xor_mask(payload, mask)

            if opcode == OP_PING:
                try:
                    await self.send_frame(OP_PONG, payload[:125])
                except Exception:
                    return None
                continue
            if opcode == OP_PONG:
                continue
            if opcode == OP_CLOSE:
                try:
                    await self.send_frame(OP_CLOSE, payload[:2])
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

    async def close(self, code: int = 1000, reason: str = "") -> None:
        if self.closed:
            return
        self.closed = True
        try:
            body = struct.pack("!H", code) + reason.encode("utf-8")[:120]
            self.writer.write(bytes([0x88, len(body)]) + body)
            await self.writer.drain()
        except Exception:
            pass
        try:
            self.writer.close()
            await self.writer.wait_closed()
        except Exception:
            pass


class SerialRelayServer:
    def __init__(self, token: str, base_path: str = "/serial-relay"):
        self.token = token
        self.base_path = base_path.rstrip("/")
        self.agent_ws: WebSocketConn | None = None
        self.agent_info: dict = {}
        self.agent_connected_at: float | None = None

        self.client_writer: asyncio.StreamWriter | None = None
        self.session_id: int = 0
        self.client_bytes_in: int = 0
        self.client_bytes_out: int = 0

    def _check_token(self, provided: str | None) -> bool:
        if not provided:
            return False
        return hmac.compare_digest(provided, self.token)

    def _match_route(self, path: str, suffix: str) -> bool:
        clean = path.rstrip("/")
        return clean == f"{self.base_path}/{suffix}" or clean == f"/{suffix}"

    async def handle_http(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        _set_nodelay(writer)
        peer = writer.get_extra_info("peername")
        try:
            req_line = await asyncio.wait_for(reader.readline(), timeout=15.0)
            if not req_line:
                writer.close()
                return
            parts = req_line.decode("latin-1").strip().split(" ")
            if len(parts) < 2:
                await self._send_http(writer, 400, "Bad Request", "Bad Request\n")
                return
            method, raw_target = parts[0], parts[1]

            headers: dict[str, str] = {}
            while True:
                line = await asyncio.wait_for(reader.readline(), timeout=15.0)
                if not line or line in (b"\r\n", b"\n"):
                    break
                if b":" in line:
                    k, v = line.decode("latin-1").split(":", 1)
                    headers[k.strip().lower()] = v.strip()

            parsed = urlparse(raw_target)
            qs = parse_qs(parsed.query)
            token = (qs.get("token") or [None])[0] or headers.get("x-relay-token")

            if method == "GET" and self._match_route(parsed.path, "status"):
                if not self._check_token(token):
                    await self._send_http(writer, 403, "Forbidden", "Forbidden\n")
                    return
                body = json.dumps(
                    {
                        "agent_connected": self.agent_ws is not None and not self.agent_ws.closed,
                        "agent_info": self.agent_info,
                        "agent_uptime_s": (
                            round(time.time() - self.agent_connected_at, 1)
                            if self.agent_connected_at
                            else None
                        ),
                        "client_connected": self.client_writer is not None,
                        "session_id": self.session_id,
                        "bytes_tx": self.client_bytes_out,
                        "bytes_rx": self.client_bytes_in,
                    },
                    ensure_ascii=False,
                    indent=2,
                )
                await self._send_http(writer, 200, "OK", body + "\n", "application/json")
                return

            if method == "GET" and self._match_route(parsed.path, "agent"):
                if not self._check_token(token):
                    log.warning("Rejected agent from %s: bad token", peer)
                    await self._send_http(writer, 403, "Forbidden", "Forbidden\n")
                    return
                ws_key = headers.get("sec-websocket-key")
                if not ws_key or headers.get("upgrade", "").lower() != "websocket":
                    await self._send_http(writer, 426, "Upgrade Required", "WebSocket required\n")
                    return

                accept = base64.b64encode(
                    hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()
                ).decode("ascii")
                resp = (
                    "HTTP/1.1 101 Switching Protocols\r\n"
                    "Upgrade: websocket\r\n"
                    "Connection: Upgrade\r\n"
                    f"Sec-WebSocket-Accept: {accept}\r\n"
                    "\r\n"
                )
                writer.write(resp.encode("ascii"))
                await writer.drain()

                ws = WebSocketConn(reader, writer)
                await self._serve_agent(ws, peer)
                return

            await self._send_http(writer, 404, "Not Found", "Not Found\n")
        except Exception as exc:
            log.debug("HTTP handler error from %s: %s", peer, exc)
            try:
                writer.close()
            except Exception:
                pass

    async def _send_http(
        self,
        writer: asyncio.StreamWriter,
        code: int,
        reason: str,
        body: str,
        content_type: str = "text/plain; charset=utf-8",
    ) -> None:
        raw = body.encode("utf-8")
        resp = (
            f"HTTP/1.1 {code} {reason}\r\n"
            f"Content-Type: {content_type}\r\n"
            f"Content-Length: {len(raw)}\r\n"
            "Connection: close\r\n\r\n"
        ).encode("ascii") + raw
        writer.write(resp)
        await writer.drain()
        writer.close()

    async def _drop_client(self, notify_agent: bool = False) -> None:
        cw = self.client_writer
        self.client_writer = None
        if cw is not None:
            try:
                cw.close()
                await cw.wait_closed()
            except Exception:
                pass
        if notify_agent and self.agent_ws and not self.agent_ws.closed:
            try:
                await self.agent_ws.send_binary(
                    bytes([MSG_CLOSE]) + struct.pack("!I", self.session_id)
                )
            except Exception:
                pass

    async def _serve_agent(self, ws: WebSocketConn, peer) -> None:
        if self.agent_ws is not None and not self.agent_ws.closed:
            log.info("Replacing previous agent connection")
            await self._drop_client(notify_agent=False)
            await self.agent_ws.close(1000, "replaced")

        self.agent_ws = ws
        self.agent_info = {}
        self.agent_connected_at = time.time()
        log.info("Agent connected from %s", peer)

        async def keepalive() -> None:
            while not ws.closed:
                await asyncio.sleep(20)
                if ws.closed:
                    break
                if time.monotonic() - ws.last_rx > 65:
                    log.warning("Agent keepalive timeout; closing")
                    await ws.close(1001, "timeout")
                    break
                try:
                    await ws.send_ping(b"relay")
                except Exception:
                    break

        ka_task = asyncio.create_task(keepalive())
        try:
            while True:
                msg = await ws.recv_message()
                if msg is None:
                    break
                opcode, payload = msg
                if opcode != OP_BIN or not payload:
                    continue
                mtype = payload[0]
                body = payload[1:]

                if mtype == MSG_INFO:
                    try:
                        self.agent_info = json.loads(body.decode("utf-8"))
                        log.info("Agent info: %s", self.agent_info)
                    except Exception:
                        pass
                elif mtype == MSG_DATA:
                    cw = self.client_writer
                    if cw is not None and body:
                        self.client_bytes_in += len(body)
                        try:
                            cw.write(body)
                            await cw.drain()
                        except Exception:
                            await self._drop_client(notify_agent=True)
                elif mtype == MSG_CLOSE:
                    log.info("Agent requested client close")
                    await self._drop_client(notify_agent=False)
        finally:
            ka_task.cancel()
            await ws.close()
            if self.agent_ws is ws:
                self.agent_ws = None
                self.agent_connected_at = None
                await self._drop_client(notify_agent=False)
            log.info("Agent disconnected (%s)", peer)

    async def handle_tcp_client(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        _set_nodelay(writer)
        peer = writer.get_extra_info("peername")

        if self.agent_ws is None or self.agent_ws.closed:
            log.warning("TCP client %s rejected: no agent connected", peer)
            writer.close()
            await writer.wait_closed()
            return

        if self.client_writer is not None:
            log.warning("TCP client %s rejected: another client is already active", peer)
            writer.close()
            await writer.wait_closed()
            return

        self.session_id += 1
        sid = self.session_id
        self.client_writer = writer
        self.client_bytes_in = 0
        self.client_bytes_out = 0
        log.info("TCP client connected from %s (session #%d)", peer, sid)

        try:
            await self.agent_ws.send_binary(bytes([MSG_OPEN]) + struct.pack("!I", sid))
            while self.client_writer is writer:
                data = await reader.read(4096)
                if not data:
                    break
                self.client_bytes_out += len(data)
                if self.agent_ws is None or self.agent_ws.closed:
                    break
                await self.agent_ws.send_binary(bytes([MSG_DATA]) + data)
        except Exception as exc:
            log.debug("TCP client #%d error: %s", sid, exc)
        finally:
            if self.client_writer is writer:
                await self._drop_client(notify_agent=True)
            else:
                try:
                    writer.close()
                    await writer.wait_closed()
                except Exception:
                    pass
            log.info(
                "TCP client #%d disconnected (tx=%dB rx=%dB)",
                sid,
                self.client_bytes_out,
                self.client_bytes_in,
            )


async def _amain(args: argparse.Namespace) -> None:
    token = args.token or os.environ.get("SERIAL_RELAY_TOKEN") or secrets.token_hex(16)
    relay = SerialRelayServer(token=token, base_path=args.path)

    ws_srv = await asyncio.start_server(relay.handle_http, args.ws_host, args.ws_port)
    tcp_srv = await asyncio.start_server(relay.handle_tcp_client, args.tcp_host, args.tcp_port)

    log.info("WebSocket relay listening on http://%s:%d%s/{agent,status}", args.ws_host, args.ws_port, args.path.rstrip("/"))
    log.info("RFC2217 TCP endpoint listening on %s:%d", args.tcp_host, args.tcp_port)
    log.info("Relay token: %s", token)

    async with ws_srv, tcp_srv:
        await asyncio.gather(ws_srv.serve_forever(), tcp_srv.serve_forever())


def main() -> None:
    p = argparse.ArgumentParser(description="WebSocket <-> TCP RFC2217 serial relay server")
    p.add_argument("--ws-host", default="127.0.0.1", help="Bind host for HTTP/WS (behind Caddy)")
    p.add_argument("--ws-port", type=int, default=4777, help="Bind port for HTTP/WS")
    p.add_argument("--tcp-host", default="127.0.0.1", help="Bind host for local RFC2217 TCP")
    p.add_argument("--tcp-port", type=int, default=2217, help="Bind port for local RFC2217 TCP")
    p.add_argument("--path", default="/serial-relay", help="HTTP/WS base path")
    p.add_argument("--token", default="", help="Shared secret token (or env SERIAL_RELAY_TOKEN)")
    p.add_argument("-v", "--verbose", action="store_true")
    args = p.parse_args()

    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s [%(levelname)s] %(message)s",
    )
    try:
        asyncio.run(_amain(args))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
