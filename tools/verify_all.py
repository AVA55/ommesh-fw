"""Full End-to-End Verification Suite for MeshCore-RS Pure Assembly (0.9.0-dev.28 Parity).

Verifies:
1. Firmware purity: 100% pure hand-written .S/.inc assembly across arch/, boards/, include/ (0 .c/.cpp/.rs).
2. All 21 live QEMU execution suites (7 unified freestanding C suites x 3 ISAs: ARM, RV32, Xtensa):
   - Crypto engine (SHA-256, HMAC-SHA256, SHA-512, AES-128, Ed25519 orlp, X25519 ECDH)
   - Integrated protocol + REAL crypto + radio driver (SX1262 / LR2021)
   - OTA engine (DEFLATE/zlib + zopfli, bsdiff40, Ed25519 MCFW, MCIP in-place + resume + rollback,
     OTA 0xF0..0xF6, #25/#29/#40/#47)
   - BLE LESC host stack (constant-time P-256, CMAC/f4/f5/f6/g2/ah, ATT NUS, SMP 20-round passkey + lockout)
   - Extended meshcore-rs & bug-fix parity (MCRS v3, 32-ACK, flood.guard, regions, Room, signed TimeSync,
     Bridge, MQTT/WS/JWT, safe storage/LittleFS/crash, LPP/sensors, coherent GPS #48, Russian UI,
     plus #20/#22/#23/#27/#28/#31/#32/#34/#37/#42/#43/#46/#49/#50/#52/#53/#54/#55/#57/#58/#59/#61/#62)
3. Full build & validation of all 18 firmware images across all 10 boards + 2 standalone nRF52840 installers:
   - 8 nRF52840 .uf2 images: UF2 headers, family 0xADA52840, base 0x26000, Cortex-M4 vector table,
     MCRS-NRF SHA-256 trailer, AND zero-CRC Nordic CRC-16 == 0x0000 (dev.23)!
   - 2 standalone pure-ASM nRF52840 installers: promicro @ 0xEA000 (< 12 KB), t-echo @ 0xED000 (< 12 KB)!
   - 10 ESP32-C6 / ESP32-S3 .bin images: `esptool image_info` valid checksum & SHA-256!
   - All Xtensa .o `.text`/`.iram0.text`: ZERO unsupported `muluh`/`mulsh`/`quou`/`remu` opcodes!
"""
import hashlib
import re
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import elf2uf2  # noqa: E402
import toolchain  # noqa: E402


def check_source_purity():
    bad = []
    asm_files = []
    inc_files = []
    ld_files = []
    fw_lines = 0
    inc_lines = 0
    for base in (ROOT / "arch", ROOT / "boards", ROOT / "include"):
        for p in base.rglob("*"):
            if not p.is_file():
                continue
            if p.suffix.lower() in (".c", ".cc", ".cpp", ".h", ".rs"):
                bad.append(p)
            elif p.suffix == ".S":
                asm_files.append(p)
                fw_lines += sum(1 for _ in p.open("r", encoding="utf-8", errors="ignore"))
            elif p.suffix == ".inc":
                inc_files.append(p)
                inc_lines += sum(1 for _ in p.open("r", encoding="utf-8", errors="ignore"))
            elif p.suffix == ".ld":
                ld_files.append(p)
    if bad:
        raise RuntimeError(f"Non-assembly source files found in firmware trees: {bad}")
    test_files = [p for p in (ROOT / "tests").rglob("*") if p.is_file() and p.suffix.lower() in (".c", ".h", ".S")]
    test_lines = sum(sum(1 for _ in p.open("r", encoding="utf-8", errors="ignore")) for p in test_files)
    print(
        f"[PASS] Firmware purity: {len(asm_files)} pure .S files ({fw_lines:,} lines) "
        f"+ {len(inc_files)} shared .inc ({inc_lines:,} lines) + {len(ld_files)} .ld, "
        f"0 C/C++/Rust in firmware | Unified tests: {len(test_files)} files ({test_lines:,} lines)"
    )


