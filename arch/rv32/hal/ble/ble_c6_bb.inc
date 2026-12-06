/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ESP32-C6)
 * ESP32-C6 BLE 5.3 Hardware Baseband, RFPLL Auto-Sequencer, Coex & MAC Init
 *
 * Included by arch/rv32/hal/ble_c6.S.
 * ZERO Espressif .a blobs! Calls ESP32-C6 Mask ROM PHY (0x40001xxx) directly
 * and programs BT_BB v2 (0x600A2000), Coex PTI v2 (0x600A0018), BLE_TIMER
 * (0x600AE000), and BLE 5.3 HW MAC (0x600A1000) directly via MMIO.
 *
 * Exports (internal to ble_c6.S):
 *   c6_ble_hw_init(const u8 *bdaddr6) -> i32 (0=ok)
 *   c6_ble_hw_deinit(void)
 *   c6_ble_hw_set_bdaddr(const u8 *bdaddr6)
 *   c6_ble_hw_now_us(void) -> u32 (1 MHz BLE MAC hardware tick)
 * ============================================================================ */

/* --- ESP32-C6 Hardware Bases --- */
.equ C6_BLE_MAC_BASE,           0x600A1000
.equ C6_BT_BB_BASE,             0x600A2000
.equ C6_BLE_ETM_BASE,           0x600A8800
.equ C6_MODEM_SYSCON_BASE,      0x600A9800
.equ C6_BLE_TIMER_BASE,         0x600AE000
.equ C6_MODEM_LPCON_BASE,       0x600AF000
.equ C6_INTMTX_BASE,            0x60010000
.equ C6_PLIC_MX_BASE,           0x20001000

/* --- ESP32-C6 BLE MAC Register Offsets (from 0x600A1000) --- */
.equ C6_BM_SCHED_START,         0x028       /* write 1 -> kick HW scheduler */
.equ C6_BM_MAC_EN,              0x030       /* write 1 -> enable BLE MAC */
.equ C6_BM_INT_EN0,             0x304       /* main IRQ enable */
.equ C6_BM_INT_CLR0,            0x308       /* main IRQ clear */
.equ C6_BM_INT_ST0,             0x30C       /* main IRQ status */
.equ C6_BM_INT_EN1,             0x314       /* sub IRQ enable */
.equ C6_BM_INT_CLR1,            0x318       /* sub IRQ clear */
.equ C6_BM_INT_ST1,             0x31C       /* sub IRQ status */
.equ C6_BM_COEX_PTI,            0x750       /* coex PTI register */
.equ C6_BM_BDADDR_PUB_LO,       0x80C       /* public BD_ADDR [31:0] */
.equ C6_BM_BDADDR_PUB_HI,       0x810       /* public BD_ADDR [47:32] */
.equ C6_BM_SRAM_BASE,           0x844       /* HP SRAM DMA base (0x40800000) */
.equ C6_BM_RESOLV_LIST,         0x880       /* resolving list base */
.equ C6_BM_AUX_PTR,             0x8A0       /* aux word ptr (=1) */
.equ C6_BM_SCHED_HEAD,          0x8FC       /* first sch_entry 20-bit offset */
.equ C6_BM_SCHED_CUR,           0x900       /* current executing sch_entry */
.equ C6_BM_SCHED_NEXT,          0x904       /* next sch_entry */
.equ C6_BM_SCHED_LOCK,          0x90C       /* schedule lock/status */
.equ C6_BM_TIME_CUR,            0x924       /* 32-bit 1 MHz BLE MAC tick */
.equ C6_BM_TIME_CTRL,           0x928       /* bit31=load/start 1 MHz timer */
.equ C6_BM_TIME_LOAD,           0x92C       /* initial tick value */
.equ C6_BM_SOFT_RST,            0xFF0       /* 0=reset, 1=release */

/* --- ESP32-C6 Mask ROM PHY Functions (esp32c6.rom.phy.ld) --- */
.equ ROM_C6_FREQ_MOD_RESETN,    0x40001148
.equ ROM_C6_FREQ_CHAN_EN_SW,    0x4000114C
.equ ROM_C6_WRITE_CHAN_FREQ,    0x40001150
.equ ROM_C6_GET_FREQ_MEM_PARAM, 0x40001154
.equ ROM_C6_GET_FREQ_MEM_ADDR,  0x40001158
.equ ROM_C6_FREQ_I2C_NUM_ADDR,  0x40001170
.equ ROM_C6_FREQ_I2C_WR_SET,    0x40001174
.equ ROM_C6_GET_RF_FREQ_INIT,   0x40001184
.equ ROM_C6_PHY_EN_HW_FREQ,     0x40001188
.equ ROM_C6_PHY_DIS_HW_FREQ,    0x4000118C
.equ ROM_C6_ANT_BTTX_CFG,       0x400011EC
.equ ROM_C6_ANT_BTRX_CFG,       0x400011F0
.equ ROM_C6_SET_RFPLL_FREQ,     0x40001238
.equ ROM_C6_WRITE_PLL_CAP,      0x40001248
.equ ROM_C6_READ_PLL_CAP,       0x4000124C
.equ ROM_C6_BT_TX_PWCTRL_INIT,  0x4000129C
.equ ROM_C6_CHIP_I2C_RD,        0x400012B8
.equ ROM_C6_CHIP_I2C_WR2,       0x400012C0
.equ ROM_C6_DISABLE_AGC2,       0x40001338
.equ ROM_C6_ENABLE_AGC2,        0x4000133C
.equ ROM_C6_BT_GAIN_OFFSET,     0x40001364
.equ ROM_C6_PHY_BBPLL_CAL2,     0x400013AC
.equ ROM_C6_BT_FILTER_REG,      0x400013BC
.equ ROM_C6_ETS_DELAY_US2,      0x40000018

    .weak hal_c6_phy_init
    .weak g_c6_wifi_up
    .weak g_c6_wifi_ch
    .weak hal_wifi_set_channel
    .weak g_c6_phy_param
    .weak g_c6_phy_funcs
    .weak g_c6_wifi_up

/* --- Static BSS for BLE Hardware State --- */
    .section .bss.ble_c6_bb, "aw", @nobits
    .balign 4
    .globl g_c6_ble_up
g_c6_ble_up:
    .space 4                        /* 1 while native C6 BLE HW is active */
g_c6_ble_hw_inited:
    .space 4                        /* 1 once RFPLL/BT_BB tables initialized */
    .balign 16
