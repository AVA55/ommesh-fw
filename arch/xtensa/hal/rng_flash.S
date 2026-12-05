/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Hardware RNG, Battery ADC,
 * SPI NOR Flash HAL (IRAM ROM Trampoline + QEMU Sim), Partition Discovery &
 * Dual-Slot otadata / OtaTrial Confirmation
 *
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 *
 * ESP32-S3 ROM API (verified against esp-rom-sys-0.1.5):
 *   esp_rom_spiflash_erase_sector = 0x400009FC (u32 sector_num) -> i32 (0=ok)
 *   esp_rom_spiflash_write        = 0x40000A14 (u32 dst, const u32 *src, u32 len) -> i32
 *   esp_rom_spiflash_read         = 0x40000A20 (u32 src, u32 *dst, u32 len) -> i32
 *   esp_rom_spiflash_unlock       = 0x40000A2C (void) -> i32
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ WDEV_RND_REG,              0x6003507C
.equ SENS_SAR_BASE,             0x60040000

.equ BCFG_OFF_BATT_ADC,         25
.equ BCFG_OFF_BATT_CTRL,        26
.equ BCFG_OFF_BATT_POL,         27
.equ BATT_DEADBAND_MV,          25

.equ ROM_SPIFLASH_ERASE_SECTOR, 0x400009FC
.equ ROM_SPIFLASH_WRITE,        0x40000A14
.equ ROM_SPIFLASH_READ,         0x40000A20
.equ ROM_SPIFLASH_UNLOCK,       0x40000A2C
.equ ROM_CACHE_SUSPEND_ICACHE,  0x4000189C
.equ ROM_CACHE_RESUME_ICACHE,   0x400018A8
.equ ROM_CACHE_SUSPEND_DCACHE,  0x400018B4
.equ ROM_CACHE_RESUME_DCACHE,   0x400018C0

.equ DEF_OTADATA_BASE,          0x00E000
#if defined(TARGET_BOARD_HELTEC_V4)
.equ DEF_OTA0_BASE,             0x010000
.equ DEF_OTA0_SIZE,             0x3F0000
.equ DEF_OTA1_BASE,             0x410000
.equ DEF_OTA1_SIZE,             0x3F0000
.equ DEF_MC_BASE,               0x400000
.equ DEF_COMP_BASE,             0x800000
.equ DEF_COMP_SIZE,             0x100000
#elif defined(TARGET_BOARD_T3S3)
.equ DEF_OTA0_BASE,             0x010000
.equ DEF_OTA0_SIZE,             0x1C0000
.equ DEF_OTA1_BASE,             0x1D0000
.equ DEF_OTA1_SIZE,             0x1C0000
.equ DEF_MC_BASE,               0x390000
.equ DEF_COMP_BASE,             0x3A0000
.equ DEF_COMP_SIZE,             0x060000
#else
/* heltec-v3 & heltec-paper (8 MB flash) */
.equ DEF_OTA0_BASE,             0x010000
.equ DEF_OTA0_SIZE,             0x370000
.equ DEF_OTA1_BASE,             0x390000
.equ DEF_OTA1_SIZE,             0x370000
.equ DEF_MC_BASE,               0x380000
.equ DEF_COMP_BASE,             0x700000
.equ DEF_COMP_SIZE,             0x100000
#endif

.equ ESP_OTA_STATE_NEW,         0
.equ ESP_OTA_STATE_PENDING,     1
.equ ESP_OTA_STATE_VALID,       2

/* ============================================================================
 * .bss & .rodata State
 * ============================================================================ */
    .section .bss
    .align 4
    .global g_esp_sim_flash_ptr
g_esp_sim_flash_ptr:        .word 0
    .global g_esp_sim_flash_size
g_esp_sim_flash_size:       .word 0
g_esp_flash_unlocked:       .word 0
g_batt_ema_q4:              .word 0
g_batt_rep_mv:              .word 0

    .global g_esp_otadata_base
g_esp_otadata_base:         .word 0
    .global g_esp_run_base
g_esp_run_base:             .word 0
    .global g_esp_run_size
g_esp_run_size:             .word 0
    .global g_esp_tgt_base
g_esp_tgt_base:             .word 0
    .global g_esp_tgt_size
g_esp_tgt_size:             .word 0
    .global g_esp_mc_base
g_esp_mc_base:              .word 0
    .global g_esp_comp_base
g_esp_comp_base:            .word 0
    .global g_esp_comp_size
g_esp_comp_size:            .word 0
    .global g_esp_booted_slot
g_esp_booted_slot:          .word 0
g_esp_active_seq:           .word 0
g_esp_active_dslot:         .word 0
g_esp_active_state:         .word 0
g_esp_ota_write_locked:     .word 0
    .global g_esp_ota_reboot_req
g_esp_ota_reboot_req:       .word 0

    .section .rodata
    .align 4
.Lesp_fw_ver_str:
    .asciz "v1.19.0-asm"
.equ ESP_LBL_VER_LEN, 11

    .align 4
    .global g_esp_flash_ops
g_esp_flash_ops:
    .word esp_fops_read
    .word esp_fops_write
    .word esp_fops_erase
    .word 0

    .align 4
    .global g_esp_ota_vt
g_esp_ota_vt:
    .word esp_vt_capacity
    .word esp_vt_erase
    .word esp_vt_write
    .word esp_vt_read
    .word esp_vt_activate
    .word esp_vt_run_cap
    .word esp_vt_read_run
    .word 0                         /* format_type = 0 (ESP32) */
    .word OTA_ESP_CHIP_ESP32S3      /* chip_id = 0x0009 */
    .word 0                         /* load_addr = 0 */
    .word .Lesp_fw_ver_str          /* fw_ver */

