/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — ESP32-C6 Bare-Metal Startup
 * Sets gp, sp, mtvec, clears .bss, disables watchdogs, initializes SYSTIMER,
 * calls board_init() then app_main().
 * ============================================================================ */

.section .rodata_desc, "a", @progbits
.balign 4
.globl g_esp_app_desc
g_esp_app_desc:
    /* ESP-IDF esp_app_desc_t (256 bytes) required at IROM[0] (0x42000020) */
    .word 0xABCD5432                /* magic_word */
    .word 0                         /* secure_version */
    .word 0, 0                      /* reserv1[2] */
    .ascii "1.18.0-asm"             /* version[32] */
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

.section .trap, "ax", @progbits
.align 8                                /* 256-byte alignment required for mtvec */
.globl _trap_vector
.type _trap_vector, @function
_trap_vector:
    j       _trap_vector
.size _trap_vector, .-_trap_vector

.section .init, "ax", @progbits
.balign 4
.globl _start
.type _start, @function
_start:
    /* Mask all machine interrupts during boot */
    csrw    mie, zero
    csrw    mstatus, zero

    /* Initialize global pointer (norelax prevents relaxing la gp relative to gp) */
.option push
.option norelax
    la      gp, __global_pointer$
.option pop

    /* Set 16-byte aligned stack pointer at top of HP SRAM */
    la      sp, _stack_top
    andi    sp, sp, -16

    /* Install machine trap vector (direct mode, bit0 = 0) */
    la      t0, _trap_vector
    csrw    mtvec, t0

    /* Clear .bss section (_bss_start .. _bss_end) */
    la      t0, _bss_start
    la      t1, _bss_end
.Lbss_zero_loop:
    bgeu    t0, t1, .Lbss_zero_done
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       .Lbss_zero_loop
.Lbss_zero_done:

    /* Disable ESP32-C6 APM access path filters so DMA masters (Wi-Fi MAC, GDMA) can access HP SRAM */
    li      t0, 0x600990C4                  /* HP_APM_FUNC_CTRL */
    sw      zero, 0(t0)
    li      t0, 0x600998C4                  /* LP_APM0_FUNC_CTRL */
    sw      zero, 0(t0)
    li      t0, 0x600B38C4                  /* LP_APM_FUNC_CTRL */
    sw      zero, 0(t0)

    /* Disable all ESP32-C6 watchdogs (LP_WDT, SWD, TIMG0, TIMG1) */
    call    hal_wdt_disable

    /* Start SYSTIMER unit0 (16 MHz monotonic clock) */
    call    hal_systimer_init

    /* Board-specific peripheral bring-up (GPIO, SPI2, USB Serial/JTAG) */
    call    board_init

    /* Enter MeshCore role application (repeater or companion) */
    call    app_main

    /* Safety halt if app_main ever returns */
.Lhalt_loop:
    wfi
    j       .Lhalt_loop
.size _start, .-_start