g_c6_ble_dummy_one:
    .space 16                       /* word[0] = 1 for 0x600A18A0 */
    .balign 16
g_c6_ble_resolv_dummy:
    .space 64                       /* empty resolving list for 0x600A1880 */

/* ============================================================================
 * Read-Only Silicon Register Init Tables (addr, and_mask, or_val)
 * Terminated by addr == 0.
 * Extracted bit-exact from ESP32-C6 BT_BB v2, Coex PTI v2 & BLE MAC init.
 * ============================================================================ */
    .section .rodata.ble_c6_bb, "a", @progbits
    .balign 4

/* BLE channel (0..39) -> RF frequency offset from 2402 MHz (0..78) */
.Lc6_ble_chan_freq_tbl:
    .byte 0x02, 0x04, 0x06, 0x08, 0x0A, 0x0C, 0x0E, 0x10
    .byte 0x12, 0x14, 0x16, 0x1A, 0x1C, 0x1E, 0x20, 0x22
    .byte 0x24, 0x26, 0x28, 0x2A, 0x2C, 0x2E, 0x30, 0x32
    .byte 0x34, 0x36, 0x38, 0x3A, 0x3C, 0x3E, 0x40, 0x42
    .byte 0x44, 0x46, 0x48, 0x4A, 0x4C, 0x00, 0x18, 0x4E

    .balign 4
/* 10-entry HW RFPLL I2C auto-sequencer descriptor arrays */
.Lc6_freq_i2c_blk:
    .byte 98, 98, 99, 99, 99, 99, 99, 99, 98, 103
.Lc6_freq_i2c_reg:
    .byte 1, 2, 0, 6, 5, 4, 3, 0, 11, 3
.Lc6_freq_i2c_typ:
    .byte 32, 33, 16, 34, 35, 36, 37, 17, 18, 0

    .balign 4
/* BT_BB v2 + Coex PTI v2 Register Table: (u32 addr, u32 and_mask, u32 or_val) */
.Lc6_btbb_init_tbl:
    .word 0x600A0018, 0x00000000, 0x06400010   /* coex_pti_v2 */
    .word 0x600A08FC, 0xFFFF00FF, 0x0000C800
    .word 0x600A2000, 0xFFFFFFFE, 0x00000001
    .word 0x600A2008, 0xE001FFFF, 0x02000000
    .word 0x600A200C, 0x0000007F, 0x0199A100
    .word 0x600A2010, 0xFFFFE003, 0x00000320   /* bt_bb_set_le_tx_on_delay(30) */
    .word 0x600A2014, 0xFF00FFFF, 0x000C0000
    .word 0x600A2018, 0xFFFF0000, 0x0000280A
    .word 0x600A2020, 0xFFFC03C0, 0x00019C06
    .word 0x600A2024, 0x83FFFFFF, 0x30000000
    .word 0x600A2028, 0xFFFFFFC3, 0x00000000
    .word 0x600A202C, 0xFFFFF009, 0x00000DC4
    .word 0x600A2030, 0xFFFFFFC0, 0x00000003
    .word 0x600A2034, 0x0000FFFF, 0x77770000
    .word 0x600A2038, 0xFFFFF87F, 0x00000300
    .word 0x600A204C, 0xFFFFFFFB, 0x00000004
    .word 0x600A2050, 0xFFFFF800, 0x00000000
    .word 0x600A2054, 0xFFFFFFE0, 0x00000014
    .word 0x600A2058, 0xFFFFFFF3, 0x0000000C
    .word 0x600A2060, 0x03FFFFFF, 0x10000000
    .word 0x600A2064, 0xFC000003, 0x00310908
    .word 0x600A2068, 0x0000000F, 0x10D9B870
    .word 0x600A20BC, 0x7FFFFFFF, 0x80000000
    .word 0x600A20C0, 0xFFFFFFFD, 0x00000000
    .word 0x600A20E0, 0x00000003, 0x000428B8   /* Gauss 1M */
    .word 0x600A20E4, 0x00000003, 0x4DB1EC60
    .word 0x600A20E8, 0x000003FF, 0x9CD9C000
    .word 0x600A20EC, 0x000003FF, 0xEC5F1C00
    .word 0x600A20F0, 0x000000FF, 0x000E6900   /* Gauss 2M */
    .word 0x600A20F4, 0x00000000, 0x962D3F8F
    .word 0x600A20F8, 0x8000001F, 0x0214F060
    .word 0x600A20FC, 0x80007FFF, 0x12210000
    .word 0x600A2100, 0xF33FFFFF, 0x00400000
    .word 0x600A2800, 0xFFF1E3FF, 0x000E1C00
    .word 0x600A2824, 0xF01FFFFF, 0x01400000
    .word 0x600A2828, 0xF0003F80, 0x05A2C02D
    .word 0x600A282C, 0xFFFFF01F, 0x00000140
    .word 0x600A2840, 0xFFC003FF, 0x0039C800
    .word 0x600A2844, 0xE0000000, 0x1AD00810
    .word 0x600A2848, 0x0000FFFF, 0x50500000
    .word 0x600A284C, 0xFBFFFFFF, 0x00000000
    .word 0x600A2854, 0xFFFFFE02, 0x000000C9
    .word 0x600A2868, 0x0000C000, 0x50503AAA
    .word 0x600A286C, 0x00FFFFFF, 0x0F000000
    .word 0x600A2884, 0x007FFFFF, 0xF4800000
    .word 0x600A2888, 0xCFFBFFFF, 0x00040000
    .word 0x600A288C, 0xDFFFFFFF, 0x00000000
    .word 0x600A2894, 0x00003FFF, 0xE7738000
    .word 0x600A2898, 0xFFFF8000, 0x000019CE
    .word 0x600A289C, 0xFF000000, 0x00339DCE
    .word 0x600A28A0, 0xC0000000, 0x249C5A00
    .word 0x600A28A8, 0xFF83FFFF, 0x00100000
    .word 0x600A28AC, 0x8007FFFF, 0x44380000
    .word 0x600A28B0, 0x0000000F, 0xE77394A0
    .word 0x600A28B4, 0x000000FF, 0xE7739500
    .word 0x600A28B8, 0xFFF000FF, 0x00088700
    .word 0x600A28BC, 0x7FFFFE1F, 0x800000A0
    .word 0x600A28C0, 0x0000001F, 0x9C752940
    .word 0x600A28C4, 0x000003FF, 0x9CA7BC00
    .word 0x600A28C8, 0x80001FFF, 0x7DB4C000
    .word 0x600A28D0, 0x0000000F, 0x3C5050A0
    .word 0x600A28D4, 0x01FFFFFF, 0x14000000
    .word 0x600A28DC, 0xEFFE0003, 0x1001B6D8
    .word 0x600A28E0, 0x00000000, 0x14141414
    .word 0x600A28E4, 0x00000000, 0x19ECECEC
    .word 0x600A28E8, 0x000003FF, 0xECE70C00
    .word 0x600A28EC, 0x00000000, 0x5A2DA6D3
    .word 0x600A28F0, 0x0000FFFF, 0xA0A60000
    .word 0x600A28F4, 0x00100FFF, 0x0500A000
    .word 0x600A2C00, 0x00000FFF, 0x0199A000
    .word 0x600A2C04, 0x0000F403, 0x0BB80284
    .word 0x600A2C08, 0x00000000, 0x17700BB8
    .word 0x600A2C0C, 0xFFE000FF, 0x001EBE00
    .word 0x600A2C10, 0x00001FFF, 0xF434C000
    .word 0x600A2C14, 0xFFFFFFFD, 0x00000000
    .word 0x600A2C18, 0xFFFFF800, 0x000007AF
    .word 0x600A2C34, 0x80000000, 0x7E1FDA00
    .word 0x600A2C48, 0x403FFFFF, 0x28400000
    .word 0x600A3104, 0xFFFFFC00, 0x00000023
    .word 0x600A310C, 0xFFFFFFC0, 0x00000000
    .word 0x600A3110, 0xFFFFF800, 0x00000032
    .word 0x600A3114, 0xFFFFFC00, 0x0000007F
    .word 0x600A4C24, 0x7FFFFFFF, 0x00000000
    .word 0x600A7CD0, 0xFFF0FFF0, 0x000F000F   /* bb_reg_init_new + btbb_wifi_bb_cfg2 */
    .word 0x600A7C00, 0xFFFFFDFF, 0x00000200   /* bb_reg_init_new bit 9 */
    .word 0x600A0834, 0x00000000, 0x21240000
    .word 0x600A2080, 0x00000000, 0x000D8000
    .word 0x600A2088, 0x00000000, 0x0003FC3A
    .word 0x600A2110, 0x00000000, 0x007F8000
    .word 0x600A286C, 0x00000000, 0x0F003200
    .word 0x600A981C, 0xFFFFF7FF, 0x00000800   /* WIFI_BB_CFG: bit11=1 (preserve bit1 if Wi-Fi active!) */
    .word 0x600A00C0, 0xE7FFFFFF, 0x00000000   /* bb_init: clear bits 27..28 */
    .word 0x6000E000, 0xDFFFFFFF, 0x00000000   /* bb_init: clear bit 29 */
    .word 0, 0, 0