/* ============================================================================
 * IRAM Trampolines to ESP32-S3 ROM spiflash Functions (.iram0.text)
 * Placed in IRAM with interrupts masked (PS.INTLEVEL=15 in a4 across callx8)
 * so SPI1 flash commands never race XIP instruction/literal fetches!
 * Note: ZERO rsmi/rsil if dc232b lacks INTLEVEL=15 -> check g_esp_sim_flash_ptr
 * BEFORE calling these trampolines so dc232b QEMU never enters ROM trampolines!
 * ============================================================================ */
    .section .iram0.text, "ax"
    .align 4
    .type _iram_rom_read, @function
_iram_rom_read:
    entry   sp, 48
    rsil    a5, 15
    movi    a8, ROM_CACHE_SUSPEND_ICACHE
    callx8  a8
    mov     a6, a10                         /* icache_autoload */
    movi    a8, ROM_CACHE_SUSPEND_DCACHE
    callx8  a8
    mov     a7, a10                         /* dcache_autoload */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a8, ROM_SPIFLASH_READ
    callx8  a8
    mov     a2, a10
    mov     a10, a7
    movi    a8, ROM_CACHE_RESUME_DCACHE
    callx8  a8
    mov     a10, a6
    movi    a8, ROM_CACHE_RESUME_ICACHE
    callx8  a8
    wsr     a5, ps
    rsync
    retw.n
    .size _iram_rom_read, .-_iram_rom_read

    .align 4
    .type _iram_rom_unlock_and_erase, @function
_iram_rom_unlock_and_erase:
    /* a2 = sector_num, a3 = &g_esp_flash_unlocked -> a2 = rc */
    entry   sp, 48
    rsil    a5, 15
    movi    a8, ROM_CACHE_SUSPEND_ICACHE
    callx8  a8
    s32i    a10, sp, 0                      /* icache_autoload */
    movi    a8, ROM_CACHE_SUSPEND_DCACHE
    callx8  a8
    s32i    a10, sp, 4                      /* dcache_autoload */
    l32i    a6, a3, 0
    bnez    a6, 1f
    movi    a8, ROM_SPIFLASH_UNLOCK
    callx8  a8
    movi    a6, 1
    s32i    a6, a3, 0
1:
    mov     a10, a2
    movi    a8, ROM_SPIFLASH_ERASE_SECTOR
    callx8  a8
    mov     a2, a10
    l32i    a10, sp, 4
    movi    a8, ROM_CACHE_RESUME_DCACHE
    callx8  a8
    l32i    a10, sp, 0
    movi    a8, ROM_CACHE_RESUME_ICACHE
    callx8  a8
    wsr     a5, ps
    rsync
    retw.n
    .size _iram_rom_unlock_and_erase, .-_iram_rom_unlock_and_erase

    .align 4
    .type _iram_rom_unlock_and_write, @function
_iram_rom_unlock_and_write:
    /* a2 = aligned_addr, a3 = ram_src, a4 = aligned_len, a5 = &g_esp_flash_unlocked -> a2 = rc */
    entry   sp, 48
    rsil    a6, 15
    movi    a8, ROM_CACHE_SUSPEND_ICACHE
    callx8  a8
    s32i    a10, sp, 0
    movi    a8, ROM_CACHE_SUSPEND_DCACHE
    callx8  a8
    s32i    a10, sp, 4
    l32i    a7, a5, 0
    bnez    a7, 1f
    movi    a8, ROM_SPIFLASH_UNLOCK
    callx8  a8
    movi    a7, 1
    s32i    a7, a5, 0
1:
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a8, ROM_SPIFLASH_WRITE
    callx8  a8
    mov     a2, a10
    l32i    a10, sp, 4
    movi    a8, ROM_CACHE_RESUME_DCACHE
    callx8  a8
    l32i    a10, sp, 0
    movi    a8, ROM_CACHE_RESUME_ICACHE
    callx8  a8
    wsr     a6, ps
    rsync
    retw.n
    .size _iram_rom_unlock_and_write, .-_iram_rom_unlock_and_write

/* ============================================================================
 * Main .text Section — RNG, Battery ADC, Flash Primitives & Dual-Slot OTA
 * ============================================================================ */
    .text

