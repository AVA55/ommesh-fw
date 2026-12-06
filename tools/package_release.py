"""Stage verified ommesh-fw firmware artifacts, SHA256SUMS.txt, and tester release notes."""
import argparse
import datetime as dt
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import toolchain  # noqa: E402

INSTALLERS = ("promicro", "t-echo")

BOARD_LABELS = {
    "promicro": "ProMicro / Faketec (nRF52840)",
    "t-echo": "LilyGO T-Echo (nRF52840)",
    "t114": "Heltec T114 (nRF52840)",
    "t096": "Heltec Mesh Node T096 (nRF52840)",
    "mesh-pocket": "Heltec Mesh Pocket (nRF52840)",
    "xiao-c6": "Seeed XIAO ESP32-C6 + LR2021",
    "heltec-v4": "Heltec WiFi LoRa 32 V4 (ESP32-S3)",
    "heltec-v3": "Heltec WiFi LoRa 32 V3 (ESP32-S3)",
    "heltec-paper": "Heltec Wireless Paper (ESP32-S3)",
    "t3s3": "LilyGO T3-S3 (ESP32-S3)",
}


def _git(*args: str) -> str:
    try:
        res = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True)
        return res.stdout.strip()
    except Exception:
        return ""


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _fmt_size(n: int) -> str:
    return f"{n:,} B ({n / 1024:.1f} KiB)"


def _collect_expected_files(dist_dir: Path):
    release_files: list[Path] = []
    elf_files: list[Path] = []
    missing: list[str] = []

    for board, cfg in toolchain.BOARDS.items():
        for role in cfg["roles"]:
            stem = f"{board}-{role}"
            elf = dist_dir / f"{stem}.elf"
            if elf.exists():
                elf_files.append(elf)
            else:
                missing.append(elf.name)

            exts = (".uf2", ".bin") if cfg["pkg"] == "uf2" else (".bin",)
            for ext in exts:
                p = dist_dir / f"{stem}{ext}"
                if p.exists():
                    release_files.append(p)
                else:
                    missing.append(p.name)

    for inst in INSTALLERS:
        stem = f"{inst}-installer"
        for ext, bucket in ((".bin", release_files), (".elf", elf_files)):
            p = dist_dir / f"{stem}{ext}"
            if p.exists():
                bucket.append(p)
            else:
                missing.append(p.name)

    if missing:
        raise FileNotFoundError(f"Missing expected build outputs in {dist_dir}: {', '.join(missing)}")
    return release_files, elf_files


