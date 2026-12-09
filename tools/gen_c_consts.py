"""Generate tests/mc_consts.h directly from include/*.inc (Single Source of Truth)."""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
INC_FILES = [
    "meshcore_consts.inc",
    "ui_consts.inc",
    "ble_consts.inc",
    "ota_consts.inc",
    "proto_consts.inc",
    "wifi_consts.inc",
]
OUT_FILES = [
    ROOT / "src" / "include" / "mc_consts.h",
    ROOT / "tests" / "mc_consts.h",
]


def main():
    lines = [
        "/* AUTO-GENERATED from include/ .inc files by tools/gen_c_consts.py — DO NOT EDIT */",
        "#ifndef MC_CONSTS_H",
        "#define MC_CONSTS_H",
        "",
    ]
    seen = set()
    for fn in INC_FILES:
        p = ROOT / "include" / fn
        lines.append(f"/* === From include/{fn} === */")
        for raw in p.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^\s*\.equ\s+([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([^/\n;]+)", raw)
            if not m:
                continue
            name, val = m.group(1), m.group(2).strip()
            if name in seen:
                continue
            seen.add(name)
            lines.append(f"#define {name:<32s} ({val})")
        lines.append("")
    lines.append("#endif /* MC_CONSTS_H */")
    content = "\n".join(lines) + "\n"
    for out in OUT_FILES:
        out.parent.mkdir(parents=True, exist_ok=True)
        # Explicit LF: the generated headers are committed and must not churn between
        # Windows (os.linesep) and Unix checkouts.
        out.write_text(content, encoding="utf-8", newline="\n")
        print(f"[OK] Generated {out} ({len(seen)} constants)")


if __name__ == "__main__":
    main()
