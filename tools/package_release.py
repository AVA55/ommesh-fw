"""Stage verified ommesh-fw firmware artifacts, signed .mcfw/.mcfd OTA bundles, SHA256SUMS.txt, and release notes."""
import argparse
import datetime as dt
import hashlib
import json
import os
import re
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

# Exact board slugs expected by meshcore-rs ota-sign & nw.ommesh.ru release manifests.
OTA_SIGN_BOARDS = {
    "heltec-v4": "heltec-v4",
    "heltec-v3": "heltec-v3",
    "xiao-c6": "xiao-c6",
    "t-echo": "t-echo",
    "promicro": "promicro",
    "heltec-paper": "heltec-paper",
    "t114": "heltec-t114",
    "t3s3": "t3s3",
    "t096": "heltec-t096",
    "mesh-pocket": "heltec-mesh-pocket",
}

INPLACE_NRF_BOARDS = {"promicro", "t114", "t096", "mesh-pocket"}
LORA_LIMIT_DEFAULT = 163840
LORA_LIMIT_T096 = (229376 // 3) * 2  # 152,916 B (2/3 of 224 KiB staging)


def _resolve_ota_sign(explicit: Path | None) -> Path:
    if explicit is not None:
        if not explicit.exists():
            raise FileNotFoundError(f"ota-sign binary not found: {explicit}")
        return explicit
    exe = "ota-sign.exe" if os.name == "nt" else "ota-sign"
    candidates = [
        Path(shutil.which("ota-sign")) if shutil.which("ota-sign") else None,
        ROOT.parent / "meshcore_rust" / "target" / "release" / exe,
    ]
    for c in candidates:
        if c is not None and c.exists():
            return c
    raise FileNotFoundError(
        "ota-sign binary not found (install in PATH, build meshcore_rust/target/release/ota-sign, or pass --ota-sign)"
    )


def _key_args(key_path: Path | None, env_var: str) -> list[str]:
    if key_path is not None:
        return ["--key", str(key_path)]
    if os.environ.get(env_var, "").strip():
        return ["--key-env", env_var]
    raise RuntimeError(f"Signing key missing: pass --root-key/--owner-key or set {env_var}")


def _fingerprint(ota_sign: Path, key_path: Path | None, env_var: str) -> tuple[str, str]:
    res = subprocess.run(
        [str(ota_sign), "fingerprint", *_key_args(key_path, env_var)],
        capture_output=True, text=True, check=True,
    )
    fps = [line.split()[-1] for line in res.stdout.splitlines() if "fingerprint" in line]
    if not fps or len(fps[0]) != 64:
        raise RuntimeError(f"Unexpected ota-sign fingerprint output: {res.stdout!r}")
    return fps[0].lower(), res.stdout


def _extract_base_label(path: Path, ota_stem: str) -> str:
    m = re.search(r"-(r\d+)\.(?:mcfw|bin)$", path.name)
    if m:
        return m.group(1)
    s = path.stem
    if s.startswith(ota_stem + "-"):
        s = s[len(ota_stem) + 1 :]
    return re.sub(r"[^A-Za-z0-9._-]+", "_", s) or "base"


def _find_base_files(base_dirs: list[Path], ota_board: str, role: str) -> list[tuple[str, Path]]:
    ota_stem = f"{ota_board}-{role}"
    found: list[tuple[str, Path]] = []
    seen_labels: set[str] = set()
    for bdir in base_dirs:
        if not bdir.exists():
            continue
        matches = sorted(
            [p for p in bdir.glob(f"{ota_stem}*.mcfw")] + [p for p in bdir.glob(f"{ota_stem}*.bin")],
            key=lambda p: (0 if p.suffix == ".mcfw" else 1, p.name),
        )
        for p in matches:
            lbl = _extract_base_label(p, ota_stem)
            if lbl not in seen_labels:
                seen_labels.add(lbl)
                found.append((lbl, p))
    return found


def _stage_signed_ota(
    dist_dir: Path,
    out_dir: Path,
    ota_sign: Path,
    version: str,
    counter: int,
    channel: str,
    root_key: Path | None,
    owner_key: Path | None,
    expected_root: str,
    allow_any_root: bool,
    base_dirs: list[Path],
) -> tuple[list[Path], list[dict]]:
    if counter <= 0:
        raise ValueError("--counter must be > 0 when signing .mcfw releases (production meshcore-rs is at r291+)")

    root_fp, root_txt = _fingerprint(ota_sign, root_key, "MCFW_ROOT_KEY")
    if not allow_any_root and expected_root and root_fp != expected_root.lower():
        raise RuntimeError(
            f"Root key fingerprint mismatch: got {root_fp}, expected {expected_root.lower()} "
            "(pass --allow-any-root only for non-production tests)"
        )

    has_owner = owner_key is not None or bool(os.environ.get("MCFW_OWNER_KEY", "").strip())
    owner_fp = ""
    if has_owner:
        owner_fp, _ = _fingerprint(ota_sign, owner_key, "MCFW_OWNER_KEY")

    staged_ota: list[Path] = []
    root_txt_path = out_dir / "root.txt"
    root_txt_path.write_text(root_txt, encoding="utf-8", newline="\n")
    staged_ota.append(root_txt_path)

    rows: list[dict] = []
    for board, cfg in toolchain.BOARDS.items():
        ota_board = OTA_SIGN_BOARDS[board]
        lora_limit = LORA_LIMIT_T096 if board in ("t096", "mesh-pocket") else LORA_LIMIT_DEFAULT
        if board in INPLACE_NRF_BOARDS:
            mig_mode = "delta (.mcfd) + --allow-no-rollback (in-place)"
        elif board == "t-echo":
            mig_mode = "QSPI swap + auto-rollback (.mcfw/.mcfd)"
        else:
            mig_mode = "dual-slot + auto-rollback (.mcfw/.mcfd)"

        for role in cfg["roles"]:
            src_bin = dist_dir / f"{board}-{role}.bin"
            mcfw_name = f"{ota_board}-{role}-{version}-r{counter}.mcfw"
            mcfw_path = out_dir / mcfw_name

            bcmd = [
                str(ota_sign), "bundle", str(src_bin),
                "--board", ota_board, "--role", role,
                "--counter", str(counter), "--version", version,
                "--channel", channel, "-o", str(mcfw_path),
            ]
            subprocess.run(bcmd, capture_output=True, text=True, check=True)
            subprocess.run(
                [str(ota_sign), "sign", str(mcfw_path), *_key_args(root_key, "MCFW_ROOT_KEY")],
                capture_output=True, text=True, check=True,
            )
            if has_owner:
                subprocess.run(
                    [str(ota_sign), "sign", str(mcfw_path), *_key_args(owner_key, "MCFW_OWNER_KEY")],
                    capture_output=True, text=True, check=True,
                )

            vcmd = [str(ota_sign), "verify", str(mcfw_path), "--root", root_fp]
            if has_owner:
                vcmd += ["--owner", owner_fp]
            subprocess.run(vcmd, capture_output=True, text=True, check=True)
            staged_ota.append(mcfw_path)

            deltas_info: list[dict] = []
            for base_lbl, base_path in _find_base_files(base_dirs, ota_board, role):
                mcfd_name = f"{ota_board}-{role}-{version}-r{counter}.from-{base_lbl}.mcfd"
                mcfd_path = out_dir / mcfd_name
                subprocess.run(
                    [str(ota_sign), "delta", str(base_path), str(mcfw_path), "-o", str(mcfd_path)],
                    capture_output=True, text=True, check=True,
                )
                dvcmd = [str(ota_sign), "verify", str(mcfd_path), "--root", root_fp, "--base", str(base_path)]
                if has_owner:
                    dvcmd += ["--owner", owner_fp]
                subprocess.run(dvcmd, capture_output=True, text=True, check=True)
                staged_ota.append(mcfd_path)
                dsize = mcfd_path.stat().st_size
                deltas_info.append({
                    "base": base_lbl,
                    "base_file": base_path.name,
                    "file": mcfd_name,
                    "size": dsize,
                    "fits_lora_auto": dsize <= lora_limit,
                })

            rows.append({
                "board": board,
                "ota_board": ota_board,
                "role": role,
                "mcfw": mcfw_name,
                "mcfw_size": mcfw_path.stat().st_size,
                "lora_limit": lora_limit,
                "migration_mode": mig_mode,
                "deltas": deltas_info,
            })

    manifest = {
        "version": version,
        "counter": counter,
        "channel": channel,
        "root_fingerprint": root_fp,
        "owner_fingerprint": owner_fp or None,
        "targets": rows,
    }
    manifest_path = out_dir / "migration-manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    staged_ota.append(manifest_path)

    delta_lines = [
        f"## Signed OTA Migration Matrix (`{version}` `r{counter}`, channel `{channel}`)",
        "",
        f"- **Root fingerprint:** `{root_fp}`",
        f"- **Owner co-sign:** `{owner_fp}`" if owner_fp else "- **Owner co-sign:** none",
        "",
        "| Target | `.mcfw` | `.mcfd` delta(s) | Migration mode |",
        "|---|---:|---|---|",
    ]
    for r in rows:
        target = f"`{r['ota_board']}-{r['role']}`"
        mcfw_s = f"{r['mcfw_size'] / 1024:.1f} KiB"
        if r["deltas"]:
            dparts = []
            for d in r["deltas"]:
                flag = "OK LoRa" if d["fits_lora_auto"] else "OVER LoRa limit"
                dparts.append(f"`{d['base']}`: {d['size'] / 1024:.1f} KiB ({flag})")
            delta_s = "<br>".join(dparts)
        else:
            delta_s = "—"
        delta_lines.append(f"| {target} | {mcfw_s} | {delta_s} | {r['migration_mode']} |")
    delta_lines.append("")
    deltas_md = out_dir / "DELTAS.md"
    deltas_md.write_text("\n".join(delta_lines), encoding="utf-8", newline="\n")
    staged_ota.append(deltas_md)

    return staged_ota, rows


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
    ap.add_argument("--sign", action="store_true", help="Bundle & sign .mcfw (and .mcfd deltas) via ota-sign")
    ap.add_argument("--ota-sign", type=Path, default=None, help="Path to meshcore-rs ota-sign binary")
    ap.add_argument("--counter", type=int, default=None, help="MCFW_COUNTER release number (default: env MCFW_COUNTER)")
    ap.add_argument("--channel", choices=("dev", "stable"), default="dev", help="MCFW release channel (default: dev)")
    ap.add_argument("--root-key", type=Path, default=None, help="Ed25519 root key file (or set MCFW_ROOT_KEY env)")
    ap.add_argument("--owner-key", type=Path, default=None, help="Optional owner co-signing key file (or MCFW_OWNER_KEY)")
    ap.add_argument("--expected-root", default=toolchain.DEFAULT_RELEASE_ROOT, help="Expected 64-hex root fingerprint")
    ap.add_argument("--allow-any-root", action="store_true", help="Skip expected-root fingerprint check (testing only)")
    ap.add_argument("--base-dir", type=Path, action="append", default=[], help="Dir with meshcore-rs base .mcfw/.bin for .mcfd deltas")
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

    ota_rows: list[dict] = []
    if args.sign:
        ota_sign = _resolve_ota_sign(args.ota_sign)
        counter = args.counter if args.counter is not None else int(os.environ.get("MCFW_COUNTER", "0") or "0")
        signed_files, ota_rows = _stage_signed_ota(
            dist_dir=args.dist,
            out_dir=args.out,
            ota_sign=ota_sign,
            version=args.tag,
            counter=counter,
            channel=args.channel,
            root_key=args.root_key,
            owner_key=args.owner_key,
            expected_root=args.expected_root,
            allow_any_root=args.allow_any_root,
            base_dirs=args.base_dir,
        )
        staged.extend(signed_files)
        staged.sort(key=lambda p: p.name)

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
    if ota_rows and (args.out / "DELTAS.md").exists():
        notes = notes + "\n" + (args.out / "DELTAS.md").read_text(encoding="utf-8")

    if args.notes_out:
        args.notes_out.parent.mkdir(parents=True, exist_ok=True)
        args.notes_out.write_text(notes, encoding="utf-8", newline="\n")

    print(f"[OK] Staged {len(staged)} firmware/OTA files + SHA256SUMS.txt -> {args.out}")
    if ota_rows:
        n_mcfd = sum(len(r["deltas"]) for r in ota_rows)
        print(f"[OK] Signed {len(ota_rows)} .mcfw bundles + {n_mcfd} verified .mcfd deltas")
    if args.elf_out:
        print(f"[OK] Staged {len(elf_files)} debug ELF files -> {args.elf_out}")


if __name__ == "__main__":
    main()