/* ----------------------------------------------------------------------------
 * void hal_rng_fill(u8 *buf, u32 len)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_rng_fill
    .type hal_rng_fill, @function
hal_rng_fill:
    entry   sp, 16
    beqz    a2, .Lrng_done
    beqz    a3, .Lrng_done

    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    beqz    a4, .Lrng_hw
    movi    a5, 0x9E3779B9
.Lrng_sim:
    beqz    a3, .Lrng_done
    slli    a6, a5, 13
    xor     a5, a5, a6
    srli    a6, a5, 17
    xor     a5, a5, a6
    slli    a6, a5, 5
    xor     a5, a5, a6
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lrng_sim

.Lrng_hw:
    movi    a4, WDEV_RND_REG
.Lrng_loop:
    beqz    a3, .Lrng_done
    movi    a8, 16
.Lrng_dly:
    addi    a8, a8, -1
    bnez    a8, .Lrng_dly

    l32i    a5, a4, 0
    memw

    movi    a6, 4
.Lrng_byte:
    beqz    a3, .Lrng_done
    s8i     a5, a2, 0
    srli    a5, a5, 8
    addi    a2, a2, 1
    addi    a3, a3, -1
    addi    a6, a6, -1
    bnez    a6, .Lrng_byte
    j       .Lrng_loop

.Lrng_done:
    retw.n
    .size hal_rng_fill, .-hal_rng_fill

/* ----------------------------------------------------------------------------
 * u32 hal_read_batt_mv(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_read_batt_mv
    .type hal_read_batt_mv, @function
hal_read_batt_mv:
    entry   sp, 32

    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lbatt_nom

    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_BATT_CTRL
    l8ui    a6, a4, BCFG_OFF_BATT_POL
    movi    a8, 0xFF
    beq     a5, a8, .Lbatt_sample

    mov     a10, a5
    mov     a11, a6
    call8   hal_gpio_write
    mov     a10, a5
    call8   hal_gpio_set_output
    movi    a10, 2
    call8   hal_delay_ms

.Lbatt_sample:
    movi    a7, SENS_SAR_BASE
    l32i    a7, a7, 0x00
    extui   a7, a7, 0, 12

    movi    a8, 0xFF
    beq     a5, a8, .Lbatt_calc
    mov     a10, a5
    movi    a8, 1
    xor     a11, a6, a8
    call8   hal_gpio_write

.Lbatt_calc:
    beqz    a7, .Lbatt_nom
    movi    a8, 4095
    beq     a7, a8, .Lbatt_nom
    movi    a8, 4900
    mull    a7, a7, a8
    srli    a7, a7, 12
    movi    a8, 3000
    bltu    a7, a8, .Lbatt_nom
    movi    a8, 4300
    bltu    a8, a7, .Lbatt_nom

    /* EMA (alpha=1/4, Q4 fixed-point) + 25 mV hysteresis deadband to prevent status-bar/EPD flicker */
    movi    a4, g_batt_ema_q4
    l32i    a5, a4, 0
    movi    a6, g_batt_rep_mv
    bnez    a5, .Lbatt_ema_upd
    slli    a5, a7, 4
    s32i    a5, a4, 0
    s32i    a7, a6, 0
    mov     a2, a7
    retw.n

.Lbatt_ema_upd:
    srli    a8, a5, 2
    sub     a5, a5, a8
    slli    a8, a7, 2
    add     a5, a5, a8
    s32i    a5, a4, 0
    addi    a5, a5, 8
    srli    a5, a5, 4               /* ema_mv */
    l32i    a8, a6, 0               /* rep_mv */
    sub     a9, a5, a8
    bgez    a9, 1f
    neg     a9, a9
1:  movi    a10, BATT_DEADBAND_MV
    bltu    a9, a10, .Lbatt_keep_rep
    s32i    a5, a6, 0
    mov     a2, a5
    retw.n

.Lbatt_keep_rep:
    mov     a2, a8
    retw.n

.Lbatt_nom:
    movi    a2, 3850
    retw.n
    .size hal_read_batt_mv, .-hal_read_batt_mv

/* ----------------------------------------------------------------------------
 * u32 hal_flash_read(u32 addr=a2, u8 *dst=a3, u32 len=a4) -> 0=ok
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_flash_read
    .type hal_flash_read, @function
hal_flash_read:
    entry   sp, 96
    beqz    a4, .Lxfr_ok0

    movi    a5, g_esp_sim_flash_ptr
    l32i    a5, a5, 0
    beqz    a5, .Lxfr_rom

    movi    a6, g_esp_sim_flash_size
    l32i    a6, a6, 0
    add     a7, a2, a4
    bltu    a7, a2, .Lxfr_err0
    bltu    a6, a7, .Lxfr_err0
    add     a5, a5, a2
.Lxfr_sim_cp:
    l8ui    a8, a5, 0
    s8i     a8, a3, 0
    addi    a5, a5, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    bnez    a4, .Lxfr_sim_cp
.Lxfr_ok0:
    movi    a2, 0
    retw.n
.Lxfr_err0:
    movi    a2, 1
    retw.n

.Lxfr_rom:
    /* sp+0..63 = 64B word-aligned RAM bounce buffer; a2=addr, a3=dst, a4=rem */
.Lxfr_chunk:
    beqz    a4, .Lxfr_ok0
    extui   a5, a2, 0, 2            /* head_off = addr & 3 */
    movi    a8, -4
    and     a6, a2, a8              /* aligned_addr */
    movi    a7, 56
    bltu    a4, a7, 1f
    j       2f
1:  mov     a7, a4                  /* take = min(rem, 56) */
2:
    add     a9, a5, a7
    addi    a9, a9, 3
    and     a12, a9, a8             /* aligned_len */
    mov     a10, a6
    mov     a11, sp
    movi    a8, _iram_rom_read
    callx8  a8
    bnez    a10, .Lxfr_err0

    add     a8, sp, a5
    mov     a9, a7
.Lxfr_bcp:
    l8ui    a10, a8, 0
    s8i     a10, a3, 0
    addi    a8, a8, 1
    addi    a3, a3, 1
    addi    a9, a9, -1
    bnez    a9, .Lxfr_bcp

    add     a2, a2, a7
    sub     a4, a4, a7
    j       .Lxfr_chunk
    .size hal_flash_read, .-hal_flash_read

/* ----------------------------------------------------------------------------
 * u32 hal_flash_write(u32 addr=a2, const u8 *src=a3, u32 len=a4) -> 0=ok
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_flash_write
    .type hal_flash_write, @function
hal_flash_write:
    entry   sp, 96
    beqz    a4, .Lxfw_ok0

    movi    a5, g_esp_sim_flash_ptr
    l32i    a5, a5, 0
    beqz    a5, .Lxfw_rom

    movi    a6, g_esp_sim_flash_size
    l32i    a6, a6, 0
    add     a7, a2, a4
    bltu    a7, a2, .Lxfw_err0
    bltu    a6, a7, .Lxfw_err0
    add     a5, a5, a2
.Lxfw_sim_cp:
    l8ui    a8, a5, 0
    l8ui    a9, a3, 0
    and     a8, a8, a9
    s8i     a8, a5, 0
    addi    a5, a5, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    bnez    a4, .Lxfw_sim_cp
.Lxfw_ok0:
    movi    a2, 0
    retw.n
.Lxfw_err0:
    movi    a2, 1
    retw.n

.Lxfw_rom:
.Lxfw_chunk:
    beqz    a4, .Lxfw_ok0
    mov     a8, sp
    movi    a9, 16
    movi    a10, -1
.Lxfw_ff:
    s32i    a10, a8, 0
    addi    a8, a8, 4
    addi    a9, a9, -1
    bnez    a9, .Lxfw_ff

    extui   a5, a2, 0, 2            /* head_off */
    movi    a7, 56
    bltu    a4, a7, 1f
    j       2f