/* ESP32-C6 BLE 5.3 Hardware MAC Register Init Table (r_ble_phy_init_registers) */
.Lc6_blemac_init_tbl:
    .word 0x600A1FF0, 0x00000000, 0x00000000   /* soft reset assert */
    .word 0x600A1FF0, 0x00000000, 0x00000001   /* soft reset release */
    .word 0x600A1304, 0x00020000, 0x00000000   /* mask IRQs except bit17 */
    .word 0x600A1308, 0x00000000, 0xFFFFFFFF   /* clear all IRQs */
    .word 0x600A1650, 0xFF00FF00, 0x00280028   /* tx/rx ramp_up = 40 us */
    .word 0x600A1538, 0x00000000, 0x0000065B
    .word 0x600A1844, 0x00000000, 0x40800000   /* HP SRAM DMA base */
    .word 0x600A18A4, 0x00000000, 0x02020202
    .word 0x600A18A8, 0x00000000, 0x02020202
    .word 0x600A18AC, 0x00000000, 0x00FF0002
    .word 0x600A185C, 0x00000000, 0x00000008
    .word 0x600A1654, 0xFF8080FF, 0x00B28100
    .word 0x600A1134, 0x00000000, 0x00000000
    .word 0x600A8810, 0x00000000, 0x00020000
    .word 0x600A9400, 0x00000000, 0x00080408
    .word 0x600A1800, 0x00000000, 0x80000000
    .word 0x600A1940, 0x00000000, 0x000003E8   /* 1000 */
    .word 0x600A1950, 0xFF000000, 0x00440304
    .word 0x600A1954, 0x00000000, 0x0A0F0404
    .word 0x600A195C, 0x00000000, 0x04040304
    .word 0x600A1958, 0x00000000, 0x04040304
    .word 0x600A1858, 0x00000000, 0x000F000F
    .word 0x600A1864, 0x00000000, 0x00000401
    .word 0x600A194C, 0xFFFFFF00, 0x0000002A
    .word 0x600A1908, 0xFFFF0000, 0x00002314
    .word 0x600A191C, 0x00000000, 0x00000001
    .word 0x600A1034, 0x00000000, 0x00000001
    .word 0x600A1038, 0x00000000, 0x00000001
    .word 0x600A1928, 0xFFFFFFF0, 0x00000004
    .word 0x600A8808, 0x00000000, 0x00000008
    .word 0x600A8830, 0x00000000, 0x00000032
    .word 0x600A8834, 0x00000000, 0x0000000F
    .word 0x600A8808, 0x00000000, 0x00000010
    .word 0x600A8838, 0x00000000, 0x00000032
    .word 0x600A883C, 0x00000000, 0x00000011
    .word 0x600A8808, 0x00000000, 0x00000020
    .word 0x600A8840, 0x00000000, 0x00000030
    .word 0x600A8844, 0x00000000, 0x00000012
    .word 0x600A1B20, 0x00000000, 0x00000100
    .word 0x600A1B24, 0x00000000, 0x000FFFFF
    .word 0x600A1B20, 0x7FFFFFFF, 0x80000000
    .word 0x600A1A0C, 0xFFF37F37, 0x000C80C8
    .word 0x600A1A08, 0x7FFFFFFF, 0x80000000
    .word 0x600A8818, 0x00000000, 0x00000008
    .word 0x600A881C, 0x00000000, 0x00000014
    .word 0x600A8804, 0x00000000, 0x00000001
    .word 0, 0, 0

/* ============================================================================
 * Internal Helper: _c6_apply_rmw_tbl(const u32 *tbl)
 *   Applies (addr, and_mask, or_val) triples until addr == 0.
 *   If and_mask == 0, performs a direct write (skips MMIO read).
 * ============================================================================ */
    .section .text.ble_c6_bb, "ax", @progbits
    .balign 4
