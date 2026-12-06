"""Unified assembler, linker, QEMU runner, and firmware packager for meshcore_asm.

Supports all 3 architectures (ARM Thumb-2, RISC-V RV32IMAC, Xtensa ESP32-S3) and all 10 boards.
"""
import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
EXE = ".exe" if IS_WINDOWS else ""


def _resolve_tool(name: str, env_dir: str, win_fallback: Path | None = None, aliases=()) -> Path:
    custom_dir = os.environ.get(env_dir)
    candidates = (name, *aliases)
    if custom_dir:
        base = Path(custom_dir)
        for cand in candidates:
            p = base / f"{cand}{EXE}"
            if p.exists():
                return p
    if IS_WINDOWS and win_fallback is not None:
        for cand in candidates:
            p = win_fallback / f"{cand}{EXE}"
            if p.exists():
                return p
    for cand in candidates:
        found = shutil.which(cand)
        if found:
            return Path(found)
    if win_fallback is not None and IS_WINDOWS:
        return win_fallback / f"{name}{EXE}"
    return Path(name)


_WIN_LLVM_BIN = Path(r"C:\Program Files\LLVM\bin")
_WIN_XTENSA_BIN = Path(r"C:\Users\cmake\.rustup\toolchains\esp\xtensa-esp-elf\bin")

LLVM_CLANG = _resolve_tool("clang", "LLVM_BIN", _WIN_LLVM_BIN)
LLVM_BIN = Path(os.environ.get("LLVM_BIN") or (LLVM_CLANG.parent if LLVM_CLANG.is_absolute() else _WIN_LLVM_BIN))
LLVM_OBJCOPY = _resolve_tool("llvm-objcopy", "LLVM_BIN", _WIN_LLVM_BIN)
LLVM_SIZE = _resolve_tool("llvm-size", "LLVM_BIN", _WIN_LLVM_BIN)
LLVM_NM = _resolve_tool("llvm-nm", "LLVM_BIN", _WIN_LLVM_BIN)
LD_LLD = _resolve_tool("ld.lld", "LLVM_BIN", _WIN_LLVM_BIN)