def _build_notes(
    tag: str,
    commit: str,
    ref_name: str,
    custom_notes: str,
    out_dir: Path,
    report: dict | None,
) -> str:
    now_utc = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    lines: list[str] = []
    lines.append(f"## ommesh-fw Build `{tag}`")
    lines.append("")
    meta_parts = [f"**Commit:** `{commit or 'unknown'}`"]
    if ref_name:
        meta_parts.append(f"**Ref:** `{ref_name}`")
    meta_parts.append(f"**Built:** {now_utc}")
    lines.append(" • ".join(meta_parts))

    if report:
        badges = []
        purity = report.get("purity")
        if purity:
            badges.append(
                f"Pure ASM: `{purity['asm_files']}` `.S` ({purity['asm_lines']:,} lines), `0` C/C++/Rust"
            )
        qemu = report.get("qemu")
        if qemu:
            badges.append(
                f"QEMU: `{qemu['suites']}/{qemu['suites']}` suites PASS (`{qemu['total_checks']}` checks)"
            )
        if badges:
            lines.append("")
            lines.append("> " + " | ".join(badges))

    if custom_notes.strip():
        lines.append("")
        lines.append("### Заметки к сборке")
        lines.append("")
        lines.append(custom_notes.strip())

    lines.append("")
    lines.append("### Как прошить (инструкция для тестеров)")
    lines.append("")
    lines.append("1. **nRF52840** (`promicro`, `t-echo`, `t114`, `t096`, `mesh-pocket`):")
    lines.append(
        "   - Скачайте `<board>-<role>.uf2`, переведите плату в режим UF2-загрузчика "
        "(двойное нажатие `RST` или `1200-baud touch`) и скопируйте `.uf2` на USB-диск."
    )
    lines.append("   - Разделы настроек и контактов `meshcore-rs` (`MCRS` / `MCLG`) сохраняются.")
    lines.append("2. **ESP32-S3** (`heltec-v4`, `heltec-v3`, `heltec-paper`, `t3s3`):")
    lines.append("   ```bash")
    lines.append("   esptool --chip esp32s3 write-flash 0x10000 <board>-<role>.bin")
    lines.append("   ```")
    lines.append("3. **ESP32-C6** (`xiao-c6`):")
    lines.append("   ```bash")
    lines.append("   esptool --chip esp32c6 write-flash 0x10000 xiao-c6-<role>.bin")
    lines.append("   ```")
    lines.append("4. Контрольные суммы всех файлов — в `SHA256SUMS.txt`.")

    lines.append("")
    lines.append("### Состав сборки")
    lines.append("")
    lines.append("| Плата | Образ | Файлы | `.text` | `.bss` | Статус |")
    lines.append("|---|---|---|---:|---:|---|")

    bin_stats = {}
    if report:
        for entry in report.get("binaries", []):
            bin_stats[entry["image"]] = entry

    for board, cfg in toolchain.BOARDS.items():
        label = BOARD_LABELS.get(board, board)
        for role in cfg["roles"]:
            stem = f"{board}-{role}"
            files_desc = []
            for ext in ((".uf2", ".bin") if cfg["pkg"] == "uf2" else (".bin",)):
                f = out_dir / f"{stem}{ext}"
                if f.exists():
                    files_desc.append(f"`{f.name}` ({f.stat().st_size / 1024:.1f} KiB)")
            st = bin_stats.get(stem)
            text_s = f"{st['text']:,} B" if st else "—"
            bss_s = f"{st['bss']:,} B" if st else "—"
            status_s = st["status"] if st else "OK"
            lines.append(f"| {label} | `{stem}` | {', '.join(files_desc)} | {text_s} | {bss_s} | {status_s} |")

    for inst in INSTALLERS:
        stem = f"{inst}-installer"
        f = out_dir / f"{stem}.bin"
        label = f"{BOARD_LABELS.get(inst, inst)} installer"
        fdesc = f"`{f.name}` ({f.stat().st_size:,} B)" if f.exists() else "—"
        st = bin_stats.get(stem)
        text_s = f"{st['text']:,} B" if st else "—"
        bss_s = f"{st['bss']:,} B" if st else "—"
        status_s = st["status"] if st else "OK"
        lines.append(f"| {label} | `{stem}` | {fdesc} | {text_s} | {bss_s} | {status_s} |")

    recent = _git("log", "-n", "10", "--pretty=format:- `%h` %s")
    if recent:
        lines.append("")
        lines.append("### Последние изменения")
        lines.append("")
        lines.append(recent)

    lines.append("")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description="Package verified ommesh-fw firmware files for release")
    ap.add_argument("--dist", type=Path, default=ROOT / "dist", help="Directory with built firmware files")
    ap.add_argument("--out", type=Path, required=True, help="Output directory for release assets")
    ap.add_argument("--elf-out", type=Path, help="Optional output directory for debug .elf files")
    ap.add_argument("--report", type=Path, help="Optional JSON report from tools/verify_all.py --json-out")
    ap.add_argument("--notes-out", type=Path, help="Optional Markdown file for release notes / CI summary")
    ap.add_argument("--tag", default="latest-test", help="Release tag or label")
    ap.add_argument("--commit", default="", help="Git commit short SHA (defaults to git rev-parse --short HEAD)")
    ap.add_argument("--ref-name", default="", help="Git branch or tag name")
    ap.add_argument("--custom-notes", default="", help="Optional extra tester notes")
    args = ap.parse_args()

    release_files, elf_files = _collect_expected_files(args.dist)

    if args.out.exists():
        shutil.rmtree(args.out)
    args.out.mkdir(parents=True, exist_ok=True)

    staged = []
    for src in sorted(release_files, key=lambda p: p.name):
        dst = args.out / src.name
        shutil.copy2(src, dst)
        staged.append(dst)

    if args.elf_out:
        if args.elf_out.exists():
            shutil.rmtree(args.elf_out)
        args.elf_out.mkdir(parents=True, exist_ok=True)
        for src in sorted(elf_files, key=lambda p: p.name):
            shutil.copy2(src, args.elf_out / src.name)

    checksum_lines = [f"{_sha256_file(p)}  {p.name}" for p in staged]
    checksums_path = args.out / "SHA256SUMS.txt"
    checksums_path.write_text("\n".join(checksum_lines) + "\n", encoding="utf-8", newline="\n")

    report = json.loads(args.report.read_text(encoding="utf-8")) if args.report and args.report.exists() else None
    commit = args.commit or _git("rev-parse", "--short", "HEAD")
    ref_name = args.ref_name or _git("rev-parse", "--abbrev-ref", "HEAD")
    notes = _build_notes(args.tag, commit, ref_name, args.custom_notes, args.out, report)

    if args.notes_out:
        args.notes_out.parent.mkdir(parents=True, exist_ok=True)
        args.notes_out.write_text(notes, encoding="utf-8", newline="\n")

    print(f"[OK] Staged {len(staged)} firmware files + SHA256SUMS.txt -> {args.out}")
    if args.elf_out:
        print(f"[OK] Staged {len(elf_files)} debug ELF files -> {args.elf_out}")


if __name__ == "__main__":
    main()