_c6_apply_rmw_tbl:
    lw      t0, 0(a0)
    beqz    t0, .Lrmw_done
    lw      t1, 4(a0)
    lw      t2, 8(a0)
    beqz    t1, .Lrmw_wr
    lw      t3, 0(t0)
    and     t3, t3, t1
    or      t2, t3, t2
.Lrmw_wr:
    sw      t2, 0(t0)
    addi    a0, a0, 12
    j       _c6_apply_rmw_tbl
.Lrmw_done:
    ret

/* ============================================================================
 * u32 c6_ble_hw_now_us(void)
 *   Reads the 32-bit 1 MHz BLE MAC hardware timer (0x600A1924).
 * ============================================================================ */
    .balign 4
c6_ble_hw_now_us:
    li      t0, (C6_BLE_MAC_BASE + C6_BM_TIME_CUR)
    lw      a0, 0(t0)
    ret

/* ============================================================================
 * void c6_ble_hw_set_bdaddr(const u8 *bdaddr6)
 *   Programs 6-byte public BD_ADDR (air LSB-first) into 0x600A180C..10.
 * ============================================================================ */
    .balign 4
c6_ble_hw_set_bdaddr:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0)
    slli    t1, t1, 8
    or      t0, t0, t1
    lbu     t1, 2(a0)
    slli    t1, t1, 16
    or      t0, t0, t1
    lbu     t1, 3(a0)
    slli    t1, t1, 24
    or      t0, t0, t1
    lbu     t2, 4(a0)
    lbu     t3, 5(a0)
    slli    t3, t3, 8
    or      t2, t2, t3
    li      t4, (C6_BLE_MAC_BASE + C6_BM_BDADDR_PUB_LO)
    sw      t0, 0(t4)
    sw      t2, 4(t4)
    ret

/* Internal: _c6_freq_i2c_mem_write(u32 addr, u32 data24, u32 mask3)
 *   Bit-exact equivalent of freq_i2c_mem_write_new on 0x600A00C0/D0. */
    .balign 4
_c6_freq_i2c_mem_write:
    li      t0, 0x600A0000
    lw      t1, 0xC0(t0)
    li      t2, 0xFFFFC00F
    and     t1, t1, t2
    slli    t3, a0, 4
    li      t2, 0x00003FF0
    and     t3, t3, t2
    or      t1, t1, t3
    sw      t1, 0xC0(t0)
    slli    t3, a2, 24
    or      t3, t3, a1
    sw      t3, 0xD0(t0)
    lw      t1, 0xC0(t0)
    li      t2, 0x00008000
    or      t1, t1, t2
    sw      t1, 0xC0(t0)
    lw      t1, 0xC0(t0)
    not     t2, t2
    and     t1, t1, t2
    sw      t1, 0xC0(t0)
    ret

/* Internal: _c6_get_rf_freq_init_new(void)
 *   Bit-exact pure-ASM equivalent of get_rf_freq_init_new(85, 0) + wr_rf_freq_mem_new.
 *   Calibrates VCO band (s3) at 2437 MHz and VCO cap at 2400 & 2464 MHz, then writes
 *   all 85 channels (2400..2484 MHz) into CHAN_FREQ_MEM with bit7=1 (manual cap lock)
 *   and calibrated VCO band s3 in byte1! (Mask ROM get_rf_freq_init lacks this fix.) */
    .balign 4
_c6_get_rf_freq_init_new:
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)
    sw      s6, 48(sp)
    sw      s7, 44(sp)
    sw      s8, 40(sp)
    sw      s9, 36(sp)

    /* write_pll_cap(200) */
    li      a0, 200
    li      t0, ROM_C6_WRITE_PLL_CAP
    jalr    t0

    /* Clear bit 7 of RFPLL2 (98, host=1, reg=2) to allow VCO band auto-cal */
    li      a0, 98; li a1, 1; li a2, 2
    li      t0, ROM_C6_CHIP_I2C_RD; jalr t0
    andi    a3, a0, 0x7F
    li      a0, 98; li a1, 1; li a2, 2
    li      t0, ROM_C6_CHIP_I2C_WR2; jalr t0

    /* set_rfpll_freq(xtal=0, freq=2437, 0, sp+0) -> read calibrated VCO band s3 = i2c(98,1,6)&0xF */
    li      a0, 0
    li      a1, 2437
    li      a2, 0
    mv      a3, sp
    li      t0, ROM_C6_SET_RFPLL_FREQ
    jalr    t0
    li      a0, 98; li a1, 1; li a2, 6
    li      t0, ROM_C6_CHIP_I2C_RD; jalr t0
    andi    s3, a0, 0x0F                    /* s3 = calibrated VCO band */

    /* Write (s3 | 0x80) into RFPLL2 reg 2[3:0] & set bit 7 = 1 */
    li      a0, 98; li a1, 1; li a2, 2
    li      t0, ROM_C6_CHIP_I2C_RD; jalr t0
    andi    a3, a0, 0x70
    or      a3, a3, s3
    ori     a3, a3, 0x80
    li      a0, 98; li a1, 1; li a2, 2
    li      t0, ROM_C6_CHIP_I2C_WR2; jalr t0

    /* Measure VCO cap at 2400 MHz (s4) and 2464 MHz -> slope s5 = cap(2464) - cap(2400) */
    li      a0, 0; li a1, 2400; li a2, 0; mv a3, sp
    li      t0, ROM_C6_SET_RFPLL_FREQ; jalr t0
    li      t0, ROM_C6_READ_PLL_CAP; jalr t0
    slli    s4, a0, 16; srai s4, s4, 16     /* s4 = cap(2400) (signed 16-bit) */

    li      a0, 0; li a1, 2464; li a2, 0; mv a3, sp
    li      t0, ROM_C6_SET_RFPLL_FREQ; jalr t0
    li      t0, ROM_C6_READ_PLL_CAP; jalr t0
    slli    a0, a0, 16; srai a0, a0, 16
    sub     s5, a0, s4                      /* s5 = dcap over 64 MHz */

    /* Fetch CHAN_FREQ_MEM layout params for type=2: s6 = (p>>16)&0xFF, s7 = (p>>8)&0xFF */
    li      a0, 2
    li      t0, ROM_C6_GET_FREQ_MEM_PARAM
    jalr    t0
    srli    s6, a0, 16; andi s6, s6, 0xFF
    srli    s7, a0, 8;  andi s7, s7, 0xFF

    /* Loop ch = 0..84 (2400..2484 MHz) */
    li      s0, 0                           /* ch = 0..84 */
    li      s1, 0                           /* acc = ch * dcap */