1:  mov     a7, a4                  /* take = min(rem, 56) */
2:
    add     a8, sp, a5
    mov     a9, a7
.Lxfw_bcp:
    l8ui    a10, a3, 0
    s8i     a10, a8, 0
    addi    a3, a3, 1
    addi    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Lxfw_bcp

    movi    a8, -4
    and     a10, a2, a8             /* aligned_addr */
    mov     a11, sp                 /* ram_src */
    add     a9, a5, a7
    addi    a9, a9, 3
    and     a12, a9, a8             /* aligned_len */
    movi    a13, g_esp_flash_unlocked
    movi    a8, _iram_rom_unlock_and_write
    callx8  a8
    bnez    a10, .Lxfw_err0

    add     a2, a2, a7
    sub     a4, a4, a7
    j       .Lxfw_chunk
    .size hal_flash_write, .-hal_flash_write

/* ----------------------------------------------------------------------------
 * u32 hal_flash_erase_sector(u32 addr=a2) -> 0=ok
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_flash_erase_sector
    .type hal_flash_erase_sector, @function
hal_flash_erase_sector:
    entry   sp, 32
    srli    a3, a2, 12
    slli    a2, a3, 12

    movi    a5, g_esp_sim_flash_ptr
    l32i    a5, a5, 0
    beqz    a5, .Lxfe_rom

    movi    a6, g_esp_sim_flash_size
    l32i    a6, a6, 0
    movi    a7, 4096
    add     a8, a2, a7
    bltu    a8, a2, .Lxfe_err
    bltu    a6, a8, .Lxfe_err
    add     a5, a5, a2
    movi    a9, -1
.Lxfe_sim:
    s32i    a9, a5, 0
    addi    a5, a5, 4
    addi    a7, a7, -4
    bnez    a7, .Lxfe_sim
    movi    a2, 0
    retw.n
.Lxfe_err:
    movi    a2, 1
    retw.n

.Lxfe_rom:
    mov     a10, a3                 /* sector_num = addr >> 12 */
    movi    a11, g_esp_flash_unlocked
    movi    a8, _iram_rom_unlock_and_erase
    callx8  a8
    mov     a2, a10
    retw.n
    .size hal_flash_erase_sector, .-hal_flash_erase_sector

/* FlashOps wrappers for Xtensa storage_fs.S (returns 1=ok, 0=err!) */
    .align 4
    .type esp_fops_read, @function
esp_fops_read:
    entry   sp, 32
    mov     a10, a3
    mov     a11, a4
    mov     a12, a5
    call8   hal_flash_read
    movi    a2, 0
    bnez    a10, 1f
    movi    a2, 1
1:  retw.n
    .size esp_fops_read, .-esp_fops_read

    .align 4
    .type esp_fops_write, @function
esp_fops_write:
    entry   sp, 32
    mov     a10, a3
    mov     a11, a4
    mov     a12, a5
    call8   hal_flash_write
    movi    a2, 0
    bnez    a10, 1f
    movi    a2, 1
1:  retw.n
    .size esp_fops_write, .-esp_fops_write

    .align 4
    .type esp_fops_erase, @function
esp_fops_erase:
    /* a2=ctx, a3=addr, a4=len -> 1=ok, 0=err */
    entry   sp, 32
    beqz    a4, .Lxfoe_ok
    add     a5, a3, a4              /* end */
.Lxfoe_loop:
    bgeu    a3, a5, .Lxfoe_ok
    mov     a10, a3
    call8   hal_flash_erase_sector
    bnez    a10, .Lxfoe_err
    movi    a8, 4096
    add     a3, a3, a8
    j       .Lxfoe_loop
.Lxfoe_ok:
    movi    a2, 1
    retw.n
.Lxfoe_err:
    movi    a2, 0
    retw.n
    .size esp_fops_erase, .-esp_fops_erase

/* ============================================================================
 * u32 hal_esp_ota_crc32(u32 seq=a2) -> u32 crc
 *   ESP-IDF otadata CRC-32: init=0x00000000, poly=0xEDB88320, xorout=0xFFFFFFFF
 * ============================================================================ */
    .align 4
    .global hal_esp_ota_crc32
    .type hal_esp_ota_crc32, @function
hal_esp_ota_crc32:
    entry   sp, 16
    movi    a3, 0                   /* crc = 0x00000000 */
    movi    a4, 0xEDB88320
    movi    a5, 4
.Lxec_byte:
    extui   a6, a2, 0, 8
    xor     a3, a3, a6
    srli    a2, a2, 8
    movi    a7, 8
.Lxec_bit:
    extui   a8, a3, 0, 1
    srli    a3, a3, 1
    beqz    a8, 1f
    xor     a3, a3, a4
1:  addi    a7, a7, -1
    bnez    a7, .Lxec_bit
    addi    a5, a5, -1
    bnez    a5, .Lxec_byte
    movi    a8, -1
    xor     a2, a3, a8
    retw.n
    .size hal_esp_ota_crc32, .-hal_esp_ota_crc32

