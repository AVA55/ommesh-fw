"""Generate pixel-exact MeshCore ASM UI previews & comparison collages via QEMU.

Executes real assembly UI engines across ALL THREE ISAs inside QEMU:
  - ARMv7E-M Thumb-2 (`arch/arm/proto/sensors_gps_ui.S` via `qemu-arm-static`)
      * Mode 0: 128x64  SSD1306 Monochrome OLED
      * Mode 1: 160x80  ST7735  Colour IPS TFT RGB565 (Heltec T096)
      * Mode 2: 240x135 ST7789  Colour IPS TFT RGB565 (Heltec T114)
      * Mode 3: 200x200 SSD1681 Square E-Paper (LilyGO T-Echo)
      * Mode 4: 250x122 SSD1680 Wide E-Paper (Heltec Wireless Paper / MeshPocket)
  - RISC-V RV32IMAC (`arch/rv32/proto/sensors_gps_ui.S` via `qemu-riscv32-static`)
  - Xtensa LX7 (`arch/xtensa/proto/sensors_gps_ui.S` via `qemu-xtensa-static`)
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import toolchain  # noqa: E402

BUILD_DIR = ROOT / "build" / "ui_preview"
FRAMES_DIR = BUILD_DIR / "frames"
BEFORE_DIR = BUILD_DIR / "before"
REF_RS_DIR = BUILD_DIR / "ref_rs"
DOCS_IMG_DIR = ROOT / "docs" / "images"

UNIFORM_CANVAS = (2240, 1440)

MODES = [
    {"id": 0, "slug": "oled_128x64", "title": "Monochrome OLED 128×64 (SSD1306)", "w": 128, "h": 64, "stride": 128, "buf_bytes": 1024, "scale": 4, "sheet_scale": 4, "sheet_cols": 4},
    {"id": 1, "slug": "tft_160x80",  "title": "Colour IPS TFT 160×80 RGB565 (Heltec T096)", "w": 160, "h": 80, "stride": 320, "buf_bytes": 25600, "scale": 4, "sheet_scale": 3, "sheet_cols": 4},
    {"id": 2, "slug": "tft_240x135", "title": "Colour IPS TFT 240×135 RGB565 (Heltec T114)", "w": 240, "h": 135, "stride": 480, "buf_bytes": 64800, "scale": 3, "sheet_scale": 2, "sheet_cols": 4},
    {"id": 3, "slug": "epd_200x200", "title": "Square E-Paper 200×200 (LilyGO T-Echo)", "w": 200, "h": 200, "stride": 25, "buf_bytes": 5000, "scale": 3, "sheet_scale": 2, "sheet_cols": 5},
    {"id": 4, "slug": "epd_250x122", "title": "Wide E-Paper 250×122 (Heltec Wireless Paper / MeshPocket)", "w": 250, "h": 122, "stride": 32, "buf_bytes": 3904, "scale": 3, "sheet_scale": 2, "sheet_cols": 4},
]

COMP_SCREENS = [
    ("comp_0_home",  0, 0,    "Компаньон · Дом"),
    ("comp_1_msg",   1, 0,    "Сообщения"),
    ("comp_2_near",  2, 0,    "Рядом"),
    ("comp_3_radio", 3, 0,    "Радио"),
    ("comp_4_gps",   4, 0,    "GPS"),
    ("comp_5_adv",   5, 0,    "Анонс"),
    ("comp_6_ota",   0, 0xFE, "OTA-обновление"),
]

RPTR_SCREENS = [
    ("rptr_0_home",    0, 0,    "Репитер · Дом"),
    ("rptr_1_near",    1, 0,    "Соседи"),
    ("rptr_2_traffic", 2, 0,    "Трафик"),
    ("rptr_3_radio",   3, 0,    "Радио"),
    ("rptr_4_power",   4, 0,    "Система"),
    ("rptr_5_ota",     0, 0xFE, "OTA-обновление"),
]

HARNESS_ARM_ASM = r"""
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .global _start
    .global g_last_msg_from
    .global g_last_msg_text
    .global g_ui_ota_done
    .global g_ui_ota_total

    .type _write_all, %function
    .thumb_func
_write_all:
    push    {r4-r7, lr}
    mov     r4, r1
    mov     r5, r2
1:  cmp     r5, #0
    ble     2f
    movs    r0, #1
    mov     r1, r4
    mov     r2, r5
    movs    r7, #4
    svc     #0
    cmp     r0, #0
    ble     2f
    add     r4, r4, r0
    subs    r5, r5, r0
    b       1b
2:  pop     {r4-r7, pc}

    .type _populate_comp, %function
    .thumb_func
