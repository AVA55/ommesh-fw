"""Standalone ARM ELF -> UF2 + MCRS-NRF trailer packager for Adafruit nRF52840 bootloaders.

Compatible with Promicro, LilyGO T-Echo, Heltec T114, Heltec T096, and Heltec MeshPocket.
"""
import argparse
import hashlib
import struct

UF2_MAGIC_START0 = 0x0A324655
UF2_MAGIC_START1 = 0x9E5D5157
UF2_MAGIC_END = 0x0AB16F30
UF2_FLAG_FAMILY = 0x00002000
PAYLOAD = 256
NRF52840_FAMILY = 0xADA52840
TRAILER_MAGIC = b"MCRS-NRF"
NRF52840_CHIP = 0x52840
UF2_FLASH_END = 0xEA000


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


def flat_image(segments, chip=NRF52840_CHIP):
    start = segments[0][0]
    end = max(a + len(b) for a, b in segments)
    app = bytearray(b"\xff" * (end - start))
    for addr, blob in segments:
        app[addr - start : addr - start + len(blob)] = blob
    app += b"\xff" * (-len(app) % 4)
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("elf")
    ap.add_argument("uf2")
    ap.add_argument("--bin", dest="bin_out")
    ap.add_argument("--family", type=lambda x: int(x, 0), default=NRF52840_FAMILY)
    args = ap.parse_args()

    segs = load_segments(args.elf)
    assert segs, "No PT_LOAD segments in ELF"
    img, start = flat_image(segs)
    uf2 = to_uf2([(start, img)], args.family)
    open(args.uf2, "wb").write(uf2)
    if args.bin_out:
        open(args.bin_out, "wb").write(img)


if __name__ == "__main__":
    main()