.Lgrf_lp:
    li      t0, 85
    bgeu    s0, t0, .Lgrf_done

    /* Pure-ASM bit-exact 40 MHz RFPLL SDM for f = 2400 + ch:
     *   q = f / 60, r = f % 60, sdm3 = q - 32
     *   frac19 = (r << 19) / 60 -> sdm2=(frac19>>11)&0xFF, sdm1=(frac19>>3)&0xFF, sdm0=frac19&7 */
    li      t0, 2400
    add     t0, t0, s0                      /* f = 2400 + ch */
    li      t1, 60
    divu    t2, t0, t1                      /* q = f / 60 */
    remu    t3, t0, t1                      /* r = f % 60 */
    addi    t2, t2, -32                     /* t2 = sdm3 (8 or 9) */
    slli    t3, t3, 19
    divu    t3, t3, t1                      /* t3 = frac19 */
    andi    t4, t3, 7                       /* t4 = sdm0 */
    sb      t4, 0(sp)
    srli    t4, t3, 3
    sb      t4, 1(sp)                       /* sdm1 */
    srli    t4, t3, 11
    sb      t4, 2(sp)                       /* sdm2 */
    sb      t2, 3(sp)                       /* sdm3 */

    /* Interpolated cap = clamp(s4 + s1/64, 0, 511) */
    li      t0, 64
    div     t1, s1, t0
    add     t1, t1, s4
    bgez    t1, 1f
    li      t1, 0
1:  li      t2, 511
    ble     t1, t2, 2f
    mv      t1, t2
2:
    /* w0 = (sdm[0] << 16) | (((((cap>>8)<<4) | s3 | 0x80) & 0xFF) << 8) | (cap & 0xFF) */
    srli    t2, t1, 8
    slli    t2, t2, 4
    or      t2, t2, s3
    ori     t2, t2, 0x80
    andi    t2, t2, 0xFF
    slli    t2, t2, 8
    andi    t3, t1, 0xFF
    or      t2, t2, t3
    lbu     t3, 0(sp)                       /* sdm[0] */
    slli    t3, t3, 16
    or      s2, t2, t3                      /* s2 = w0 */

    /* w1 = (sdm[3] << 16) | (sdm[2] << 8) | sdm[1] */
    lbu     t2, 1(sp)
    lbu     t3, 2(sp)
    slli    t3, t3, 8
    or      t2, t2, t3
    lbu     t3, 3(sp)
    slli    t3, t3, 16
    or      s9, t2, t3                      /* s9 = w1 */

    /* Write w0 at (ch, off=0) and w1 at (ch, off=3) */
    mv      a0, s6; mv a1, s7; mv a2, s0; li a3, 0
    li      t0, ROM_C6_GET_FREQ_MEM_ADDR; jalr t0
    mv      a1, s2; li a2, 7
    call    _c6_freq_i2c_mem_write

    mv      a0, s6; mv a1, s7; mv a2, s0; li a3, 3
    li      t0, ROM_C6_GET_FREQ_MEM_ADDR; jalr t0
    mv      a1, s9; li a2, 7
    call    _c6_freq_i2c_mem_write

    add     s1, s1, s5
    addi    s0, s0, 1
    j       .Lgrf_lp

.Lgrf_done:
    lw      s9, 36(sp)
    lw      s8, 40(sp)
    lw      s7, 44(sp)
    lw      s6, 48(sp)
    lw      s5, 52(sp)
    lw      s4, 56(sp)
    lw      s3, 60(sp)
    lw      s2, 64(sp)
    lw      s1, 68(sp)
    lw      s0, 72(sp)
    lw      ra, 76(sp)
    addi    sp, sp, 80
    ret

/* ============================================================================
 * Internal: _c6_ble_hw_freq_init(void)
 *   Configures ESP32-C6 85-channel RFPLL LUT + 10-step HW I2C auto-sequencer
 *   (matching set_chan_freq_hw_init(2, 4) + freq_i2c_write_set_new)
 *   and enables HW frequency switching (phy_en_hw_set_freq).
 * ============================================================================ */
    .balign 4
_c6_ble_hw_freq_init:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)
    sw      s3, 92(sp)
    sw      s4, 88(sp)
    sw      s5, 84(sp)
    sw      s6, 80(sp)
    sw      s7, 76(sp)

    /* 0. Release HW RFPLL frequency module active-low resetn (0x600A00C0 bit 30 = 1),
     *    then pause AGC & HW-freq (phy_dis_hw_set_freq_1: bit26=1) while building 85-ch LUT */
    li      t0, ROM_C6_DISABLE_AGC2
    jalr    t0
    li      t0, ROM_C6_FREQ_MOD_RESETN
    jalr    t0
    li      t0, 0x600A00C0
    lw      t1, 0(t0)
    li      t2, 0x04000000
    or      t1, t1, t2
    sw      t1, 0(t0)
    li      a0, 2
    li      t0, ROM_C6_ETS_DELAY_US2
    jalr    t0

    /* 1. freq_reg_init(a0=2, a1=4): configure 0x600A00C0..D4 */
    li      t0, 0x600A0000
    lw      t1, 0xC0(t0)
    li      t2, 0x5BFFBFFF
    and     t1, t1, t2
    li      t2, 0x02000000
    or      t1, t1, t2
    li      t2, 0xFE01FFFF
    and     t1, t1, t2
    li      t2, 0x00840000                  /* (4<<4 | 2) << 17 = 0x840000 (set_chan_freq_hw_init(2, 4)) */
    or      t1, t1, t2
    sw      t1, 0xC0(t0)

    lw      t1, 0xD4(t0)
    li      t2, -1921
    and     t1, t1, t2
    ori     t1, t1, 768
    sw      t1, 0xD4(t0)

    li      t1, 0x19800249
    sw      t1, 0xC8(t0)
    li      t1, 0x25824E50
    sw      t1, 0xCC(t0)

    /* 2. Fill 85-channel RFPLL LUT via bit-exact _c6_get_rf_freq_init_new */
    call    _c6_get_rf_freq_init_new

    /* 3. Build 10-entry val[10] array on stack (sp+0..sp+39) and num[10] at sp+40..sp+55 */
    li      t0, 0
    li      t1, 60