def run_qemu_suites():
    suites = []
    for arch in ("arm", "rv32", "xtensa"):
        radio = f"arch/{arch}/radio/lr2021.S" if arch == "rv32" else f"arch/{arch}/radio/sx1262.S"
        crt = [f"tests/crt0_{arch}.S", "tests/test_runtime.c"]
        crypto = [
            f"arch/{arch}/crypto/sha256.S", f"arch/{arch}/crypto/aes128.S",
            f"arch/{arch}/crypto/sha512.S", f"arch/{arch}/crypto/ed25519.S",
        ]
        core = [
            f"arch/{arch}/core/packet.S", f"arch/{arch}/core/advert.S",
            f"arch/{arch}/core/radio_math.S", f"arch/{arch}/core/mesh.S",
            f"arch/{arch}/core/repeater.S", f"arch/{arch}/core/companion.S",
        ]
        ota = [
            f"arch/{arch}/ota/inflate.S", f"arch/{arch}/ota/release.S",
            f"arch/{arch}/ota/inplace.S", f"arch/{arch}/ota/ota.S",
        ]
        ble_crypto = [f"arch/{arch}/crypto/aes128.S"]
        if arch == "xtensa":
            ble_crypto.insert(0, f"arch/{arch}/crypto/sha256.S")
        suites += [
            (f"{arch}-crypto", arch, [*crypto, *crt, "tests/test_crypto.c"]),
            (f"{arch}-protocol", arch, [
                *crypto, *core, f"arch/{arch}/proto/mcrs_ext.S", radio,
                *crt, "tests/mock_hal.c", "tests/test_protocol.c",
            ]),
            (f"{arch}-ota", arch, [*crypto, *ota, *crt, "tests/test_ota.c"]),
            (f"{arch}-ble", arch, [
                *ble_crypto,
                f"arch/{arch}/ble/p256.S", f"arch/{arch}/ble/ble_crypto.S", f"arch/{arch}/ble/att_smp.S",
                *crt, "tests/test_ble.c",
            ]),
            (f"{arch}-rs-ext", arch, [
                *crypto, *core,
                f"arch/{arch}/proto/mcrs_ext.S", f"arch/{arch}/proto/region_room.S",
                f"arch/{arch}/proto/storage_fs.S", f"arch/{arch}/proto/sensors_gps_ui.S",
                *crt, "tests/test_rs_ext.c",
            ]),
            (f"{arch}-proto-parity", arch, [
                *crypto, *core,
                f"arch/{arch}/proto/mcrs_ext.S", f"arch/{arch}/proto/region_room.S",
                f"arch/{arch}/proto/storage_fs.S", *ota, radio,
                *crt, "tests/mock_hal.c", "tests/test_proto_parity.c",
            ]),
            (f"{arch}-ui-ota", arch, [
                f"arch/{arch}/proto/sensors_gps_ui.S",
                *crt, "tests/test_ui_ota.c",
            ]),
        ]
    total_pass = 0
    for name, arch, srcs in suites:
        out_elf = ROOT / "build" / "verify_all" / name / f"{name}.elf"
        cmd = [sys.executable, str(ROOT / "tools" / "toolchain.py"), "qemu", arch, *srcs, "--out", str(out_elf)]
        res = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
        if res.returncode != 0:
            print(f"=== FAILED {name} ===")
            print(res.stdout)
            print(res.stderr)
            raise RuntimeError(f"QEMU suite {name} failed (rc={res.returncode})")
        pass_lines = [l for l in res.stdout.splitlines() if "PASS" in l and "===" not in l and "ALL " not in l]
        total_pass += len(pass_lines)
        print(f"[PASS] QEMU {name:<16} ({len(pass_lines):>2} checks PASS, rc=0)")
    print(f"[PASS] ALL {len(suites)} LIVE QEMU SUITES PASSED ({total_pass} individual checks)")


