/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Bare-Metal Startup (IRAM)
 * Entry `_start`: initializes Windowed ABI (PS.WOE=1), stack at 0x3FCE0000,
 * zeroes .bss, disables watchdogs, calls board_init() then app_main().
 * ============================================================================ */

    .section .rodata_desc, "a", @progbits
    .align 4
    .global g_esp_app_desc
g_esp_app_desc:
    /* ESP-IDF esp_app_desc_t (256 bytes) required at DROM[0] (0x3C000020) */
    .word 0xABCD5432                /* magic_word */
    .word 0                         /* secure_version */
    .word 0, 0                      /* reserv1[2] */
    .ascii "ommesh-fw 1"            /* version[32] */
    .space 21
    .ascii "ommesh-fw"              /* project_name[32] */
    .space 23
    .ascii "00:00:00"               /* time[16] */
    .space 8
    .ascii "2026-12-05"             /* date[16] */
    .space 6
    .ascii "v5.0-asm"               /* idf_ver[32] */
    .space 24
    .space 32                       /* app_elf_sha256[32] */
    .space 80                       /* min/max efuse + reserv2 */

    .section .iram0.vectors, "ax", @progbits
    .balign 1024
    .global _xt_vecbase
_xt_vecbase:
    .org    0x000
    s32e    a0, a5, -16
    s32e    a1, a5, -12
    s32e    a2, a5,  -8
    s32e    a3, a5,  -4
    rfwo

    .org    0x040
    l32e    a0, a5, -16
    l32e    a1, a5, -12
    l32e    a2, a5,  -8
    l32e    a3, a5,  -4
    rfwu

    .org    0x080
    s32e    a0, a9, -16
    l32e    a0, a1, -12
    s32e    a1, a9, -12
    s32e    a2, a9,  -8
    s32e    a3, a9,  -4
    s32e    a4, a0, -32
    s32e    a5, a0, -28
    s32e    a6, a0, -24
    s32e    a7, a0, -20
    rfwo

    .org    0x0C0
    l32e    a0, a9, -16
    l32e    a1, a9, -12
    l32e    a2, a9,  -8
    l32e    a7, a1, -12
    l32e    a3, a9,  -4
    l32e    a4, a7, -32
    l32e    a5, a7, -28
    l32e    a6, a7, -24
    l32e    a7, a7, -20
    rfwu

    .org    0x100
    s32e    a0,  a13, -16
    l32e    a0,  a1,  -12
    s32e    a1,  a13, -12
    s32e    a2,  a13,  -8
    s32e    a3,  a13,  -4
    s32e    a4,  a0,  -48
    s32e    a5,  a0,  -44
    s32e    a6,  a0,  -40
    s32e    a7,  a0,  -36
    s32e    a8,  a0,  -32
    s32e    a9,  a0,  -28
    s32e    a10, a0,  -24
    s32e    a11, a0,  -20
    rfwo

    .org    0x140
    l32e    a0,  a13, -16
    l32e    a1,  a13, -12
    l32e    a2,  a13,  -8
    l32e    a11, a1,  -12
    l32e    a3,  a13,  -4
    l32e    a4,  a11, -48
    l32e    a5,  a11, -44
    l32e    a6,  a11, -40
    l32e    a7,  a11, -36
    l32e    a8,  a11, -32
    l32e    a9,  a11, -28
    l32e    a10, a11, -24
    l32e    a11, a11, -20
    rfwu

    /* Minimal Level-1 TIMER0 wakeup handlers for waiti 0 (Kernel + User mode) */
    .org    0x300
    wsr     a2, excsave1
    movi    a2, 0
    wsr     a2, intenable
    wsr     a2, ccompare0
    rsync
    rsr     a2, excsave1
    rfe

    .org    0x340
    wsr     a2, excsave1
    movi    a2, 0
    wsr     a2, intenable
    wsr     a2, ccompare0
    rsync
    rsr     a2, excsave1
    rfe

    .section .iram0.text, "ax"
    .align 4
    .global _start
    .type _start, @function
_start:
    /* ESP-IDF 2nd-stage bootloader invokes entry via callx4 (PS.WOE=1, CALLINC=1) */
    entry   sp, 16
    movi    a0, 0                   /* terminate call backtrace */
    wsr     a0, intenable
    movi    a8, _xt_vecbase
    wsr     a8, vecbase
    rsync

    /* Set initial stack pointer in DRAM (0x3FCE0000 - 32B save area) */
    movi    a1, _stack_top
    addi    a1, a1, -32

    /* Zero .bss section (_bss_start .. _bss_end, 4-byte aligned) */
    movi    a8, _bss_start
    movi    a9, _bss_end
    movi    a10, 0
.Lbss_zero:
    bgeu    a8, a9, .Lbss_done
    s32i    a10, a8, 0
    addi    a8, a8, 4
    j       .Lbss_zero
.Lbss_done:

    /* Configure ESP32-S3 ICache (16KB, 4-way, 32B) & DCache (32KB, 4-way, 32B)
     * in IRAM before executing any code from IROM (0x42000000)! */
    movi    a8, 0x4000189C          /* rom_Cache_Suspend_ICache */
    callx8  a8
    movi    a10, 0x4000
    movi    a11, 4
    movi    a12, 32
    movi    a8, 0x40001A1C          /* rom_config_instruction_cache_mode */
    callx8  a8
    movi    a10, 0
    movi    a8, 0x400018A8          /* Cache_Resume_ICache */
    callx8  a8
    movi    a8, 0x400018B4          /* rom_Cache_Suspend_DCache */
    callx8  a8
    movi    a10, 0x8000
    movi    a11, 4
    movi    a12, 32
    movi    a8, 0x40001A28          /* rom_config_data_cache_mode */
    callx8  a8
    movi    a10, 0
    movi    a8, 0x400018C0          /* Cache_Resume_DCache */
    callx8  a8

    /* Disable boot watchdogs, start SYSTIMER, lower CPU clock to 80 MHz + enable waiti gating,
     * then arm 20s TIMG0 safety WDT */
    movi    a8, hal_wdt_disable
    callx8  a8
    movi    a8, hal_cpu_power_init
    callx8  a8
    movi    a8, hal_wdt_arm_20s
    callx8  a8

    /* Initialize board hardware (VEXT, GPIO, SPI2, FEM, serial, display) */
    movi    a8, board_init
    callx8  a8

    /* Enter MeshCore role application (app_repeater.S or app_companion.S) */
    movi    a8, app_main
    callx8  a8

.Lhalt:
    waiti   0
    j       .Lhalt
    .size _start, .-_start