.Lfi_z:
    add     t2, sp, t0
    sw      zero, 0(t2)
    addi    t0, t0, 4
    bltu    t0, t1, .Lfi_z

    /* Read block=98, host=1, reg=11 -> set bit6, write back, store in val[8] */
    li      a0, 98
    li      a1, 1
    li      a2, 11
    li      t0, ROM_C6_CHIP_I2C_RD
    jalr    t0
    ori     s0, a0, 0x40
    andi    s0, s0, 0xFF
    li      a0, 98
    li      a1, 1
    li      a2, 11
    mv      a3, s0
    li      t0, ROM_C6_CHIP_I2C_WR2
    jalr    t0
    sw      s0, 32(sp)                      /* val[8] */

    /* Read block=99, host=1, reg=0 -> val[2] = r & ~8, val[7] = r | 8 */
    li      a0, 99
    li      a1, 1
    li      a2, 0
    li      t0, ROM_C6_CHIP_I2C_RD
    jalr    t0
    andi    s1, a0, 0xF7
    sw      s1, 8(sp)                       /* val[2] */
    ori     s2, a0, 0x08
    andi    s2, s2, 0xFF
    sw      s2, 28(sp)                      /* val[7] */

    /* Read block=103, host=1, reg=3 -> val[9] = ((r|4)<<16)|((r&~4)<<8)|(r|4) */
    li      a0, 103
    li      a1, 1
    li      a2, 3
    li      t0, ROM_C6_CHIP_I2C_RD
    jalr    t0
    ori     t1, a0, 4
    andi    t1, t1, 0xFF
    andi    t2, a0, 0xFB
    slli    t3, t1, 16
    slli    t2, t2, 8
    or      t3, t3, t2
    or      t3, t3, t1
    sw      t3, 36(sp)                      /* val[9] */

    /* 4. Execute freq_i2c_write_set_new for i = 0..9 (matching (2, 4) layout!) */
    li      s0, 0                           /* i = 0..9 */
.Lfi_wlp:
    li      t0, 10
    bgeu    s0, t0, .Lfi_wdone
    la      t0, .Lc6_freq_i2c_blk
    add     t0, t0, s0
    lbu     s1, 0(t0)                       /* blk */
    la      t0, .Lc6_freq_i2c_reg
    add     t0, t0, s0
    lbu     t1, 0(t0)                       /* reg */
    slli    t1, t1, 8
    or      s1, s1, t1                      /* s1 = (reg<<8) | blk */
    la      t0, .Lc6_freq_i2c_typ
    add     t0, t0, s0
    lbu     t2, 0(t0)                       /* typ */
    andi    s2, t2, 15                      /* s2 = typ_lo */
    srli    s3, t2, 4                       /* s3 = typ_hi (0, 1, or 2) */

    /* num[i] = (typ_hi==0)? typ_lo : ((typ_hi==1)? typ_lo+1 : typ_lo+4) */
    mv      t3, s2
    beqz    s3, 1f
    li      t4, 1
    beq     s3, t4, 2f
    addi    t3, s2, 4
    j       1f
2:  addi    t3, s2, 1
1:  addi    t4, sp, 40
    add     t4, t4, s0
    sb      t3, 0(t4)                       /* num[i] */

    /* s4 = get_freq_mem_param(typ_hi): [7:0]=base, [15:8]=stride */
    mv      a0, s3
    li      t0, ROM_C6_GET_FREQ_MEM_PARAM
    jalr    t0
    mv      s4, a0
    andi    s5, s4, 0xFF                    /* base */
    srli    s6, s4, 8
    andi    s6, s6, 0xFF                    /* stride */
    slli    t0, s0, 2
    add     t0, sp, t0
    lw      s7, 0(t0)                       /* val[i] */

    beqz    s3, .Lfi_t0
    li      t0, 1
    beq     s3, t0, .Lfi_t1

    /* typ_hi == 2: addr = base + typ_lo*2, data = s1, mask = 3 */
    slli    a0, s2, 1
    add     a0, a0, s5
    mv      a1, s1
    li      a2, 3
    call    _c6_freq_i2c_mem_write
    j       .Lfi_wnx

.Lfi_t1:
    /* typ_hi == 1: addr = base + typ_lo*3, data = s1 | ((val<<16)&0xFF0000), mask = 7 */
    slli    a0, s2, 1
    add     a0, a0, s2
    add     a0, a0, s5
    slli    a1, s7, 16
    li      t0, 0x00FF0000
    and     a1, a1, t0
    or      a1, a1, s1
    li      a2, 7
    call    _c6_freq_i2c_mem_write
    j       .Lfi_wnx

.Lfi_t0:
    /* typ_hi == 0: 3 writes for byte0, byte1, byte2 of val[i] */
    slli    a0, s2, 1
    add     a0, a0, s2
    add     a0, a0, s5                      /* base + typ_lo*3 */
    slli    a1, s7, 16
    li      t0, 0x00FF0000
    and     a1, a1, t0
    or      a1, a1, s1
    li      a2, 7
    call    _c6_freq_i2c_mem_write

    add     a0, s6, s2
    slli    t0, a0, 1
    add     a0, a0, t0
    add     a0, a0, s5                      /* base + (stride + typ_lo)*3 */
    slli    a1, s7, 8
    li      t0, 0x00FF0000
    and     a1, a1, t0
    or      a1, a1, s1
    li      a2, 7
    call    _c6_freq_i2c_mem_write

    slli    t0, s6, 1
    add     t0, t0, s6
    slli    t0, t0, 1                       /* stride * 6 */
    slli    a0, s2, 1
    add     a0, a0, s2
    add     a0, a0, s5
    add     a0, a0, t0                      /* base + typ_lo*3 + stride*6 */
    li      t0, 0x00FF0000
    and     a1, s7, t0
    or      a1, a1, s1
    li      a2, 7
    call    _c6_freq_i2c_mem_write

.Lfi_wnx:
    addi    s0, s0, 1
    j       .Lfi_wlp

.Lfi_wdone:
    /* Program 0x600A00D4/D8/DC slot table via Mask ROM freq_i2c_num_addr(num, 10) */
    addi    a0, sp, 40
    li      a1, 10
    li      t0, ROM_C6_FREQ_I2C_NUM_ADDR
    jalr    t0

    /* 5. Kick initial HW frequency tune (write_chan_freq), wait idle, enable HW auto-sequencer */
    li      a0, 1
    li      t0, ROM_C6_WRITE_CHAN_FREQ
    jalr    t0
    li      a0, 10
    li      t0, ROM_C6_ETS_DELAY_US2
    jalr    t0
    li      t0, 0x600A00CC
    li      t2, 10000
