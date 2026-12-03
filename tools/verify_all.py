"""End-to-end verification suite for MeshCore Pure Assembly (meshcore_asm).

Verifies:
1. Source purity: 100% pure hand-written .S assembly in arch/ and boards/ (0 .c/.cpp/.rs files).
2. Live QEMU execution across all 3 ISAs (ARM Thumb-2, RISC-V RV32IMAC, Xtensa LX7):
   - Crypto engines against RFC 8032 / FIPS-197 / FIPS-180-4 / meshcore_rust vectors.
   - Integrated protocol + REAL crypto + radio driver (SX1262 / LR2021) suites.
3. Full 18-image build across all 10 hardware boards.
4. Binary image validation:
   - All 8 nRF52840 .uf2 images: UF2 headers, family 0xADA52840, base 0x26000, Cortex-M4
     vector table sanity, and MCRS-NRF trailer SHA-256 integrity.
   - All 10 ESP32-C6 / ESP32-S3 .bin images: `esptool image_info` checksum & SHA-256 validation.
   - All 8 Xtensa .elf images: zero unsupported `muluh`/`mulsh`/`quou`/`remu` opcodes.
"""
import hashlib
import re
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import toolchain  # noqa: E402


def check_source_purity():
    bad = []
    asm_files = []
    total_lines = 0
    for base in (ROOT / "arch", ROOT / "boards", ROOT / "tests"):
        for p in base.rglob("*"):
            if not p.is_file():
                continue
            if p.suffix.lower() in (".c", ".cc", ".cpp", ".h", ".rs"):
                bad.append(p)
            elif p.suffix == ".S":
                asm_files.append(p)
                total_lines += sum(1 for _ in p.open("r", encoding="utf-8", errors="ignore"))
    if bad:
        raise RuntimeError(f"Non-assembly source files found: {bad}")
    print(f"[PASS] Source purity: {len(asm_files)} pure .S files ({total_lines:,} lines), 0 C/C++/Rust files")


def run_qemu_suites():
    suites = [
        ("arm-crypto", "arm", [
            "arch/arm/crypto/sha256.S", "arch/arm/crypto/aes128.S",
            "arch/arm/crypto/sha512.S", "arch/arm/crypto/ed25519.S",
            "tests/arm/test_crypto.S",
        ]),
        ("arm-integrated", "arm", [
            "arch/arm/crypto/sha256.S", "arch/arm/crypto/aes128.S",
            "arch/arm/crypto/sha512.S", "arch/arm/crypto/ed25519.S",
            "arch/arm/core/packet.S", "arch/arm/core/advert.S",
            "arch/arm/core/radio_math.S", "arch/arm/core/mesh.S",
            "arch/arm/core/repeater.S", "arch/arm/core/companion.S",
            "arch/arm/radio/sx1262.S", "tests/arm/mock_hal.S",
            "tests/arm/test_protocol.S",
        ]),
        ("rv32-crypto", "rv32", [
            "arch/rv32/crypto/sha256.S", "arch/rv32/crypto/aes128.S",
            "arch/rv32/crypto/sha512.S", "arch/rv32/crypto/ed25519.S",
            "tests/rv32/test_crypto.S",
        ]),
        ("rv32-integrated", "rv32", [
            "arch/rv32/crypto/sha256.S", "arch/rv32/crypto/aes128.S",
            "arch/rv32/crypto/sha512.S", "arch/rv32/crypto/ed25519.S",
            "arch/rv32/core/packet.S", "arch/rv32/core/advert.S",
            "arch/rv32/core/radio_math.S", "arch/rv32/core/mesh.S",
            "arch/rv32/core/repeater.S", "arch/rv32/core/companion.S",
            "arch/rv32/radio/lr2021.S", "tests/rv32/mock_hal.S",
            "tests/rv32/test_protocol.S",
        ]),
        ("xtensa-crypto", "xtensa", [
            "arch/xtensa/crypto/sha256.S", "arch/xtensa/crypto/aes128.S",
            "arch/xtensa/crypto/sha512.S", "arch/xtensa/crypto/ed25519.S",
            "tests/xtensa/test_crypto.S",
        ]),
        ("xtensa-integrated", "xtensa", [
            "arch/xtensa/crypto/sha256.S", "arch/xtensa/crypto/aes128.S",
            "arch/xtensa/crypto/sha512.S", "arch/xtensa/crypto/ed25519.S",
            "arch/xtensa/core/packet.S", "arch/xtensa/core/advert.S",
            "arch/xtensa/core/radio_math.S", "arch/xtensa/core/mesh.S",
            "arch/xtensa/core/repeater.S", "arch/xtensa/core/companion.S",
            "arch/xtensa/radio/sx1262.S", "tests/xtensa/mock_hal.S",
            "tests/xtensa/test_protocol.S",
        ]),
    ]
    for name, arch, srcs in suites:
        out_elf = ROOT / "build" / "verify_all" / f"{name}.elf"
        cmd = [sys.executable, str(ROOT / "tools" / "toolchain.py"), "qemu", arch, *srcs, "--out", str(out_elf)]
        res = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr)
            raise RuntimeError(f"QEMU suite {name} failed (rc={res.returncode})")
        pass_lines = [l for l in res.stdout.splitlines() if "PASS" in l]
        print(f"[PASS] QEMU {name:<18} ({len(pass_lines)} pass lines, rc=0)")