/* Internal: u32 _esp_parse_entry(const u8 *buf32=a2) -> seq (>0) or 0 */
    .align 4
    .type _esp_parse_entry, @function
_esp_parse_entry:
    entry   sp, 32
    l32i    a3, a2, 0               /* ota_seq */
    beqz    a3, .Lxepe_bad
    movi    a4, -1
    beq     a3, a4, .Lxepe_bad
    l32i    a5, a2, 24              /* ota_state */
    beq     a5, a4, .Lxepe_crc
    movi    a6, 2
    bltu    a6, a5, .Lxepe_bad
.Lxepe_crc:
    l32i    a6, a2, 28              /* expected crc */
    mov     a10, a3
    call8   hal_esp_ota_crc32
    bne     a10, a6, .Lxepe_bad
    mov     a2, a3
    retw.n
.Lxepe_bad:
    movi    a2, 0
    retw.n
    .size _esp_parse_entry, .-_esp_parse_entry

/* ============================================================================
 * u32 hal_esp_ota_init(void) -> booted_slot (0 or 1)
 * ============================================================================ */
    .align 4
    .global hal_esp_ota_init
    .type hal_esp_ota_init, @function
hal_esp_ota_init:
    entry   sp, 96
    /* sp+0..31: e0 / pt entry, sp+32..63: e1 */
    movi    a8, DEF_OTADATA_BASE
    movi    a9, g_esp_otadata_base
    s32i    a8, a9, 0
    movi    a2, DEF_OTA0_BASE       /* a2 = ota0_base */
    movi    a3, DEF_OTA0_SIZE       /* a3 = ota0_size */
    movi    a4, DEF_OTA1_BASE       /* a4 = ota1_base */
    movi    a5, DEF_OTA1_SIZE       /* a5 = ota1_size */
    movi    a8, DEF_MC_BASE
    movi    a9, g_esp_mc_base
    s32i    a8, a9, 0
    movi    a8, DEF_COMP_BASE
    movi    a9, g_esp_comp_base
    s32i    a8, a9, 0
    movi    a8, DEF_COMP_SIZE
    movi    a9, g_esp_comp_size
    s32i    a8, a9, 0

    movi    a6, 0x8000              /* pt_addr */
    movi    a7, 16                  /* max entries */
.Lxeoi_pt:
    beqz    a7, .Lxeoi_pt_done
    mov     a10, a6
    mov     a11, sp
    movi    a12, 32
    call8   hal_flash_read
    bnez    a10, .Lxeoi_pt_done

    l8ui    a8, sp, 0
    movi    a9, 0xAA
    bne     a8, a9, .Lxeoi_pt_done
    l8ui    a8, sp, 1
    movi    a9, 0x50
    bne     a8, a9, .Lxeoi_pt_done

    l8ui    a8, sp, 2               /* type */
    l8ui    a9, sp, 3               /* subtype */
    l32i    a10, sp, 4              /* offset */
    l32i    a11, sp, 8              /* size */
    bnez    a8, .Lxeoi_data

    movi    a12, 0x10
    bne     a9, a12, 1f
    mov     a2, a10
    mov     a3, a11
    j       .Lxeoi_next
1:  movi    a12, 0x11
    bne     a9, a12, .Lxeoi_next
    mov     a4, a10
    mov     a5, a11
    j       .Lxeoi_next

.Lxeoi_data:
    bnei    a8, 1, .Lxeoi_next
    bnez    a9, 2f
    movi    a12, g_esp_otadata_base
    s32i    a10, a12, 0
    j       .Lxeoi_next
2:
    l32i    a12, sp, 12
    l32i    a13, sp, 16
    movi    a14, 0x6873656D         /* "mesh" */
    bne     a12, a14, 3f
    movi    a14, 0x65726F63         /* "core" */
    bne     a13, a14, 3f
    l8ui    a14, sp, 20
    bnez    a14, 3f
    movi    a14, g_esp_mc_base
    s32i    a10, a14, 0
    j       .Lxeoi_next
3:
    movi    a14, 0x706D6F63         /* "comp" */
    bne     a12, a14, .Lxeoi_next
    movi    a14, 0x6F696E61         /* "anio" */
    bne     a13, a14, .Lxeoi_next
    l8ui    a14, sp, 20
    movi    a15, 0x6E               /* 'n' */
    bne     a14, a15, .Lxeoi_next
    l8ui    a14, sp, 21
    bnez    a14, .Lxeoi_next
    movi    a14, g_esp_comp_base
    s32i    a10, a14, 0
    movi    a14, g_esp_comp_size
    s32i    a11, a14, 0

.Lxeoi_next:
    addi    a6, a6, 32
    addi    a7, a7, -1
    j       .Lxeoi_pt

.Lxeoi_pt_done:
    movi    a8, g_esp_otadata_base
    l32i    a6, a8, 0
    mov     a10, a6
    mov     a11, sp
    movi    a12, 32
    call8   hal_flash_read

    movi    a8, 0x1000
    add     a10, a6, a8
    addi    a11, sp, 32
    movi    a12, 32
    call8   hal_flash_read

    mov     a10, sp
    call8   _esp_parse_entry
    mov     a6, a10                 /* seq0 */

    addi    a10, sp, 32
    call8   _esp_parse_entry
    mov     a7, a10                 /* seq1 */

    bnez    a6, .Lxeoi_has_seq
    bnez    a7, .Lxeoi_has_seq
    movi    a8, 0                   /* active_seq = 0 */
    movi    a9, 0xFF                /* active_dslot = 0xFF */
    movi    a10, -1                 /* active_state */
    movi    a11, 0                  /* booted_slot = 0 */
    j       .Lxeoi_set

