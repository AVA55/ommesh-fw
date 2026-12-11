#!/usr/bin/env python3
"""Check fault recovery placement on linked role images (ELF32 little-endian), no execution."""
import argparse
from pathlib import Path
import struct


def inspect(path):
    data = path.read_bytes()
    h = struct.unpack_from("<16sHHIIIIIHHHHHH", data)
    if h[0][:6] != b"\x7fELF\x01\x01":
        raise ValueError(f"{path}: expected little-endian ELF32")
    sections = [struct.unpack_from("<10I", data, h[6] + i * h[11]) for i in range(h[12])]

    def name(index, offset):
        start = sections[index][4] + offset
        return data[start:data.index(b"\x00", start)].decode()

    named = {name(h[13], s[0]): s for s in sections}
    symbols = {}
    symtab = named[".symtab"]
    for offset in range(symtab[4], symtab[4] + symtab[5], symtab[9]):
        key, value, size, _, _, index = struct.unpack_from("<IIIBBH", data, offset)
        symbols[name(symtab[6], key)] = (value, size, index)

    def check(ok, msg):
        if not ok:
            raise ValueError(f"{path}: {msg}")

    marker, size, idx = symbols["g_fault_marker"]
    check(size == 16 and sections[idx] == named[".noinit"] and sections[idx][1] == 8,
          "marker must occupy retained NOBITS storage")
    end = symbols["_ebss" if h[2] == 40 else "_bss_end"][0]
    check(marker >= end, "startup BSS clearing covers marker")
    check("mc_fault_marker_report" in symbols, "boot report not linked")
    if h[2] == 40:  # ARM
        v = named[".isr_vector"][4]
        for slot in (3, 4, 5, 6):
            target, = struct.unpack_from("<I", data, v + 4 * slot)
            check(target == (symbols["Fault_Handler"][0] | 1), f"wrong vector {slot}")
    elif h[2] == 243:  # RISC-V
        check(sections[symbols["hal_reboot"][2]] == named[".iram"], "reboot depends on flash")
    elif h[2] == 94:  # Xtensa
        check(sections[symbols["_xt_level1_handler"][2]] == named[".iram0.text"], "entry not in IRAM")
    else:
        raise ValueError(f"{path}: unsupported machine {h[2]}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path, nargs="+", help="companion/repeater ELF files (not installers)")
    for file in parser.parse_args().elf:
        inspect(file)
        print(f"PASS {file.name}")