def verify_uf2(uf2_path: Path, bin_path: Path):
    data = uf2_path.read_bytes()
    assert len(data) > 0 and len(data) % 512 == 0, f"{uf2_path}: invalid UF2 size"
    nblocks = len(data) // 512
    payload = bytearray()
    base_addr = None
    for idx in range(nblocks):
        blk = data[idx * 512 : (idx + 1) * 512]
        m0, m1, flags, addr, psz, bno, tot, fam = struct.unpack_from("<IIIIIIII", blk, 0)
        (mend,) = struct.unpack_from("<I", blk, 508)
        assert m0 == 0x0A324655 and m1 == 0x9E5D5157 and mend == 0x0AB16F30
        assert fam == 0xADA52840, f"{uf2_path}: wrong UF2 family 0x{fam:X}"
        assert bno == idx and tot == nblocks
        assert addr < 0xEA000, f"{uf2_path}: block exceeds Adafruit UF2 limit 0xEA000"
        if base_addr is None:
            base_addr = addr
        payload.extend(blk[32 : 32 + psz])
    assert base_addr == 0x26000, f"{uf2_path}: expected base 0x26000, got 0x{base_addr:X}"
    init_sp, reset_vec = struct.unpack_from("<II", payload, 0)
    assert 0x20004000 <= init_sp <= 0x20040000 and (init_sp & 7) == 0, f"{uf2_path}: bad SP 0x{init_sp:X}"
    assert (reset_vec & 1) == 1 and 0x26000 <= reset_vec < 0x8F000, f"{uf2_path}: bad Reset_Handler 0x{reset_vec:X}"
    bin_bytes = bin_path.read_bytes()
    assert elf2uf2.crc16(bin_bytes) == 0, f"{bin_path}: zero-CRC Nordic CRC-16 check failed"
    idx_magic = bin_bytes.rfind(b"MCRS-NRF")
    assert idx_magic > 0, f"{bin_path}: missing MCRS-NRF trailer"
    app_len, load_addr, chip = struct.unpack_from("<III", bin_bytes, idx_magic + 8)
    expected_sha = bin_bytes[idx_magic + 32 : idx_magic + 64]
    actual_sha = hashlib.sha256(bin_bytes[:app_len]).digest()
    assert load_addr == 0x26000 and chip == 0x52840 and actual_sha == expected_sha, f"{bin_path}: trailer SHA mismatch"
    return nblocks, app_len


def verify_esp_image(chip: str, bin_path: Path):
    res = subprocess.run(
        [toolchain.ESPTOOL, "--chip", chip, "image_info", str(bin_path)],
        capture_output=True, text=True, check=True,
    )
    out = res.stdout
    assert "(valid)" in out, f"{bin_path}: esptool did not confirm valid checksum/hash:\n{out}"
    m_entry = re.search(r"Entry point:\s*(0x[0-9a-fA-F]+)", out, re.IGNORECASE)
    return m_entry.group(1) if m_entry else "valid"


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


def verify_installer(board: str, expected_base: int):
    bin_path = toolchain.build_installer(board)
    assert bin_path and bin_path.exists(), f"{board}-installer failed to build"
    data = bin_path.read_bytes()
    assert 100 < len(data) <= 12288, f"{board}-installer size {len(data)} out of 12 KiB budget"
    init_sp, reset_vec = struct.unpack_from("<II", data, 0)
    assert 0x20000000 < init_sp <= 0x20040000 and (init_sp & 7) == 0
    assert (reset_vec & 1) == 1 and expected_base <= reset_vec < expected_base + 12288
    elf = ROOT / "dist" / f"{board}-installer.elf"
    t, d, b = parse_size("arm", elf)
    return t, d, b, len(data), f"ARM @0x{expected_base:X} ({len(data)}B / 12KB OK)"