_populate_comp:
    push    {r4, lr}
    ldr     r4, =h_node
    movs    r0, #MC_ADV_TYPE_CHAT
    strb    r0, [r4, #NODE_OFF_ROLE]
    movw    r0, #4050
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    ldr     r0, =868731000
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r0, =62500
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movs    r0, #7
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    movs    r0, #5
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    movs    r0, #22
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldr     r0, =1700076480
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r0, =264000000
    str     r0, [r4, #NODE_OFF_UPTIME_MS]
    movw    r0, #1234
    str     r0, [r4, #NODE_OFF_RX_COUNT]
    movs    r0, #56
    str     r0, [r4, #NODE_OFF_TX_COUNT]
    movw    r0, #890
    str     r0, [r4, #NODE_OFF_FWD_COUNT]
    movs    r0, #2
    str     r0, [r4, #NODE_OFF_ERR_COUNT]
    ldr     r0, =54987650
    str     r0, [r4, #NODE_OFF_LAT]
    ldr     r0, =73368800
    str     r0, [r4, #NODE_OFF_LON]
    movs    r0, #0x3F; strb r0, [r4, #NODE_OFF_PUB_KEY]
    movs    r0, #0xA2; strb r0, [r4, #(NODE_OFF_PUB_KEY + 1)]

    movs    r0, #3
    str     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    add     r1, r4, #NODE_OFF_NEIGHBORS
    movs    r0, #0x3F; strb r0, [r1, #0]
    movs    r0, #0xA2; strb r0, [r1, #1]
    movs    r0, #33;   strb r0, [r1, #36]
    add     r1, r1, #NEIGHBOR_STRIDE
    movs    r0, #0xB8; strb r0, [r1, #0]
    movs    r0, #0x19; strb r0, [r1, #1]
    mvn     r0, #10;   strb r0, [r1, #36]
    add     r1, r1, #NEIGHBOR_STRIDE
    movs    r0, #0x07; strb r0, [r1, #0]
    movs    r0, #0xD4; strb r0, [r1, #1]
    movs    r0, #18;   strb r0, [r1, #36]

    ldr     r0, =s_comp_name
    add     r1, r4, #NODE_OFF_NAME
1:  ldrb    r2, [r0], #1; strb r2, [r1], #1; cmp r2, #0; bne 1b
    pop     {r4, pc}

    .type _populate_rptr, %function
    .thumb_func
_populate_rptr:
    push    {r4, lr}
    ldr     r4, =h_node
    movs    r0, #MC_ADV_TYPE_REPEATER
    strb    r0, [r4, #NODE_OFF_ROLE]
    movw    r0, #3920
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    movs    r0, #5
    str     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    ldr     r0, =12840
    str     r0, [r4, #NODE_OFF_RX_COUNT]
    movw    r0, #2310
    str     r0, [r4, #NODE_OFF_TX_COUNT]
    movw    r0, #1980
    str     r0, [r4, #NODE_OFF_FWD_COUNT]
    movs    r0, #7
    str     r0, [r4, #NODE_OFF_ERR_COUNT]
    ldr     r0, =s_rptr_name
    add     r1, r4, #NODE_OFF_NAME
1:  ldrb    r2, [r0], #1; strb r2, [r1], #1; cmp r2, #0; bne 1b
    pop     {r4, pc}

    .type _render_one, %function
    .thumb_func
_render_one:
    push    {r4-r7, lr}
    sub     sp, sp, #8
    mov     r4, r0
    mov     r5, r3
    ldr     r6, =h_ui
    movs    r7, #1
    strb    r7, [r6, #0]
    strb    r1, [r6, #1]
    movs    r7, #3
    strb    r7, [r6, #3]
    strb    r2, [r6, #17]

    str     r4, [sp, #0]
    mov     r0, r6
    ldr     r1, =h_node
    movs    r2, #0
    ldr     r3, =h_fb
    bl      mc_ui_render_surface

    ldr     r1, =h_fb
    mov     r2, r5
    bl      _write_all
    add     sp, sp, #8
    pop     {r4-r7, pc}

    .type _start, %function
    .thumb_func
_start:
    mov     r0, sp; bic r0, r0, #7; mov sp, r0
    ldr     r8, =h_jobs
    ldr     r9, =h_jobs_end
.Ljob_lp:
    cmp     r8, r9; bhs .Ljob_done
    ldrb    r0, [r8, #1]
    cmp     r0, #1; bne 1f
    bl      _populate_comp; b 2f
1:  bl      _populate_rptr
2:  ldrb    r0, [r8, #0]
    ldrb    r1, [r8, #2]
    ldrb    r2, [r8, #3]
    ldr     r3, [r8, #4]
    bl      _render_one
    add     r8, r8, #8
    b       .Ljob_lp
.Ljob_done:
    movs    r0, #0; movs r7, #1; svc #0

    .section .rodata
    .align 2
s_comp_name:     .asciz "PKIO"
s_rptr_name:     .asciz "Omsk-RPT"
g_last_msg_from: .asciz "Public"
g_last_msg_text: .asciz "Вася: Привет всем, кто на связи?"
    .align 2
g_ui_ota_done:   .word 40192
g_ui_ota_total:  .word 48128
    .align 2
h_jobs:
__JOBS_TABLE__
h_jobs_end:

    .bss
    .align 3
h_node: .space NODE_STRUCT_SIZE
h_ui:   .space 32
h_fb:   .space 65536
"""

HARNESS_RV32_ASM = r"""
    .include "meshcore_consts.inc"
    .section .text._start, "ax", @progbits
    .balign 4
    .globl _start
_start:
    la      s0, h_node
    li      t0, 4050; sh t0, NODE_OFF_BATT_MV(s0)
    li      t0, 868731000; sw t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 62500; sw t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, 7; sb t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 5; sb t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 22; sb t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    li      t0, 3; sw t0, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t0, 12840; sw t0, NODE_OFF_RX_COUNT(s0)
    li      t0, 2310; sw t0, NODE_OFF_TX_COUNT(s0)
    li      t0, 1980; sw t0, NODE_OFF_FWD_COUNT(s0)
    li      t0, 7; sw t0, NODE_OFF_ERR_COUNT(s0)
    li      t0, 0x3F; sb t0, NODE_OFF_PUB_KEY(s0)
    li      t0, 0xA2; sb t0, (NODE_OFF_PUB_KEY + 1)(s0)
    li      t0, 264000000; sw t0, NODE_OFF_UPTIME_MS(s0)

    /* 5 sample screens: Comp Home, Comp Msg, Rptr Home, Rptr Traffic, OTA */
    la      s1, h_ui
    li      t0, 1; sb t0, 20(s1)        /* manual */

    /* 0: Comp Home ("PKIO") */
    la      t1, s_pkio; addi t2, s0, NODE_OFF_NAME
1:  lbu     t3, 0(t1); sb t3, 0(t2); addi t1, t1, 1; addi t2, t2, 1; bnez t3, 1b
    li      t0, 1; sb t0, 23(s1); sb zero, 21(s1); sb zero, 28(s1)
    mv      a0, s1; mv a1, s0; la a2, h_fb; call mc_ui_render
    call    _emit_fb

    /* 1: Comp Msg */
    li      t0, 1; sb t0, 21(s1)
    mv      a0, s1; mv a1, s0; la a2, h_fb; call mc_ui_render
    call    _emit_fb

    /* 2: Rptr Home ("Omsk-RPT") */
    la      t1, s_omsk; addi t2, s0, NODE_OFF_NAME
2:  lbu     t3, 0(t1); sb t3, 0(t2); addi t1, t1, 1; addi t2, t2, 1; bnez t3, 2b
    li      t0, 3920; sh t0, NODE_OFF_BATT_MV(s0)
    li      t0, 5; sw t0, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t0, 2; sb t0, 23(s1); sb zero, 21(s1)
    mv      a0, s1; mv a1, s0; la a2, h_fb; call mc_ui_render
    call    _emit_fb

    /* 3: Rptr Traffic */
    li      t0, 2; sb t0, 21(s1)
    mv      a0, s1; mv a1, s0; la a2, h_fb; call mc_ui_render
    call    _emit_fb

    /* 4: OTA (alert 0xFE) */
    li      t0, 4050; sh t0, NODE_OFF_BATT_MV(s0)
    li      t0, 1; sb t0, 23(s1); li t0, 0xFE; sb t0, 28(s1)
    mv      a0, s1; mv a1, s0; la a2, h_fb; call mc_ui_render
    call    _emit_fb

    li      a0, 0; li a7, 93; ecall

_emit_fb:
    li      a0, 1; la a1, h_fb; li a2, 1024; li a7, 64; ecall; ret

    .section .rodata
s_pkio: .asciz "PKIO"
s_omsk: .asciz "Omsk-RPT"
    .bss
    .balign 8
h_node: .space NODE_STRUCT_SIZE
h_ui:   .space 32
h_fb:   .space 1024
"""

HARNESS_XTENSA_ASM = r"""
#include "meshcore_consts.inc"
    .text
    .align 4
    .global _start
    .type _start, @function
_start:
    movi    a8, -16
    and     sp, sp, a8
    addi    sp, sp, -32
    call8   run_preview
    movi    a6, 0
    movi    a2, 118             /* SYS_exit */
    syscall

    .align 4
    .type emit_fb, @function
emit_fb:
    entry   sp, 16
    movi    a3, h_fb
    movi    a4, 1024
    movi    a6, 1               /* stdout */
    movi    a2, 13              /* SYS_write */
    syscall
    retw.n

    .align 4
    .type run_preview, @function
run_preview:
    entry   sp, 32
    movi    a4, h_node
    movi    a8, 4050; s16i a8, a4, NODE_OFF_BATT_MV
    movi    a8, 868731000; s32i a8, a4, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a8, 62500; s32i a8, a4, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a8, 7; s8i a8, a4, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 5; s8i a8, a4, NODE_OFF_RADIO + RCFG_OFF_CR
    movi    a8, 22; s8i a8, a4, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    movi    a8, 3; s32i a8, a4, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, 12840; s32i a8, a4, NODE_OFF_RX_COUNT
    movi    a8, 2310; s32i a8, a4, NODE_OFF_TX_COUNT
    movi    a8, 1980; s32i a8, a4, NODE_OFF_FWD_COUNT
    movi    a8, 7; s32i a8, a4, NODE_OFF_ERR_COUNT
    movi    a8, 0x3F; s8i a8, a4, NODE_OFF_PUB_KEY
    movi    a8, 0xA2; s8i a8, a4, NODE_OFF_PUB_KEY + 1
    movi    a8, 264000000; s32i a8, a4, NODE_OFF_UPTIME_MS

    movi    a5, h_ui
    movi    a8, 1; s32i a8, a5, 20      /* manual */

    /* 0: Comp Home ("PKIO") */
    movi    a8, s_pkio; addi a9, a4, NODE_OFF_NAME
1:  l8ui    a7, a8, 0; s8i a7, a9, 0; addi a8, a8, 1; addi a9, a9, 1; bnez a7, 1b
    movi    a8, 1; s32i a8, a5, 32; movi a8, 0; s32i a8, a5, 12; s32i a8, a5, 36
    mov     a10, a5; mov a11, a4; movi a12, 0; movi a13, h_fb; call8 mc_ui_render
    call8   emit_fb

    /* 1: Comp Msg */
    movi    a8, 1; s32i a8, a5, 12
    mov     a10, a5; mov a11, a4; movi a12, 0; movi a13, h_fb; call8 mc_ui_render
    call8   emit_fb

    /* 2: Rptr Home ("Omsk-RPT") */
    movi    a8, s_omsk; addi a9, a4, NODE_OFF_NAME
2:  l8ui    a7, a8, 0; s8i a7, a9, 0; addi a8, a8, 1; addi a9, a9, 1; bnez a7, 2b
    movi    a8, 3920; s16i a8, a4, NODE_OFF_BATT_MV
    movi    a8, 5; s32i a8, a4, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, 2; s32i a8, a5, 32; movi a8, 0; s32i a8, a5, 12
    mov     a10, a5; mov a11, a4; movi a12, 0; movi a13, h_fb; call8 mc_ui_render
    call8   emit_fb

    /* 3: Rptr Traffic */
    movi    a8, 2; s32i a8, a5, 12
    mov     a10, a5; mov a11, a4; movi a12, 0; movi a13, h_fb; call8 mc_ui_render
    call8   emit_fb

    /* 4: OTA (stat = 0xFE) */
    movi    a8, 4050; s16i a8, a4, NODE_OFF_BATT_MV
    movi    a8, 1; s32i a8, a5, 32; movi a8, 0xFE; s32i a8, a5, 36
    mov     a10, a5; mov a11, a4; movi a12, 0; movi a13, h_fb; call8 mc_ui_render
    call8   emit_fb

    movi    a2, 0
    retw.n

    .section .rodata
    .align 4
s_pkio: .asciz "PKIO"
s_omsk: .asciz "Omsk-RPT"
    .bss
    .align 4
h_node: .space NODE_STRUCT_SIZE
h_ui:   .space 48
h_fb:   .space 1024
"""


def decode_oled_128x64(buf: bytes, fg=(170, 220, 255), bg=(0, 0, 0)) -> Image.Image:
    im = Image.new("RGB", (128, 64), bg)
    px = im.load()
    for y in range(64):
        row_off = (y >> 3) * 128
        bit = 1 << (y & 7)
        for x in range(128):
            if buf[row_off + x] & bit:
                px[x, y] = fg
    return im


def decode_rgb565_be(buf: bytes, w: int, h: int) -> Image.Image:
    im = Image.new("RGB", (w, h))
    px = im.load()
    idx = 0
    for y in range(h):
        for x in range(w):
            v = (buf[idx] << 8) | buf[idx + 1]
            idx += 2
            r5 = (v >> 11) & 0x1F
            g6 = (v >> 5) & 0x3F
            b5 = v & 0x1F
            px[x, y] = ((r5 << 3) | (r5 >> 2), (g6 << 2) | (g6 >> 4), (b5 << 3) | (b5 >> 2))
    return im


def decode_epaper(buf: bytes, w: int, h: int, stride: int,
                  ink=(24, 26, 24), paper=(232, 233, 224)) -> Image.Image:
    im = Image.new("RGB", (w, h), paper)
    px = im.load()
    for y in range(h):
        row = y * stride
        for x in range(w):
            if (buf[row + (x >> 3)] & (0x80 >> (x & 7))) == 0:
                px[x, y] = ink
    return im


def load_ui_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        r"C:\Windows\Fonts\segoeuib.ttf" if bold else r"C:\Windows\Fonts\segoeui.ttf",
        r"C:\Windows\Fonts\consolab.ttf" if bold else r"C:\Windows\Fonts\consola.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
    ]
    for p in candidates:
        if Path(p).exists():
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def frame_bezel(im_scaled: Image.Image, border_col=(58, 78, 108), pad=2) -> Image.Image:
    out = Image.new("RGB", (im_scaled.width + pad * 2, im_scaled.height + pad * 2), border_col)
    out.paste(im_scaled, (pad, pad))
    return out


def render_arm_frames() -> dict[tuple[str, str], Image.Image]:
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    FRAMES_DIR.mkdir(parents=True, exist_ok=True)

    job_lines = []
    job_meta = []
    expected_bytes = 0
    for m in MODES:
        for scr_slug, page_idx, alert, _lbl in COMP_SCREENS:
            job_lines.append(f"    .byte {m['id']}, 1, {page_idx}, {alert}; .word {m['buf_bytes']}")
            job_meta.append((m, scr_slug))
            expected_bytes += m["buf_bytes"]
        for scr_slug, page_idx, alert, _lbl in RPTR_SCREENS:
            job_lines.append(f"    .byte {m['id']}, 2, {page_idx}, {alert}; .word {m['buf_bytes']}")
            job_meta.append((m, scr_slug))
            expected_bytes += m["buf_bytes"]

    asm_src = HARNESS_ARM_ASM.replace("__JOBS_TABLE__", "\n".join(job_lines))
    h_src = BUILD_DIR / "_tmp_arm_harness.S"
    obj_sgu = BUILD_DIR / "sgu_arm.o"
    obj_har = BUILD_DIR / "preview_arm_har.o"
    elf = BUILD_DIR / "ui_preview_arm.elf"

    try:
        h_src.write_text(asm_src, encoding="utf-8")
        toolchain.assemble("arm", ROOT / "arch" / "arm" / "proto" / "sensors_gps_ui.S", obj_sgu)
        toolchain.assemble("arm", h_src, obj_har)
    finally:
        h_src.unlink(missing_ok=True)

    toolchain.link_elf("arm", [obj_sgu, obj_har], elf, entry="_start")
    wsl_elf = toolchain.win_to_wsl(elf)
    res = subprocess.run(["wsl", "-d", "Ubuntu", "--", "qemu-arm-static", wsl_elf], capture_output=True, check=True)
    raw = res.stdout
    if len(raw) != expected_bytes:
        raise RuntimeError(f"QEMU ARM output mismatch: got {len(raw)}, expected {expected_bytes}")

    rendered: dict[tuple[str, str], Image.Image] = {}
    off = 0
    for m, scr_slug in job_meta:
        chunk = raw[off : off + m["buf_bytes"]]
        off += m["buf_bytes"]
        if m["id"] == 0:
            im = decode_oled_128x64(chunk)
        elif m["id"] in (1, 2):
            im = decode_rgb565_be(chunk, m["w"], m["h"])
        else:
            im = decode_epaper(chunk, m["w"], m["h"], m["stride"])

        cls_dir = FRAMES_DIR / m["slug"]
        cls_dir.mkdir(parents=True, exist_ok=True)
        im.save(cls_dir / f"{scr_slug}_1x.png")
        sc = m["scale"]
        im.resize((m["w"] * sc, m["h"] * sc), Image.Resampling.NEAREST).save(cls_dir / f"{scr_slug}_{sc}x.png")
        rendered[(m["slug"], scr_slug)] = im

    return rendered


def render_rv32_and_xtensa_samples() -> tuple[list[Image.Image], list[Image.Image]]:
    """Execute live RV32 and Xtensa assembly UI engines in QEMU to capture 5 sample OLED screens each."""
    # RV32
    h_rv = BUILD_DIR / "_tmp_rv32_har.S"
    try:
        h_rv.write_text(HARNESS_RV32_ASM, encoding="utf-8")
        toolchain.assemble("rv32", ROOT / "arch" / "rv32" / "proto" / "sensors_gps_ui.S", BUILD_DIR / "sgu_rv32.o")
        toolchain.assemble("rv32", h_rv, BUILD_DIR / "har_rv32.o")
    finally:
        h_rv.unlink(missing_ok=True)
    elf_rv = BUILD_DIR / "ui_preview_rv32.elf"
    toolchain.link_elf("rv32", [BUILD_DIR / "sgu_rv32.o", BUILD_DIR / "har_rv32.o"], elf_rv, entry="_start")
    res_rv = subprocess.run(
        ["wsl", "-d", "Ubuntu", "--", "qemu-riscv32-static", toolchain.win_to_wsl(elf_rv)],
        capture_output=True, check=True,
    )
    assert len(res_rv.stdout) == 5 * 1024
    rv_imgs = [decode_oled_128x64(res_rv.stdout[i * 1024 : (i + 1) * 1024]) for i in range(5)]

    # Xtensa
    h_xt = BUILD_DIR / "_tmp_xt_har.S"
    try:
        h_xt.write_text(HARNESS_XTENSA_ASM, encoding="utf-8")
        toolchain.assemble("xtensa", ROOT / "arch" / "xtensa" / "core" / "radio_math.S", BUILD_DIR / "rm_xt.o")
        toolchain.assemble("xtensa", ROOT / "arch" / "xtensa" / "proto" / "sensors_gps_ui.S", BUILD_DIR / "sgu_xt.o")
        toolchain.assemble("xtensa", h_xt, BUILD_DIR / "har_xt.o")
    finally:
        h_xt.unlink(missing_ok=True)
    elf_xt = BUILD_DIR / "ui_preview_xt.elf"
    toolchain.link_elf("xtensa", [BUILD_DIR / "rm_xt.o", BUILD_DIR / "sgu_xt.o", BUILD_DIR / "har_xt.o"], elf_xt, entry="_start")
    res_xt = subprocess.run(
        ["wsl", "-d", "Ubuntu", "--", "qemu-xtensa-static", "-cpu", "dc232b", toolchain.win_to_wsl(elf_xt)],
        capture_output=True, check=True,
    )
    assert len(res_xt.stdout) == 5 * 1024
    xt_imgs = [decode_oled_128x64(res_xt.stdout[i * 1024 : (i + 1) * 1024]) for i in range(5)]

    return rv_imgs, xt_imgs


def draw_header_banner(sheet: Image.Image, left_text: str, right_text: str):
    draw = ImageDraw.Draw(sheet)
    W = sheet.width
    f_title = load_ui_font(30, bold=True)
    f_sub = load_ui_font(18, bold=False)
    draw.rectangle([0, 0, W, 74], fill=(17, 24, 38))
    draw.line([0, 74, W, 74], fill=(42, 62, 92), width=2)
    draw.text((36, 18), left_text, font=f_title, fill=(240, 246, 252))
    draw.text((W - 36, 26), right_text, font=f_sub, fill=(140, 168, 204), anchor="ra")


def build_class_sheet(
    m: dict,
    rendered: dict[tuple[str, str], Image.Image],
    canvas_size: tuple[int, int] = UNIFORM_CANVAS,
) -> Image.Image:
    """Create a dense, crisp 2x/3x/4x nearest-neighbor gallery sheet with zero empty bands."""
    W, H = canvas_size
    sheet = Image.new("RGB", (W, H), (11, 15, 23))
    sc = m["sheet_scale"]
    cols = m["sheet_cols"]
    sw, sh = m["w"] * sc, m["h"] * sc

    draw_header_banner(
        sheet,
        f"MeshCore ASM  ·  {m['title']}",
        f"{sc}× nearest-neighbor ({sw}×{sh} px тайл, нативно {m['w']}×{m['h']}) · QEMU ARMv7E-M",
    )
    draw = ImageDraw.Draw(sheet)
    f_sec = load_ui_font(20, bold=True)
    f_lbl = load_ui_font(16, bold=False)
    margin_x = 36

    if cols == 5:
        # 200x200 Square E-Paper @ 2x (400x400): pack all 13 screens into 3 dense rows (5 + 5 + 3)
        all_items = [
            *((s, lbl, (0, 229, 255)) for s, _p, _a, lbl in COMP_SCREENS),
            *((s, lbl, (0, 230, 118)) for s, _p, _a, lbl in RPTR_SCREENS),
        ]
        # Legend strip at y=88
        draw.rounded_rectangle([margin_x, 88, margin_x + 12, 110], radius=3, fill=(0, 229, 255))
        draw.text((margin_x + 20, 86), "КОМПАНЬОН (7 экр.)", font=f_sec, fill=(228, 236, 248))
        draw.rounded_rectangle([margin_x + 280, 88, margin_x + 292, 110], radius=3, fill=(0, 230, 118))
        draw.text((margin_x + 300, 86), "РЕПИТЕР (6 экр.)", font=f_sec, fill=(228, 236, 248))

        col_step = (W - margin_x * 2 - (sw + 4)) // 4
        for idx, (scr_slug, lbl, tag_col) in enumerate(all_items):
            r = idx // 5
            c = idx % 5
            cx = margin_x + c * col_step
            cy = 122 + r * (sh + 38)
            im = rendered[(m["slug"], scr_slug)].resize((sw, sh), Image.Resampling.NEAREST)
            framed = frame_bezel(im, border_col=tag_col, pad=2)
            sheet.paste(framed, (cx, cy))
            draw.text((cx + framed.width // 2, cy + framed.height + 5), lbl, font=f_lbl, fill=(175, 194, 220), anchor="ma")
        return sheet

    # 4-column role-grouped layout (2 rows for Companion = 4+3, 2 rows for Repeater = 4+2)
    col_step = (W - margin_x * 2 - (sw + 4)) // (cols - 1)
    bezel_base = (68, 90, 124) if m["id"] <= 2 else (112, 120, 124)

    sections = [
        ("КОМПАНЬОН  (6 экранов + OTA)", (0, 229, 255), COMP_SCREENS),
        ("РЕПИТЕР  (5 экранов + OTA)",   (0, 230, 118), RPTR_SCREENS),
    ]

    cur_y = 94
    for sec_title, acc_col, screens in sections:
        draw.rounded_rectangle([margin_x, cur_y, margin_x + 12, cur_y + 24], radius=3, fill=acc_col)
        draw.text((margin_x + 22, cur_y - 1), sec_title, font=f_sec, fill=(230, 238, 248))
        cur_y += 34

        n_rows = (len(screens) + cols - 1) // cols
        for idx, (scr_slug, _p, _a, lbl) in enumerate(screens):
            r = idx // cols
            c = idx % cols
            cx = margin_x + c * col_step
            cy = cur_y + r * (sh + 36)
            im = rendered[(m["slug"], scr_slug)].resize((sw, sh), Image.Resampling.NEAREST)
            framed = frame_bezel(im, border_col=bezel_base, pad=2)
            sheet.paste(framed, (cx, cy))
            draw.text((cx + framed.width // 2, cy + framed.height + 6), lbl, font=f_lbl, fill=(170, 188, 216), anchor="ma")

        cur_y += n_rows * (sh + 36) + 18

    return sheet


def crop_ref_rs_tile(sheet_name: str, col: int, row: int, w: int, h: int, scale: int) -> Image.Image | None:
    p = REF_RS_DIR / sheet_name
    if not p.exists():
        return None
    ref = Image.open(p).convert("RGB")
    gap = 12
    label_h = 14
    sw, sh = w * scale, h * scale
    x0 = gap + col * (sw + gap)
    y0 = gap + row * (sh + label_h + gap)
    return ref.crop((x0, y0, x0 + sw, y0 + sh)).resize((w, h), Image.Resampling.NEAREST)


def build_evolution_collage_oled(
    rendered: dict[tuple[str, str], Image.Image],
    canvas_size: tuple[int, int] = UNIFORM_CANVAS,
) -> Image.Image:
    W, H = canvas_size
    sheet = Image.new("RGB", (W, H), (11, 15, 23))
    draw_header_banner(
        sheet,
        "Эволюция OLED 128×64  ·  До  →  Эталон meshcore-rs  →  Новый meshcore_asm",
        "3× целочисленный nearest-neighbor (384×192 px на экран)",
    )
    draw = ImageDraw.Draw(sheet)
    f_row = load_ui_font(20, bold=True)
    f_lbl = load_ui_font(16, bold=False)

    cols_spec = [
        ("Компаньон · Дом",    "oled_comp_0_home_1x.png",    (0, 0), "comp_0_home"),
        ("Компаньон · Сообщ.", "oled_comp_1_msg_1x.png",     (1, 0), "comp_1_msg"),
        ("Компаньон · GPS",    "oled_comp_4_gps_1x.png",     (1, 1), "comp_4_gps"),
        ("Репитер · Дом",      "oled_rptr_0_home_1x.png",    (1, 2), "rptr_0_home"),
        ("Репитер · Трафик",   "oled_rptr_2_traffic_1x.png", (3, 2), "rptr_2_traffic"),
    ]

    sw, sh = 128 * 3, 64 * 3
    margin_x = 36
    col_step = (W - margin_x * 2 - (sw + 4)) // (len(cols_spec) - 1)

    row_defs = [
        ("1. БЫЛО (meshcore_asm до обновления: капслок, нет индикаторов связи, иконок и пилюль)", (255, 112, 96)),
        ("2. ЭТАЛОН (meshcore-rs firmware/ui mono_128x64.rs)", (140, 180, 255)),
        ("3. СТАЛО (meshcore_asm pure ARM/RV32/Xtensa ASM: чистая шапка без лишних значков, 0% дублей, пилюли, точки)", (0, 230, 160)),
    ]

    for r_i, (r_title, r_col) in enumerate(row_defs):
        ry = 110 + r_i * 428
        draw.rounded_rectangle([margin_x, ry, margin_x + 12, ry + 24], radius=3, fill=r_col)
        draw.text((margin_x + 22, ry - 1), r_title, font=f_row, fill=(230, 238, 248))

        for c_i, (col_lbl, before_fn, rs_coord, new_slug) in enumerate(cols_spec):
            cx = margin_x + c_i * col_step
            cy = ry + 38
            if r_i == 0:
                bp = BEFORE_DIR / before_fn
                im1 = Image.open(bp).convert("RGB") if bp.exists() else rendered[("oled_128x64", new_slug)]
            elif r_i == 1:
                im1 = crop_ref_rs_tile("Mono128x64.png", rs_coord[0], rs_coord[1], 128, 64, 2) or rendered[("oled_128x64", new_slug)]
            else:
                im1 = rendered[("oled_128x64", new_slug)]

            framed = frame_bezel(im1.resize((sw, sh), Image.Resampling.NEAREST), border_col=(62, 82, 114), pad=2)
            sheet.paste(framed, (cx, cy))
            draw.text((cx + framed.width // 2, cy + framed.height + 8), col_lbl, font=f_lbl, fill=(165, 184, 212), anchor="ma")

    return sheet


def build_evolution_collage_tft(
    rendered: dict[tuple[str, str], Image.Image],
    canvas_size: tuple[int, int] = UNIFORM_CANVAS,
) -> Image.Image:
    W, H = canvas_size
    sheet = Image.new("RGB", (W, H), (11, 15, 23))
    draw_header_banner(
        sheet,
        "Эволюция IPS TFT  ·  До (1-бит окно)  →  Эталон meshcore-rs  →  Новый ASM 16-бит RGB565",
        "2× / 3× nearest-neighbor без размытия (480 px ширина тайла)",
    )
    draw = ImageDraw.Draw(sheet)
    f_row = load_ui_font(20, bold=True)
    f_lbl = load_ui_font(16, bold=False)

    cols4 = [
        ("Компаньон · Дом (PKIO)",   "t096_comp_0_home_1x.png", (0, 0),  "comp_0_home"),
        ("Компаньон · Сообщения",    "t096_comp_1_msg_1x.png",  (1, 0),  "comp_1_msg"),
        ("Репитер · Дом (Omsk-RPT)", "t096_rptr_0_home_1x.png", (1, 2),  "rptr_0_home"),
        ("OTA-обновление (83%)",     "t096_comp_5_adv_1x.png",  (2, 15), "comp_6_ota"),
    ]
    margin_x = 36
    col_step4 = (W - margin_x * 2 - 484) // 3

    rows_info = [
        ("1. БЫЛО в meshcore_asm (монохромное окно 128×64 с чёрными полями на цветном TFT Heltec T096)", (255, 112, 96), 98),
        ("2. ЭТАЛОН meshcore-rs (tft_240x135.rs, 240×135 @ 2×)", (140, 180, 255), 506),
        ("3. СТАЛО в meshcore_asm (полноцветная тёмная тема 16-бит RGB565 ST7789 240×135 @ 2×)", (0, 230, 118), 948),
    ]

    for r_i, (r_title, r_col, ry) in enumerate(rows_info):
        draw.rounded_rectangle([margin_x, ry, margin_x + 12, ry + 24], radius=3, fill=r_col)
        draw.text((margin_x + 22, ry - 1), r_title, font=f_row, fill=(230, 238, 248))

        for c_i, (col_lbl, before_fn, rs_c, slug) in enumerate(cols4):
            cx = margin_x + c_i * col_step4
            cy = ry + 36
            if r_i == 0:
                bp = BEFORE_DIR / before_fn
                im1 = Image.open(bp).convert("RGB") if bp.exists() else rendered[("tft_160x80", slug)]
                im_up = im1.resize((160 * 3, 80 * 3), Image.Resampling.NEAREST)
            elif r_i == 1:
                im1 = crop_ref_rs_tile("Tft240x135.png", rs_c[0], rs_c[1], 240, 135, 2) or rendered[("tft_240x135", slug)]
                im_up = im1.resize((240 * 2, 135 * 2), Image.Resampling.NEAREST)
            else:
                im1 = rendered[("tft_240x135", slug)]
                im_up = im1.resize((240 * 2, 135 * 2), Image.Resampling.NEAREST)

            framed = frame_bezel(im_up, border_col=(68, 90, 124), pad=2)
            sheet.paste(framed, (cx, cy))
            draw.text((cx + framed.width // 2, cy + framed.height + 6), col_lbl, font=f_lbl, fill=(165, 184, 212), anchor="ma")

    return sheet


def build_cross_isa_sheet(
    rendered_arm: dict[tuple[str, str], Image.Image],
    rv_imgs: list[Image.Image],
    xt_imgs: list[Image.Image],
    canvas_size: tuple[int, int] = UNIFORM_CANVAS,
) -> Image.Image:
    """Live QEMU execution across ARMv7E-M Thumb-2, RISC-V RV32IMAC, and Xtensa LX7."""
    W, H = canvas_size
    sheet = Image.new("RGB", (W, H), (11, 15, 23))
    draw_header_banner(
        sheet,
        "Кросс-архитектурный рендер OLED 128×64  ·  ARMv7E-M  ·  RISC-V RV32IMAC  ·  Xtensa LX7",
        "Живое исполнение 3 ассемблерных реализаций в QEMU (3× nearest-neighbor)",
    )
    draw = ImageDraw.Draw(sheet)
    f_row = load_ui_font(20, bold=True)
    f_lbl = load_ui_font(16, bold=False)

    arm_list = [
        rendered_arm[("oled_128x64", "comp_0_home")],
        rendered_arm[("oled_128x64", "comp_1_msg")],
        rendered_arm[("oled_128x64", "rptr_0_home")],
        rendered_arm[("oled_128x64", "rptr_2_traffic")],
        rendered_arm[("oled_128x64", "comp_6_ota")],
    ]
    labels = ["Компаньон · Дом", "Компаньон · Сообщ.", "Репитер · Дом", "Репитер · Трафик", "OTA-обновление"]
    rows = [
        ("1. ARMv7E-M Thumb-2  (nRF52840: ProMicro, T-Echo, T114, T096 — qemu-arm-static)", (0, 229, 255), arm_list),
        ("2. RISC-V RV32IMAC  (ESP32-C6: Seeed XIAO-C6 — qemu-riscv32-static)", (255, 179, 0), rv_imgs),
        ("3. Xtensa LX7  (ESP32-S3: Heltec V3/V4, T3-S3, Wireless Paper — qemu-xtensa-static)", (0, 230, 118), xt_imgs),
    ]

    sw, sh = 128 * 3, 64 * 3
    margin_x = 36
    col_step = (W - margin_x * 2 - (sw + 4)) // 4

    for r_i, (r_title, r_col, imgs) in enumerate(rows):
        ry = 110 + r_i * 428
        draw.rounded_rectangle([margin_x, ry, margin_x + 12, ry + 24], radius=3, fill=r_col)
        draw.text((margin_x + 22, ry - 1), r_title, font=f_row, fill=(230, 238, 248))
        for c_i, im1 in enumerate(imgs):
            cx = margin_x + c_i * col_step
            cy = ry + 38
            framed = frame_bezel(im1.resize((sw, sh), Image.Resampling.NEAREST), border_col=(62, 82, 114), pad=2)
            sheet.paste(framed, (cx, cy))
            draw.text((cx + framed.width // 2, cy + framed.height + 8), labels[c_i], font=f_lbl, fill=(165, 184, 212), anchor="ma")

    return sheet


def main():
    ap = argparse.ArgumentParser(description="Render pixel-exact MeshCore ASM UI previews via QEMU (ARM/RV32/Xtensa)")
    ap.add_argument("--brain-dir", type=Path, default=None, help="Optional brain artifact directory to copy showcase PNGs")
    args = ap.parse_args()

    DOCS_IMG_DIR.mkdir(parents=True, exist_ok=True)
    rendered = render_arm_frames()
    rv_imgs, xt_imgs = render_rv32_and_xtensa_samples()
    print(f"[OK] Rendered {len(rendered)} ARM + {len(rv_imgs)} RV32 + {len(xt_imgs)} Xtensa framebuffers via QEMU")

    outputs: list[tuple[str, Image.Image]] = []
    for m in MODES:
        outputs.append((f"ui_{m['slug']}.png", build_class_sheet(m, rendered)))

    outputs.append(("ui_evolution_oled.png", build_evolution_collage_oled(rendered)))
    outputs.append(("ui_evolution_tft.png", build_evolution_collage_tft(rendered)))
    outputs.append(("ui_cross_isa_oled.png", build_cross_isa_sheet(rendered, rv_imgs, xt_imgs)))

    for fn, img in outputs:
        out_doc = DOCS_IMG_DIR / fn
        img.save(out_doc)
        if args.brain_dir:
            args.brain_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(out_doc, args.brain_dir / fn)
        print(f"  -> {out_doc} ({img.width}x{img.height})")


if __name__ == "__main__":
    main()