XTENSA_GCC = _resolve_tool("xtensa-esp32s3-elf-gcc", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_BIN = Path(os.environ.get("XTENSA_BIN") or (XTENSA_GCC.parent if XTENSA_GCC.is_absolute() else _WIN_XTENSA_BIN))
XTENSA_ESP32_GCC = _resolve_tool("xtensa-esp32-elf-gcc", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_LD = _resolve_tool("xtensa-esp32s3-elf-ld", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_OBJCOPY = _resolve_tool("xtensa-esp32s3-elf-objcopy", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_OBJDUMP = _resolve_tool("xtensa-esp32s3-elf-objdump", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_NM = _resolve_tool("xtensa-esp32s3-elf-nm", "XTENSA_BIN", _WIN_XTENSA_BIN)
XTENSA_SIZE = _resolve_tool("xtensa-esp32s3-elf-size", "XTENSA_BIN", _WIN_XTENSA_BIN)

ESPTOOL = (
    os.environ.get("ESPTOOL")
    or shutil.which("esptool")
    or shutil.which("esptool.py")
    or (r"C:\tools\reticulum\venv\Scripts\esptool.exe" if IS_WINDOWS else "esptool")
)


def run(cmd, cwd=None, check=True):
    res = subprocess.run([str(c) for c in cmd], cwd=cwd)
    if check and res.returncode != 0:
        raise SystemExit(res.returncode)
    return res.returncode


def win_to_wsl(p: Path) -> str:
    s = str(p.resolve())
    drive = s[0].lower()
    rest = s[2:].replace("\\", "/")
    return f"/mnt/{drive}{rest}"


def compile_c(arch: str, src: Path, obj: Path, defines=None):
    """Compile a freestanding C test harness source for QEMU verification."""
    obj.parent.mkdir(parents=True, exist_ok=True)
    inc = [f"-I{ROOT / 'include'}", f"-I{ROOT / 'tests'}"]
    common = [
        "-ffreestanding",
        "-nostdlib",
        "-fno-builtin",
        "-fno-stack-protector",
        "-ffunction-sections",
        "-fdata-sections",
        "-Os",
        f"-DARCH_{arch.upper()}=1",
        *inc,
        *[f"-D{d}" for d in (defines or [])],
    ]
    if arch == "arm":
        cmd = [
            LLVM_CLANG,
            "--target=thumbv7em-none-eabihf",
            "-mcpu=cortex-m4",
            "-mthumb",
            *common,
            "-c",
            src,
            "-o",
            obj,
        ]
    elif arch == "rv32":
        cmd = [
            LLVM_CLANG,
            "--target=riscv32-unknown-none-elf",
            "-march=rv32imac",
            "-mabi=ilp32",
            *common,
            "-c",
            src,
            "-o",
            obj,
        ]
    elif arch == "xtensa":
        # Use LX6 (esp32) GCC for QEMU C test harness so compiler never emits
        # ESP32-S3-only opcodes (e.g. salt/saltu) absent on qemu-xtensa dc232b.
        cmd = [
            XTENSA_ESP32_GCC,
            *common,
            "-c",
            src,
            "-o",
            obj,
        ]
    else:
        raise ValueError(f"Unknown arch: {arch}")
    run(cmd)


_BUILD_COMMIT = None


def _get_build_commit() -> str:
    global _BUILD_COMMIT
    if _BUILD_COMMIT is None:
        try:
            sha = subprocess.check_output(
                ["git", "rev-parse", "--short=7", "HEAD"],
                cwd=str(ROOT),
                stderr=subprocess.DEVNULL,
                text=True,
            ).strip()
            _BUILD_COMMIT = sha if sha else "dev"
        except Exception:
            _BUILD_COMMIT = "dev"
    return _BUILD_COMMIT


def assemble(arch: str, src: Path, obj: Path, defines=None):
    obj.parent.mkdir(parents=True, exist_ok=True)
    inc = [f"-I{ROOT / 'include'}", f"-I{src.parent}"]
    defs = [f'-DOMMESH_BUILD_COMMIT="{_get_build_commit()}"']
    defs += [f"-D{d}" for d in (defines or [])]
    if arch == "arm":
        cmd = [
            LLVM_CLANG,
            "--target=thumbv7em-none-eabihf",
            "-mcpu=cortex-m4",
            "-mthumb",
            *inc,
            *defs,
            "-c",
            src,
            "-o",
            obj,
        ]
    elif arch == "rv32":
        cmd = [
            LLVM_CLANG,
            "--target=riscv32-unknown-none-elf",
            "-march=rv32imac",
            "-mabi=ilp32",
            *inc,
            *defs,
            "-c",
            src,
            "-o",
            obj,
        ]
    elif arch == "xtensa":
        cmd = [
            XTENSA_GCC,
            *inc,
            *defs,
            "-c",
            src,
            "-o",
            obj,
        ]
    else:
        raise ValueError(f"Unknown arch: {arch}")
    run(cmd)


def link_elf(arch: str, objs, elf: Path, ld_script: Path = None, entry: str = None):
    elf.parent.mkdir(parents=True, exist_ok=True)
    ld_common = ROOT / "boards" / "common"
    if arch in ("arm", "rv32"):
        cmd = [LD_LLD, "--gc-sections"]
        if ld_script:
            cmd += [f"-L{ld_common}", "-T", ld_script]
        if entry:
            cmd += ["-e", entry]
        cmd += [*objs, "-o", elf]
    elif arch == "xtensa":
        cmd = [XTENSA_LD, "--gc-sections"]
        if ld_script:
            cmd += [f"-L{ld_common}", "-T", ld_script]
        if entry:
            cmd += ["-e", entry]
        cmd += [*objs, "-o", elf]
    else:
        raise ValueError(f"Unknown arch: {arch}")
    run(cmd)


def _qemu_bin(target: str) -> str:
    return shutil.which(f"qemu-{target}-static") or shutil.which(f"qemu-{target}") or f"qemu-{target}-static"


def run_qemu(arch: str, elf: Path) -> int:
    if IS_WINDOWS:
        wsl_elf = win_to_wsl(elf)
        if arch == "arm":
            qcmd = ["wsl", "-d", "Ubuntu", "--", "qemu-arm-static", wsl_elf]
        elif arch == "rv32":
            qcmd = ["wsl", "-d", "Ubuntu", "--", "qemu-riscv32-static", wsl_elf]
        elif arch == "xtensa":
            qcmd = ["wsl", "-d", "Ubuntu", "--", "qemu-xtensa-static", "-cpu", "dc232b", wsl_elf]
        else:
            raise ValueError(f"Unknown arch: {arch}")
    else:
        elf_str = str(elf.resolve())
        if arch == "arm":
            qcmd = [_qemu_bin("arm"), elf_str]
        elif arch == "rv32":
            qcmd = [_qemu_bin("riscv32"), elf_str]
        elif arch == "xtensa":
            qcmd = [_qemu_bin("xtensa"), "-cpu", "dc232b", elf_str]
        else:
            raise ValueError(f"Unknown arch: {arch}")
    return run(qcmd, check=False)


def size_elf(arch: str, elf: Path) -> str:
    tool = XTENSA_SIZE if arch == "xtensa" else LLVM_SIZE
    res = subprocess.run([str(tool), str(elf)], capture_output=True, text=True, check=True)
    return res.stdout.strip()


def package_uf2(elf: Path, uf2_path: Path, bin_path: Path = None, zero_crc: bool = True):
    uf2_path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [sys.executable, ROOT / "tools" / "elf2uf2.py", elf, uf2_path]
    if bin_path:
        cmd += ["--bin", bin_path]
    if zero_crc:
        cmd += ["--zero-crc"]
    run(cmd)


def package_esp_bin(chip: str, elf: Path, bin_path: Path, flash_size: str = "4MB"):
    bin_path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        ESPTOOL, "--chip", chip, "elf2image",
        "--flash_mode", "dio",
        "--flash_freq", "40m",
        "--flash_size", flash_size,
        "--output", bin_path, elf,
    ]
    run(cmd)


BOARDS = {
    "promicro":     {"arch": "arm",    "mcu": "nrf52840", "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "uf2"},
    "t-echo":       {"arch": "arm",    "mcu": "nrf52840", "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "uf2"},
    "t114":         {"arch": "arm",    "mcu": "nrf52840", "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "uf2"},
    "t096":         {"arch": "arm",    "mcu": "nrf52840", "radio": "sx1262", "roles": ["companion"],             "pkg": "uf2"},
    "mesh-pocket":  {"arch": "arm",    "mcu": "nrf52840", "radio": "sx1262", "roles": ["companion"],             "pkg": "uf2"},
    "xiao-c6":      {"arch": "rv32",   "mcu": "esp32c6",  "radio": "lr2021", "roles": ["repeater", "companion"], "pkg": "esp32c6", "flash_size": "4MB"},
    "heltec-v4":    {"arch": "xtensa", "mcu": "esp32s3",  "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "esp32s3", "flash_size": "16MB"},
    "heltec-v3":    {"arch": "xtensa", "mcu": "esp32s3",  "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "esp32s3", "flash_size": "8MB"},
    "heltec-paper": {"arch": "xtensa", "mcu": "esp32s3",  "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "esp32s3", "flash_size": "8MB"},
    "t3s3":         {"arch": "xtensa", "mcu": "esp32s3",  "radio": "sx1262", "roles": ["repeater", "companion"], "pkg": "esp32s3", "flash_size": "4MB"},
}


def list_arch_sources(arch: str, sub: str):
    d = ROOT / "arch" / arch / sub
    return sorted(d.glob("*.S")) if d.exists() else []


def collect_board_sources(board: str, role: str):
    cfg = BOARDS[board]
    arch = cfg["arch"]
    arch_dir = ROOT / "arch" / arch
    srcs = []
    subs = ("crypto", "core", "ota", "ble", "proto", "hal") if arch == "arm" else ("crypto", "core", "ota", "ble", "proto", "net", "hal")
    for sub in subs:
        srcs.extend(list_arch_sources(arch, sub))
    radio_file = arch_dir / "radio" / f"{cfg['radio']}.S"
    if radio_file.exists():
        srcs.append(radio_file)
    app_common = arch_dir / "app" / "app_common.S"
    if app_common.exists():
        srcs.append(app_common)
    app_file = arch_dir / "app" / f"app_{role}.S"
    if app_file.exists():
        srcs.append(app_file)
    board_dir = ROOT / "boards" / board
    if board_dir.exists():
        for f in sorted(board_dir.glob("*.S")):
            if f.name != "installer.S":
                srcs.append(f)
    return srcs


def build_installer(board: str, quiet: bool = False):
    """Build standalone pure-ASM nRF52840 OTA installer (promicro @ 0xEA000, t-echo @ 0xED000)."""
    inst_src = ROOT / "boards" / board / "installer.S"
    inst_ld = ROOT / "boards" / board / "installer.ld"
    if not inst_src.exists() or not inst_ld.exists():
        return None
    out_dir = ROOT / "build" / f"{board}-installer"
    dist_dir = ROOT / "dist"
    dist_dir.mkdir(parents=True, exist_ok=True)
    obj = out_dir / "installer.o"
    assemble("arm", inst_src, obj, defines=[f"TARGET_BOARD_{board.upper().replace('-', '_')}=1"])
    elf = dist_dir / f"{board}-installer.elf"
    link_elf("arm", [obj], elf, ld_script=inst_ld)
    bin_path = dist_dir / f"{board}-installer.bin"
    run([LLVM_OBJCOPY, "-O", "binary", elf, bin_path])
    if not quiet:
        print(f"[OK] {board}-installer (arm):")
        print(size_elf("arm", elf))
    return bin_path


def build_board(board: str, role: str, quiet: bool = False):
    cfg = BOARDS[board]
    arch = cfg["arch"]
    out_dir = ROOT / "build" / f"{board}-{role}"
    dist_dir = ROOT / "dist"
    dist_dir.mkdir(parents=True, exist_ok=True)

    srcs = collect_board_sources(board, role)
    if not srcs:
        raise RuntimeError(f"No assembly sources found for {board}-{role}")

    role_macro = f"ROLE_{role.upper()}=1"
    board_macro = f"TARGET_BOARD_{board.upper().replace('-', '_')}=1"
    obj_root = out_dir / "obj"
    if obj_root.exists():
        shutil.rmtree(obj_root)
    objs = []
    for s in srcs:
        rel = s.relative_to(ROOT).with_suffix(".o")
        obj = obj_root / rel
        assemble(arch, s, obj, defines=[role_macro, board_macro])
        objs.append(obj)

    ld_script = ROOT / "boards" / board / "linker.ld"
    if not ld_script.exists():
        ld_script = ROOT / "arch" / arch / "hal" / "linker.ld"
    elf = dist_dir / f"{board}-{role}.elf"
    link_elf(arch, objs, elf, ld_script=ld_script)

    if cfg["pkg"] == "uf2":
        package_uf2(elf, dist_dir / f"{board}-{role}.uf2", dist_dir / f"{board}-{role}.bin")
    else:
        package_esp_bin(cfg["pkg"], elf, dist_dir / f"{board}-{role}.bin", cfg.get("flash_size", "4MB"))

    if not quiet:
        print(f"[OK] {board}-{role} ({arch}):")
        print(size_elf(arch, elf))


def main():
    ap = argparse.ArgumentParser(description="ommesh-fw build & QEMU runner")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_build = sub.add_parser("build", help="Build one or all board images")
    p_build.add_argument("--board", default="all", help="Board name or 'all'")
    p_build.add_argument("--role", default="all", help="repeater, companion, or 'all'")

    p_qemu = sub.add_parser("qemu", help="Assemble, link and run a QEMU test ELF")
    p_qemu.add_argument("arch", choices=["arm", "rv32", "xtensa"])
    p_qemu.add_argument("sources", nargs="+", type=Path)
    p_qemu.add_argument("--out", type=Path, default=None)

    args = ap.parse_args()
    if args.cmd == "build":
        targets = list(BOARDS.keys()) if args.board == "all" else [args.board]
        for b in targets:
            roles = BOARDS[b]["roles"] if args.role == "all" else [args.role]
            for r in roles:
                if r in BOARDS[b]["roles"]:
                    build_board(b, r)
        if args.board == "all":
            for inst_board in ("promicro", "t-echo"):
                build_installer(inst_board)
    elif args.cmd == "qemu":
        out_dir = args.out.parent if args.out else (ROOT / "build" / f"test_{args.arch}_{os.getpid()}")
        out_dir.mkdir(parents=True, exist_ok=True)
        objs = []
        for idx, s in enumerate(args.sources):
            src_path = s.resolve()
            obj = out_dir / f"{idx}_{s.stem}.o"
            if src_path.suffix.lower() == ".c":
                compile_c(args.arch, src_path, obj)
            else:
                assemble(args.arch, src_path, obj)
            objs.append(obj)
        elf = args.out or (out_dir / "test.elf")
        link_elf(args.arch, objs, elf, entry="_start")
        rc = run_qemu(args.arch, elf)
        sys.exit(rc)


if __name__ == "__main__":
    main()