.Lfi_wbusy:
    lw      t1, 0(t0)
    andi    t1, t1, 0x100
    bnez    t1, .Lfi_wbusy_ok
    addi    t2, t2, -1
    bnez    t2, .Lfi_wbusy
.Lfi_wbusy_ok:
    li      t0, ROM_C6_PHY_EN_HW_FREQ
    jalr    t0
    li      t0, ROM_C6_ENABLE_AGC2
    jalr    t0

    lw      s7, 76(sp)
    lw      s6, 80(sp)
    lw      s5, 84(sp)
    lw      s4, 88(sp)
    lw      s3, 92(sp)
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * i32 c6_ble_hw_init(const u8 *bdaddr6)
 *   Full ESP32-C6 BLE 5.3 hardware bring-up (clocks, shared 2.4 GHz PHY,
 *   85-ch HW RFPLL LUT, BT_BB v2, Coex PTI v2, BLE_TIMER, BLE MAC, PLIC IRQ).
 *   Returns 0 on success.
 * ============================================================================ */
    .balign 4
c6_ble_hw_init:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0                          /* bdaddr6 */

    /* 1. Enable MODEM_SYSCON + MODEM_LPCON BLE/BT/SEC/ETM/COEX clocks */
    li      t0, C6_MODEM_SYSCON_BASE
    li      t1, 0x66666600
    sw      t1, 0x0C(t0)                    /* CLK_CONF_POWER_ST */
    lw      t1, 0x04(t0)                    /* CLK_CONF */
    li      t2, 0x7FC00003                  /* ETM|ZB|SEC_*|BLE_TIMER|MODEM_APB */
    or      t1, t1, t2
    sw      t1, 0x04(t0)
    lw      t1, 0x08(t0)                    /* CLK_CONF_FORCE_ON */
    li      t2, 0x7FC00000
    or      t1, t1, t2
    sw      t1, 0x08(t0)
    lw      t1, 0x14(t0)                    /* CLK_CONF1 (all WIFIBB/MAC/FE/BT/480M/ANAMODE) */
    li      t2, 0x00FFFFFF
    or      t1, t1, t2
    sw      t1, 0x14(t0)
    lw      t1, 0x18(t0)                    /* CLK_CONF1_FORCE_ON */
    or      t1, t1, t2
    sw      t1, 0x18(t0)

    /* Pulse BTMAC + BTMAC_APB + BTBB reset cleanly (bits 15..18, never touching Wi-Fi) */
    lw      t1, 0x10(t0)
    li      t2, 0x00078000
    or      t1, t1, t2
    sw      t1, 0x10(t0)
    not     t2, t2
    and     t1, t1, t2
    sw      t1, 0x10(t0)

    /* MODEM_LPCON: select 40MHz XTAL / 400 = 100kHz LP clock + enable coex/ble_timer + mem PU */
    li      t0, C6_MODEM_LPCON_BASE
    li      t1, 0x66670000
    sw      t1, 0x20(t0)                    /* CLK_CONF_POWER_ST */
    li      t1, 0x00000044                  /* MAIN_XTAL div=4 -> LP timer */
    sw      t1, 0x04(t0)                    /* LP_TIMER_CONF */
    li      t1, 0x00000314                  /* COEX LP clock */
    sw      t1, 0x08(t0)                    /* COEX_LP_CLK_CONF */
    li      t1, 1
    sw      t1, 0x0C(t0)                    /* WIFI_LP_CLK_CONF */
    lw      t1, 0x18(t0)                    /* CLK_CONF */
    ori     t1, t1, 0x0F                    /* wifipwr|coex|i2c_mst|lp_timer */
    sw      t1, 0x18(t0)
    lw      t1, 0x28(t0)                    /* MEM_CONF */
    ori     t1, t1, 0x15
    sw      t1, 0x28(t0)

    /* 2. Bring up shared 2.4 GHz PHY (idempotent with Wi-Fi!) */
    la      t0, hal_c6_phy_init
    beqz    t0, .Lbhw_no_phy
    jalr    t0

    /* Restore BLE/BT modem power-state & LPCON bits after hal_c6_phy_init */
    li      t0, C6_MODEM_SYSCON_BASE
    li      t1, 0x66666600
    sw      t1, 0x0C(t0)                    /* CLK_CONF_POWER_ST (Wi-Fi + BT) */
    li      t0, C6_MODEM_LPCON_BASE
    li      t1, 0x66670000
    sw      t1, 0x20(t0)                    /* CLK_CONF_POWER_ST (incl. BLE_TIMER) */
    lw      t1, 0x18(t0)
    ori     t1, t1, 0x0F                    /* wifipwr|coex|i2c_mst|lp_timer */
    sw      t1, 0x18(t0)

    /* 3. BT/BLE PHY calibration & filter/antenna/gain setup via Mask ROM PHY */
    li      t0, ROM_C6_ANT_BTTX_CFG
    li      a0, 0
    jalr    t0
    li      t0, ROM_C6_ANT_BTRX_CFG
    li      a0, 0
    jalr    t0
    li      t0, ROM_C6_BT_GAIN_OFFSET
    li      a0, 0
    jalr    t0
    li      t0, ROM_C6_BT_FILTER_REG
    jalr    t0
    /* bt_filter_reg_new extra bits on 0x600A0900 */
    li      t0, 0x600A0900
    lw      t1, 0(t0)
    li      t2, 0x02000000
    or      t1, t1, t2
    li      t2, 0xFE3FFFFF
    and     t1, t1, t2
    sw      t1, 0(t0)
    /* TX gain RAM (0x50..0xCF) is already populated by hal_c6_phy_init! */

    /* 4. 85-channel HW RFPLL frequency LUT & HW I2C auto-sequencer */
    call    _c6_ble_hw_freq_init
