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
    .ascii "1.19.0-asm"             /* version[32] */
    .space 22
    .ascii "meshcore-asm"           /* project_name[32] */
    .space 20
    .ascii "00:00:00"               /* time[16] */
    .space 8
    .ascii "2026-12-05"             /* date[16] */
    .space 6
    .ascii "v5.0-asm"               /* idf_ver[32] */
    .space 24
    .space 32                       /* app_elf_sha256[32] */
    .space 80                       /* min/max efuse + reserv2 */

    .section .iram0.text, "ax"
    .align 4
    .global _start
    .type _start, @function
_start:
    /* ESP-IDF 2nd-stage bootloader invokes entry via callx4 (PS.WOE=1, CALLINC=1) */
    entry   sp, 16
    movi    a0, 0                   /* terminate call backtrace */
    wsr     a0, intenable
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

    /* Disable boot watchdogs, start SYSTIMER, then arm 20s TIMG0 safety WDT */
    movi    a8, hal_wdt_disable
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