.Lxeoi_has_seq:
    bltu    a6, a7, .Lxeoi_pick1
    mov     a8, a6
    movi    a9, 0
    l32i    a10, sp, 24
    addi    a11, a6, -1
    extui   a11, a11, 0, 1
    j       .Lxeoi_set

.Lxeoi_pick1:
    mov     a8, a7
    movi    a9, 1
    l32i    a10, sp, 56
    addi    a11, a7, -1
    extui   a11, a11, 0, 1

.Lxeoi_set:
    movi    a12, g_esp_active_seq
    s32i    a8, a12, 0
    movi    a12, g_esp_active_dslot
    s32i    a9, a12, 0
    movi    a12, g_esp_active_state
    s32i    a10, a12, 0
    movi    a12, g_esp_booted_slot
    s32i    a11, a12, 0
    movi    a8, 0
    movi    a12, g_esp_ota_write_locked
    s32i    a8, a12, 0
    movi    a12, g_esp_ota_reboot_req
    s32i    a8, a12, 0

    bnez    a11, .Lxeoi_b1
    movi    a12, g_esp_run_base
    s32i    a2, a12, 0
    movi    a12, g_esp_run_size
    s32i    a3, a12, 0
    movi    a12, g_esp_tgt_base
    s32i    a4, a12, 0
    movi    a12, g_esp_tgt_size
    s32i    a5, a12, 0
    mov     a2, a11
    retw.n
.Lxeoi_b1:
    movi    a12, g_esp_run_base
    s32i    a4, a12, 0
    movi    a12, g_esp_run_size
    s32i    a5, a12, 0
    movi    a12, g_esp_tgt_base
    s32i    a2, a12, 0
    movi    a12, g_esp_tgt_size
    s32i    a3, a12, 0
    mov     a2, a11
    retw.n
    .size hal_esp_ota_init, .-hal_esp_ota_init

/* ============================================================================
 * u32 hal_esp_ota_select_slot(u32 slot=a2, u32 state=a3) -> 1=ok, 0=err
 * ============================================================================ */
    .align 4
    .global hal_esp_ota_select_slot
    .type hal_esp_ota_select_slot, @function
hal_esp_ota_select_slot:
    entry   sp, 64
    extui   a2, a2, 0, 1            /* slot (0/1) */

    movi    a8, g_esp_active_dslot
    l32i    a8, a8, 0
    movi    a9, 0xFF
    bne     a8, a9, .Lxess_has

    movi    a4, 0                   /* write_dslot = 0 */
    addi    a5, a2, 1               /* new_seq = slot + 1 */
    j       .Lxess_wr

.Lxess_has:
    movi    a9, g_esp_active_seq
    l32i    a9, a9, 0
    addi    a10, a9, -1
    extui   a10, a10, 0, 1          /* cur_slot */
    bne     a2, a10, .Lxess_sw
    mov     a4, a8
    mov     a5, a9
    j       .Lxess_wr

.Lxess_sw:
    movi    a10, 1
    xor     a4, a8, a10             /* alternate dslot */
    addi    a5, a9, 1               /* active_seq + 1 */

.Lxess_wr:
    s32i    a5, sp, 0
    movi    a8, -1
    s32i    a8, sp, 4
    s32i    a8, sp, 8
    s32i    a8, sp, 12
    s32i    a8, sp, 16
    s32i    a8, sp, 20
    s32i    a3, sp, 24
    mov     a10, a5
    call8   hal_esp_ota_crc32
    s32i    a10, sp, 28

    movi    a8, g_esp_otadata_base
    l32i    a8, a8, 0
    slli    a9, a4, 12
    add     a6, a8, a9              /* sector_addr */

    mov     a10, a6
    call8   hal_flash_erase_sector
    bnez    a10, .Lxess_err

    mov     a10, a6
    mov     a11, sp
    movi    a12, 32
    call8   hal_flash_write
    bnez    a10, .Lxess_err

    movi    a8, g_esp_active_seq
    s32i    a5, a8, 0
    movi    a8, g_esp_active_dslot
    s32i    a4, a8, 0
    movi    a8, g_esp_active_state
    s32i    a3, a8, 0
    movi    a2, 1
    retw.n
.Lxess_err:
    movi    a2, 0
    retw.n
    .size hal_esp_ota_select_slot, .-hal_esp_ota_select_slot

/* ============================================================================
 * u32 hal_esp_ota_boot_trial(void) -> 0=normal, 1=trial_ok, 2=rolled_back
 * ============================================================================ */
    .align 4
    .global hal_esp_ota_boot_trial
    .type hal_esp_ota_boot_trial, @function
hal_esp_ota_boot_trial:
    entry   sp, 96
    movi    a8, g_esp_mc_base
    l32i    a2, a8, 0
    movi    a8, 0x8000
    add     a2, a2, a8              /* addr0 */
    movi    a8, 0x1000
    add     a3, a2, a8              /* addr1 */

    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    movi    a14, 64
    call8   mc_storage_load_pair_safe
    movi    a8, 3
    blt     a10, a8, .Lxebt_norm

    mov     a4, a10                 /* save_len */
    movi    a8, 7
    bge     a4, a8, 1f
    movi    a9, 0
    s8i     a9, sp, 3
    s8i     a9, sp, 4
    s8i     a9, sp, 5
    s8i     a9, sp, 6
    movi    a4, 7
