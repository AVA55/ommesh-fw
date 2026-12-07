"""Standalone ARM ELF -> UF2 + MCRS-NRF trailer packager for Adafruit nRF52840 bootloaders.

Compatible with Promicro, LilyGO T-Echo, Heltec T114, Heltec T096, and Heltec MeshPocket.
"""
import argparse
import hashlib
import json
import struct
import zipfile

UF2_MAGIC_START0 = 0x0A324655
UF2_MAGIC_START1 = 0x9E5D5157
UF2_MAGIC_END = 0x0AB16F30
UF2_FLAG_FAMILY = 0x00002000
PAYLOAD = 256
NRF52840_FAMILY = 0xADA52840
TRAILER_MAGIC = b"MCRS-NRF"
NRF52840_CHIP = 0x52840
UF2_FLASH_END = 0xEA000
DFU_DEVICE_TYPE = 0x0052
DFU_SD_S140_6_1_1 = 0x00B6


def load_segments(path):
    data = open(path, "rb").read()
    assert data[:4] == b"\x7fELF" and data[4] == 1 and data[5] == 1, "Expected little-endian ELF32"
    (phoff,) = struct.unpack_from("<I", data, 28)
    phentsize, phnum = struct.unpack_from("<HH", data, 42)
    segs = []
    for i in range(phnum):
        p_type, p_offset, _vaddr, p_paddr, p_filesz = struct.unpack_from(
            "<IIIII", data, phoff + i * phentsize
        )
        if p_type == 1 and p_filesz:
            segs.append((p_paddr, data[p_offset : p_offset + p_filesz]))
    return sorted(segs)


def crc16(data, init=0xFFFF):
    """Nordic's crc16_compute (CRC-16/CCITT-FALSE), matching meshcore_rust/tools/uf2/elf2uf2.py."""
    crc = init
    for b in data:
        crc = ((crc >> 8) | (crc << 8)) & 0xFFFF
        crc ^= b
        crc ^= (crc & 0xFF) >> 4
        crc ^= (crc << 12) & 0xFFFF
        crc ^= ((crc & 0xFF) << 5) & 0xFFFF
    return crc


def flat_image(segments, chip=NRF52840_CHIP, zero_crc=False):
    start = segments[0][0]
    end = max(a + len(b) for a, b in segments)
    app = bytearray(b"\xff" * (end - start))
    for addr, blob in segments:
        app[addr - start : addr - start + len(blob)] = blob
    app += b"\xff" * (-len(app) % 4)
    if zero_crc:
        app_len = len(app) + 4
        hdr = TRAILER_MAGIC + struct.pack("<III", app_len, start, chip) + bytes(12)
        h_base = hashlib.sha256(app)
        crc_base = crc16(app)
        for nonce in range(1 << 20):
            pad = struct.pack("<I", nonce)
            h = h_base.copy()
            h.update(pad)
            trailer = hdr + h.digest()
            if crc16(pad + trailer, crc_base) == 0:
                return bytes(app + pad + trailer), start
        raise RuntimeError("failed to find zero-CRC padding nonce")
    trailer = (
        TRAILER_MAGIC
        + struct.pack("<III", len(app), start, chip)
        + bytes(12)
        + hashlib.sha256(app).digest()
    )
    return bytes(app + trailer), start


def to_uf2(regions, family):
    blocks = [
        (addr + i, data[i : i + PAYLOAD])
        for addr, data in regions
        for i in range(0, len(data), PAYLOAD)
    ]
    out = bytearray()
    for n, (addr, chunk) in enumerate(blocks):
        if addr >= UF2_FLASH_END:
            raise ValueError(f"Block address 0x{addr:X} exceeds Adafruit UF2 limit 0x{UF2_FLASH_END:X}")
        header = struct.pack(
            "<IIIIIIII",
            UF2_MAGIC_START0,
            UF2_MAGIC_START1,
            UF2_FLAG_FAMILY,
            addr,
            PAYLOAD,
            n,
            len(blocks),
            family,
        )
        out += header + bytes(chunk).ljust(476, b"\x00") + struct.pack("<I", UF2_MAGIC_END)
    return bytes(out)


def dfu_zip(path, image):
    """Write a deterministic legacy Nordic DFU package (dfu_version 0.5, S140 6.1.1)."""
    crc = crc16(image)
    init = struct.pack("<HHIHHH", DFU_DEVICE_TYPE, 0xFFFF, 0xFFFF_FFFF, 1, DFU_SD_S140_6_1_1, crc)
    manifest = {
        "manifest": {
            "application": {
                "bin_file": "firmware.bin",
                "dat_file": "firmware.dat",
                "init_packet_data": {
                    "application_version": 0xFFFF_FFFF,
                    "device_revision": 0xFFFF,
                    "device_type": DFU_DEVICE_TYPE,
                    "firmware_crc16": crc,
                    "softdevice_req": [DFU_SD_S140_6_1_1],
                },
            },
            "dfu_version": 0.5,
        }
    }
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for fname, payload in (
            ("firmware.bin", image),
            ("firmware.dat", init),
            ("manifest.json", json.dumps(manifest, indent=4).encode("utf-8")),
        ):
            zi = zipfile.ZipInfo(fname, date_time=(2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, payload)


def data_region(arg):
    path, _, addr = arg.rpartition("@")
    data = open(path, "rb").read()
    return int(addr, 0), data + b"\xff" * (-len(data) % PAYLOAD)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("elf")
    ap.add_argument("uf2")
    ap.add_argument("--bin", dest="bin_out")
    ap.add_argument("--dfu-zip", dest="dfu_zip", help="Also write legacy Nordic Serial/BLE DFU .zip")
    ap.add_argument("--family", type=lambda x: int(x, 0), default=NRF52840_FAMILY)
    ap.add_argument("--data", action="append", default=[], metavar="FILE@ADDR", help="Additional flash region for UF2")
    ap.add_argument("--zero-crc", action="store_true", help="Pad so Nordic CRC-16 of image == 0x0000")
    args = ap.parse_args()

    segs = load_segments(args.elf)
    assert segs, "No PT_LOAD segments in ELF"
    img, start = flat_image(segs, zero_crc=args.zero_crc)
    extra = [data_region(d) for d in args.data]
    uf2 = to_uf2([(start, img)] + extra, args.family)
    open(args.uf2, "wb").write(uf2)
    if args.bin_out:
        open(args.bin_out, "wb").write(img)
    if args.dfu_zip:
        dfu_zip(args.dfu_zip, img)


if __name__ == "__main__":
    main()