def verify_uf2(path: Path):
    data = path.read_bytes()
    assert len(data) > 0 and len(data) % 512 == 0, f"{path}: invalid UF2 size"
    nblocks = len(data) // 512
    payload = bytearray()
    base_addr = None
    for idx in range(nblocks):
        blk = data[idx * 512 : (idx + 1) * 512]
        m0, m1, flags, addr, psz, bno, tot, fam = struct.unpack_from("<IIIIIIII", blk, 0)
        (mend,) = struct.unpack_from("<I", blk, 508)
        assert m0 == 0x0A324655 and m1 == 0x9E5D5157 and mend == 0x0AB16F30
        assert fam == 0xADA52840, f"{path}: wrong UF2 family 0x{fam:X}"
        assert bno == idx and tot == nblocks
        assert addr < 0xEA000, f"{path}: block exceeds Adafruit UF2 limit 0xEA000"
        if base_addr is None:
            base_addr = addr
        payload.extend(blk[32 : 32 + psz])
    assert base_addr == 0x26000, f"{path}: expected base 0x26000, got 0x{base_addr:X}"
    init_sp, reset_vec = struct.unpack_from("<II", payload, 0)
    assert 0x20004000 <= init_sp <= 0x20040000 and (init_sp & 7) == 0, f"{path}: bad SP 0x{init_sp:X}"
    assert (reset_vec & 1) == 1 and 0x26000 <= reset_vec < 0x8F000, f"{path}: bad Reset_Handler 0x{reset_vec:X}"
    # Verify MCRS-NRF trailer
    idx_magic = payload.rfind(b"MCRS-NRF")
    assert idx_magic > 0, f"{path}: missing MCRS-NRF trailer"
    app_len, load_addr, chip = struct.unpack_from("<III", payload, idx_magic + 8)
    expected_sha = bytes(payload[idx_magic + 32 : idx_magic + 64])
    actual_sha = hashlib.sha256(payload[:app_len]).digest()
    assert load_addr == 0x26000 and chip == 0x52840 and actual_sha == expected_sha, f"{path}: trailer SHA mismatch"
    return nblocks, app_len


def verify_esp_image(chip: str, bin_path: Path):
    res = subprocess.run(
        [toolchain.ESPTOOL, "--chip", chip, "image_info", str(bin_path)],
        capture_output=True, text=True, check=True,
    )
    out = res.stdout
    assert "(valid)" in out, f"{bin_path}: esptool did not confirm valid checksum/hash:\n{out}"
    m_entry = re.search(r"Entry point:\s+(0x[0-9a-fA-F]+)", out)
    return m_entry.group(1) if m_entry else "?"


def verify_xtensa_disasm(board: str, role: str):
    objdump = toolchain.XTENSA_BIN / "xtensa-esp32s3-elf-objdump.exe"
    obj_root = ROOT / "build" / f"{board}-{role}" / "obj"
    for obj in sorted(obj_root.rglob("*.o")):
        res = subprocess.run(
            [str(objdump), "-d", "-j", ".text", "-j", ".iram0.text", str(obj)],
            capture_output=True, text=True,
        )
        bad = re.findall(r"\t(muluh|mulsh|quou|remu)\b", res.stdout)
        assert not bad, f"{obj}: forbidden Xtensa opcodes found: {set(bad)}"


def parse_size(arch: str, elf_path: Path):
    txt = toolchain.size_elf(arch, elf_path)
    lines = [l.strip() for l in txt.splitlines() if l.strip()]
    parts = lines[-1].split()
    return int(parts[0]), int(parts[1]), int(parts[2])


def main():
    check_source_purity()
    run_qemu_suites()

    print("\n=== Building & validating all 18 firmware images across all 10 boards ===")
    rows = []
    for board, cfg in toolchain.BOARDS.items():
        arch = cfg["arch"]
        for role in cfg["roles"]:
            toolchain.build_board(board, role)
            elf = ROOT / "dist" / f"{board}-{role}.elf"
            text_b, data_b, bss_b = parse_size(arch, elf)
            if cfg["pkg"] == "uf2":
                uf2 = ROOT / "dist" / f"{board}-{role}.uf2"
                binf = ROOT / "dist" / f"{board}-{role}.bin"
                nblk, app_len = verify_uf2(uf2)
                detail = f"UF2 {nblk} blks, MCRS-NRF OK"
                pkg_sz = binf.stat().st_size
            else:
                binf = ROOT / "dist" / f"{board}-{role}.bin"
                entry = verify_esp_image(cfg["pkg"], binf)
                if arch == "xtensa":
                    verify_xtensa_disasm(board, role)
                detail = f"ESP {cfg['pkg']} entry={entry} valid"
                pkg_sz = binf.stat().st_size
            rows.append((f"{board}-{role}", arch, cfg["radio"], text_b, data_b, bss_b, pkg_sz, detail))

    print("\n=== FINAL VERIFIED FIRMWARE TABLE (18 images / 10 boards / 3 ISAs) ===")
    print(f"{'Image':<24} {'Arch':<7} {'Radio':<7} {'text':>7} {'data':>6} {'bss':>6} {'bin':>7}  Status")
    print("-" * 92)
    for img, arch, radio, t, d, b, sz, det in rows:
        print(f"{img:<24} {arch:<7} {radio:<7} {t:>7} {d:>6} {b:>6} {sz:>7}  {det}")
    print(f"\nALL {len(rows)} FIRMWARE IMAGES BUILT, PACKAGED, AND VERIFIED!")


if __name__ == "__main__":
    main()