1:
    l8ui    a6, sp, 0               /* trial_slot */
    movi    a8, 0xFF
    beq     a6, a8, .Lxebt_norm

    movi    a8, g_esp_booted_slot
    l32i    a5, a8, 0               /* booted_slot */
    l8ui    a7, sp, 2               /* boots */

    bne     a6, a5, .Lxebt_other

    movi    a8, 0xFE
    beq     a7, a8, .Lxebt_norm
    bgeui   a7, 3, .Lxebt_rb

    addi    a7, a7, 1
    s8i     a7, sp, 2
    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    mov     a14, a4
    call8   mc_storage_save_pair_safe
    movi    a2, 1
    retw.n

.Lxebt_other:
    movi    a8, 0xFF
    s8i     a8, sp, 0
    movi    a8, 0
    s8i     a8, sp, 1
    s8i     a8, sp, 2
    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    mov     a14, a4
    call8   mc_storage_save_pair_safe
    movi    a2, 0
    retw.n

.Lxebt_rb:
    movi    a8, 1
    xor     a6, a5, a8              /* prev_slot = 1 - booted */
    s8i     a5, sp, 0
    s8i     a6, sp, 1
    movi    a8, 0xFF
    s8i     a8, sp, 2
    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    mov     a14, a4
    call8   mc_storage_save_pair_safe

    mov     a10, a6
    movi    a11, ESP_OTA_STATE_VALID
    call8   hal_esp_ota_select_slot
    beqz    a10, .Lxebt_rb_out

    movi    a8, 0xFE
    s8i     a8, sp, 2
    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    mov     a14, a4
    call8   mc_storage_save_pair_safe

.Lxebt_rb_out:
    movi    a8, 1
    movi    a9, g_esp_ota_write_locked
    s32i    a8, a9, 0
    movi    a8, 2
    movi    a9, g_esp_ota_reboot_req
    s32i    a8, a9, 0
    movi    a2, 2
    retw.n

.Lxebt_norm:
    movi    a2, 0
    retw.n
    .size hal_esp_ota_boot_trial, .-hal_esp_ota_boot_trial

/* ============================================================================
 * u32 hal_esp_ota_confirm(void) -> 1=ok, 0=err
 * ============================================================================ */
    .align 4
    .global hal_esp_ota_confirm
    .type hal_esp_ota_confirm, @function
hal_esp_ota_confirm:
    entry   sp, 96
    movi    a8, g_esp_mc_base
    l32i    a2, a8, 0
    movi    a8, 0x8000
    add     a2, a2, a8
    movi    a8, 0x1000
    add     a3, a2, a8

    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    movi    a14, 64
    call8   mc_storage_load_pair_safe
    movi    a8, 3
    blt     a10, a8, .Lxec_ota

    mov     a4, a10
    l8ui    a6, sp, 0
    movi    a8, 0xFF
    beq     a6, a8, .Lxec_ota
    l8ui    a7, sp, 2
    beq     a7, a8, .Lxec_fail
    movi    a8, 0xFE
    beq     a7, a8, .Lxec_fail

    movi    a8, 7
    bge     a4, a8, 1f
    movi    a9, 0
    s8i     a9, sp, 3
    s8i     a9, sp, 4
    s8i     a9, sp, 5
    s8i     a9, sp, 6
    movi    a4, 7
1:
    movi    a8, 0xFF
    s8i     a8, sp, 0
    movi    a8, 0
    s8i     a8, sp, 1
    s8i     a8, sp, 2
    movi    a10, g_esp_flash_ops
    mov     a11, a2
    mov     a12, a3
    mov     a13, sp
    mov     a14, a4
    call8   mc_storage_save_pair_safe

.Lxec_ota:
    movi    a8, g_esp_active_dslot
    l32i    a8, a8, 0
    movi    a9, 0xFF
    beq     a8, a9, .Lxec_ok
    movi    a8, g_esp_active_state
    l32i    a8, a8, 0
    bnei    a8, ESP_OTA_STATE_VALID, .Lxec_wr_val
.Lxec_ok:
    movi    a2, 1
    retw.n
.Lxec_wr_val:
    movi    a8, g_esp_booted_slot
    l32i    a10, a8, 0
    movi    a11, ESP_OTA_STATE_VALID
    call8   hal_esp_ota_select_slot
    mov     a2, a10
    retw.n
.Lxec_fail:
    movi    a2, 0
    retw.n
    .size hal_esp_ota_confirm, .-hal_esp_ota_confirm

/* ============================================================================
 * OtaTargetVtable Callbacks for Dual-Slot ESP32-S3 OTA
 * ============================================================================ */
    .align 4
    .type esp_vt_capacity, @function
esp_vt_capacity:
    entry   sp, 16
    movi    a8, g_esp_tgt_size
    l32i    a2, a8, 0
    retw.n
    .size esp_vt_capacity, .-esp_vt_capacity

    .align 4
    .type esp_vt_run_cap, @function
esp_vt_run_cap:
    entry   sp, 16
    movi    a8, g_esp_run_size
    l32i    a2, a8, 0
    retw.n
    .size esp_vt_run_cap, .-esp_vt_run_cap

    .align 4
    .type esp_vt_erase, @function
esp_vt_erase:
    /* a2=ctx, a3=off, a4=len -> 1=ok, 0=err */
    entry   sp, 32
    movi    a8, g_esp_ota_write_locked
    l32i    a8, a8, 0
    bnez    a8, .Lxvte_err
    beqz    a4, .Lxvte_ok
    movi    a8, g_esp_tgt_size
    l32i    a8, a8, 0
    add     a9, a3, a4
    bltu    a9, a3, .Lxvte_err
    bltu    a8, a9, .Lxvte_err

    movi    a8, g_esp_tgt_base
    l32i    a8, a8, 0
    add     a5, a8, a3
    add     a6, a5, a4