.Lbhw_no_phy:

    /* 5. Program BT_BB v2 + Coex PTI v2 register table */
    la      a0, .Lc6_btbb_init_tbl
    call    _c6_apply_rmw_tbl

    /* 6. Initialize BLE_TIMER (0x600AE000) */
    li      t0, C6_BLE_TIMER_BASE
    sw      zero, 0x48(t0)
    li      t1, 1
    sw      t1, 0x04(t0)
    sw      t1, 0x08(t0)
    li      t2, -1
    sw      t2, 0x14(t0)
    sw      t2, 0x30(t0)
    sw      t1, 0x00(t0)                    /* start BLE_TIMER */
    li      t2, 0x10000
    sw      t2, 0x40(t0)

    /* 7. Initialize BLE 5.3 HW MAC registers (r_ble_phy_init_registers) */
    la      t0, g_c6_ble_dummy_one
    li      t1, 1
    sw      t1, 0(t0)

    la      a0, .Lc6_blemac_init_tbl
    call    _c6_apply_rmw_tbl

    /* Program dynamic HP SRAM 20-bit offsets into BLE MAC (base 0x600A1800) */
    li      t0, (C6_BLE_MAC_BASE + 0x800)
    li      t2, 0x000FFFFF
    la      t1, g_c6_ble_dummy_one
    and     t1, t1, t2
    sw      t1, (C6_BM_AUX_PTR - 0x800)(t0)     /* 0x600A18A0 = &dummy_one & 0xFFFFF */
    la      t1, g_c6_ble_resolv_dummy
    and     t1, t1, t2
    sw      t1, (C6_BM_RESOLV_LIST - 0x800)(t0) /* 0x600A1880 = &resolv_dummy & 0xFFFFF */
    li      t0, C6_BLE_MAC_BASE
    li      t1, 0x000F0F0F                  /* coex PTI (matches ESP32-C6 BLE MAC init) */
    sw      t1, C6_BM_COEX_PTI(t0)          /* 0x600A1750 */

    /* Program public BD_ADDR */
    mv      a0, s0
    call    c6_ble_hw_set_bdaddr

    /* Enable BLE MAC & trigger ETM handshake to start 1 MHz BLE MAC timer (0x600A1924) */
    li      t0, C6_BLE_MAC_BASE
    li      t1, 1
    sw      t1, C6_BM_MAC_EN(t0)            /* 0x600A1030 = 1 */
    li      t2, C6_BLE_ETM_BASE
    li      t1, 32
    sw      t1, 0x08(t2)                    /* 0x600A8808 = 32 */
    li      t1, 16
    sw      t1, 0x04(t2)                    /* 0x600A8804 = 16 */

    /* Program BLE_TIMER target = cur + 3 ticks & wait for ETM trigger (r_ble_lll_rfmgmt_enable) */
    li      t3, C6_BLE_TIMER_BASE
    sw      zero, 0x1C(t3)                  /* clear match status */
    li      t4, 0x10000
    sw      t4, 0x3C(t3)                    /* enable ETM trigger on target match */
    lw      t4, 0x44(t3)                    /* read current 24-bit BLE_TIMER */
    addi    t4, t4, 4
    li      t5, 0x00FFFFFF
    and     t4, t4, t5
    sw      t4, 0x58(t3)                    /* set target match register */

    li      t0, (C6_BLE_MAC_BASE + 0x800)
    sw      zero, (C6_BM_TIME_LOAD - 0x800)(t0) /* 0x600A192C = 0 */
    lw      t1, (C6_BM_TIME_CTRL - 0x800)(t0)
    li      t2, 0x80000000
    or      t1, t1, t2
    sw      t1, (C6_BM_TIME_CTRL - 0x800)(t0)   /* 0x600A1928 |= bit31 -> arm start on ETM */

    /* Wait up to ~200k cycles for BLE_TIMER match -> ETM starts 0x600A1924 at 1 MHz */
    li      t5, 200000
.Lbhw_wait_etm:
    lw      t4, 0x1C(t3)
    bnez    t4, .Lbhw_etm_ok
    addi    t5, t5, -1
    bnez    t5, .Lbhw_wait_etm
.Lbhw_etm_ok:

    /* 8. Route BT_MAC IRQ (INTMTX source 4) -> PLIC CPU IRQ 1 (level, prio 1) */
    li      t0, C6_INTMTX_BASE
    li      t1, 1
    sw      t1, 0x10(t0)                    /* CORE0_BT_MAC_INTR_MAP_REG = 1 */
    li      t0, C6_PLIC_MX_BASE
    sw      zero, 0x00(t0)                  /* mask all other PLIC IRQs first! */
    li      t1, 1
    sw      t1, 0x14(t0)                    /* PLIC_MXINT1_PRI_REG = 1 */
    sw      zero, 0x90(t0)                  /* PLIC_MXINT_THRESH_REG = 0 */
    lw      t1, 0x04(t0)                    /* PLIC_MXINT_TYPE_REG: bit1=0 (level) */
    andi    t1, t1, -3
    sw      t1, 0x04(t0)
    li      t1, 2                           /* enable ONLY PLIC IRQ 1 */
    sw      t1, 0x00(t0)

    /* Enable machine global interrupts (mstatus.MIE = bit 3) */
    csrsi   mstatus, 8

    la      t0, g_c6_ble_up
    li      t1, 1
    sw      t1, 0(t0)
    la      t0, g_c6_ble_hw_inited
    sw      t1, 0(t0)

    /* Coex: if Wi-Fi was already running, restore its RF channel after BLE LUT calibration! */
    la      t0, g_c6_wifi_up
    beqz    t0, .Lbhw_ret_ok
    lw      t0, 0(t0)
    beqz    t0, .Lbhw_ret_ok
    la      t0, g_c6_wifi_ch
    beqz    t0, .Lbhw_ret_ok
    lw      a0, 0(t0)
    beqz    a0, .Lbhw_ret_ok
    la      t0, hal_wifi_set_channel
    beqz    t0, .Lbhw_ret_ok
    jalr    t0

.Lbhw_ret_ok:
    li      a0, 0
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* ============================================================================
 * void c6_ble_hw_deinit(void)
 *   Masks BT_MAC IRQ, halts BLE MAC scheduler, marks g_c6_ble_up = 0.
 * ============================================================================ */
    .balign 4
c6_ble_hw_deinit:
    /* Disable PLIC IRQ 1 */
    li      t0, C6_PLIC_MX_BASE
    lw      t1, 0x00(t0)
    andi    t1, t1, -3
    sw      t1, 0x00(t0)

    /* Mask & clear BLE MAC IRQs + soft reset */
    li      t0, C6_BLE_MAC_BASE
    sw      zero, C6_BM_INT_EN0(t0)
    sw      zero, C6_BM_INT_EN1(t0)
    li      t1, -1
    sw      t1, C6_BM_INT_CLR0(t0)
    sw      t1, C6_BM_INT_CLR1(t0)
    sw      zero, C6_BM_MAC_EN(t0)

    la      t0, g_c6_ble_up
    sw      zero, 0(t0)
    ret