REQUIRED_LIVE_SYMBOLS = (
    "mc_sha256",
    "mc_aes128_encrypt_block",
    "mc_ed25519_sign",
    "mc_ed25519_verify",
    "mc_ed25519_key_exchange",
    "mc_ota_handle_req",
    "mc_zlib_decompress",
    "mc_release_verify_envelope",
    "mc_inplace_build_plan",
    "mc_p256_ecdh",
    "mc_ble_handle_att",
    "mc_ble_handle_smp",
    "mc_mcrs_handle_cmd",
    "mc_timesync_verify_token",
    "mc_gps_parse_nmea",
    "mc_ui_render",
)


def verify_live_symbols(arch: str, elf_path: Path):
    nm_tool = (
        toolchain.XTENSA_BIN / "xtensa-esp32s3-elf-nm.exe"
        if arch == "xtensa"
        else toolchain.LLVM_BIN / "llvm-nm.exe"
    )
    res = subprocess.run([str(nm_tool), "--defined-only", str(elf_path)], capture_output=True, text=True, check=True)
    defined = set()
    for line in res.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 3:
            defined.add(parts[2])
    missing = [s for s in REQUIRED_LIVE_SYMBOLS if s not in defined]
    assert not missing, f"{elf_path}: missing live Phase 2 symbols (GC'd?): {missing}"


def parse_size(arch: str, elf_path: Path):
    txt = toolchain.size_elf(arch, elf_path)
    lines = [l.strip() for l in txt.splitlines() if l.strip()]
    parts = lines[-1].split()
    return int(parts[0]), int(parts[1]), int(parts[2])


def main():
    check_source_purity()
    run_qemu_suites()

    print("\n=== Building & validating all 18 firmware images + 2 standalone installers ===")
    rows = []
    for board, cfg in toolchain.BOARDS.items():
        arch = cfg["arch"]
        for role in cfg["roles"]:
            toolchain.build_board(board, role)
            elf = ROOT / "dist" / f"{board}-{role}.elf"
            verify_live_symbols(arch, elf)
            text_b, data_b, bss_b = parse_size(arch, elf)
            if cfg["pkg"] == "uf2":
                uf2 = ROOT / "dist" / f"{board}-{role}.uf2"
                binf = ROOT / "dist" / f"{board}-{role}.bin"
                nblk, app_len = verify_uf2(uf2, binf)
                detail = f"UF2 {nblk} blks, CRC16=0, MCRS-NRF OK"
                pkg_sz = binf.stat().st_size
            else:
                binf = ROOT / "dist" / f"{board}-{role}.bin"
                entry = verify_esp_image(cfg["pkg"], binf)
                if arch == "xtensa":
                    verify_xtensa_disasm(board, role)
                detail = f"ESP {cfg['pkg']} entry={entry} valid"
                pkg_sz = binf.stat().st_size
            rows.append((f"{board}-{role}", arch, cfg["radio"], text_b, data_b, bss_b, pkg_sz, detail))

    for inst_board, base in (("promicro", 0xEA000), ("t-echo", 0xED000)):
        t, d, b, sz, det = verify_installer(inst_board, base)
        rows.append((f"{inst_board}-installer", "arm", "nvmc", t, d, b, sz, det))

    print("\n=== FINAL VERIFIED MESHCORE-RS PURE ASM MATRIX (20 binaries / 10 boards / 3 ISAs) ===")
    print(f"{'Image':<24} {'Arch':<7} {'Radio':<7} {'text':>7} {'data':>6} {'bss':>6} {'bin':>7}  Status")
    print("-" * 100)
    for img, arch, radio, t, d, b, sz, det in rows:
        print(f"{img:<24} {arch:<7} {radio:<7} {t:>7} {d:>6} {b:>6} {sz:>7}  {det}")
    print(f"\nALL {len(rows)} BINARIES BUILT, PACKAGED, AND VERIFIED!")


if __name__ == "__main__":
    main()