.Lxvte_loop:
    bgeu    a5, a6, .Lxvte_ok
    mov     a10, a5
    call8   hal_flash_erase_sector
    bnez    a10, .Lxvte_err
    movi    a8, 4096
    add     a5, a5, a8
    j       .Lxvte_loop
.Lxvte_ok:
    movi    a2, 1
    retw.n
.Lxvte_err:
    movi    a2, 0
    retw.n
    .size esp_vt_erase, .-esp_vt_erase

    .align 4
    .type esp_vt_write, @function
esp_vt_write:
    /* a2=ctx, a3=off, a4=src, a5=len -> 1=ok, 0=err */
    entry   sp, 32
    movi    a8, g_esp_ota_write_locked
    l32i    a8, a8, 0
    bnez    a8, .Lxvtw_err
    movi    a8, g_esp_tgt_size
    l32i    a8, a8, 0
    add     a9, a3, a5
    bltu    a9, a3, .Lxvtw_err
    bltu    a8, a9, .Lxvtw_err
    movi    a8, g_esp_tgt_base
    l32i    a8, a8, 0
    add     a10, a8, a3
    mov     a11, a4
    mov     a12, a5
    call8   hal_flash_write
    movi    a2, 0
    bnez    a10, 1f
    movi    a2, 1
1:  retw.n
.Lxvtw_err:
    movi    a2, 0
    retw.n
    .size esp_vt_write, .-esp_vt_write

    .align 4
    .type esp_vt_read, @function
esp_vt_read:
    entry   sp, 32
    movi    a8, g_esp_tgt_size
    l32i    a8, a8, 0
    add     a9, a3, a5
    bltu    a9, a3, .Lxvtr_err
    bltu    a8, a9, .Lxvtr_err
    movi    a8, g_esp_tgt_base
    l32i    a8, a8, 0
    add     a10, a8, a3
    mov     a11, a4
    mov     a12, a5
    call8   hal_flash_read
    movi    a2, 0
    bnez    a10, 1f
    movi    a2, 1
1:  retw.n
.Lxvtr_err:
    movi    a2, 0
    retw.n
    .size esp_vt_read, .-esp_vt_read

    .align 4
    .type esp_vt_read_run, @function
esp_vt_read_run:
    entry   sp, 32
    movi    a8, g_esp_run_size
    l32i    a8, a8, 0
    add     a9, a3, a5
    bltu    a9, a3, .Lxvtr_err
    bltu    a8, a9, .Lxvtr_err
    movi    a8, g_esp_run_base
    l32i    a8, a8, 0
    add     a10, a8, a3
    mov     a11, a4
    mov     a12, a5
    call8   hal_flash_read
    movi    a2, 0
    bnez    a10, 1f
    movi    a2, 1
1:  retw.n
    .size esp_vt_read_run, .-esp_vt_read_run

    .align 4
    .type esp_vt_activate, @function
esp_vt_activate:
    /* a2=ctx, a3=size, a4=allow_no_rb -> OTA_ERR_OK(0) / OTA_ERR_FLASH_ERROR(5) */
    entry   sp, 96
    movi    a8, g_esp_ota_write_locked
    l32i    a8, a8, 0
    bnez    a8, .Lxvta_err

    movi    a8, g_esp_mc_base
    l32i    a5, a8, 0
    movi    a8, 0x8000
    add     a5, a5, a8              /* addr0 */
    movi    a8, 0x1000
    add     a6, a5, a8              /* addr1 */

    movi    a7, 0                   /* skip = 0 */
    movi    a10, g_esp_flash_ops
    mov     a11, a5
    mov     a12, a6
    mov     a13, sp
    movi    a14, 64
    call8   mc_storage_load_pair_safe
    movi    a8, 7
    blt     a10, a8, 1f
    l8ui    a7, sp, 3
    l8ui    a8, sp, 4
    l8ui    a9, sp, 5
    l8ui    a10, sp, 6
    slli    a8, a8, 8
    slli    a9, a9, 16
    slli    a10, a10, 24
    or      a7, a7, a8
    or      a7, a7, a9
    or      a7, a7, a10
1:
    movi    a8, g_esp_booted_slot
    l32i    a4, a8, 0               /* booted */
    movi    a8, 1
    xor     a8, a4, a8              /* tgt_slot */
    s8i     a8, sp, 0
    s8i     a4, sp, 1
    movi    a8, 0
    s8i     a8, sp, 2
    s8i     a7, sp, 3
    srli    a8, a7, 8
    s8i     a8, sp, 4
    extui   a8, a7, 16, 8
    s8i     a8, sp, 5
    extui   a8, a7, 24, 8
    s8i     a8, sp, 6

    movi    a8, .Lesp_fw_ver_str
    addi    a9, sp, 7
    movi    a10, ESP_LBL_VER_LEN
2:  l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, 2b

    movi    a10, g_esp_flash_ops
    mov     a11, a5
    mov     a12, a6
    mov     a13, sp
    movi    a14, (7 + ESP_LBL_VER_LEN)
    call8   mc_storage_save_pair_safe
    beqz    a10, .Lxvta_err

    movi    a8, 1
    xor     a10, a4, a8             /* tgt_slot */
    movi    a11, ESP_OTA_STATE_NEW
    call8   hal_esp_ota_select_slot
    beqz    a10, .Lxvta_err

    movi    a8, 1
    movi    a9, g_esp_ota_write_locked
    s32i    a8, a9, 0
    movi    a9, g_esp_ota_reboot_req
    s32i    a8, a9, 0
    movi    a2, OTA_ERR_OK
    retw.n
.Lxvta_err:
    movi    a2, OTA_ERR_FLASH_ERROR
    retw.n
    .size esp_vt_activate, .-esp_vt_activate
