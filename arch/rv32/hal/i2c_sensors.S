/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — ESP32-C6 (XIAO-C6) I2C Sensor Suite
 *
 * Bit-banged open-drain I2C master (~100 kHz, clock-stretch aware, 9-clock bus
 * recovery) on Seeed XIAO ESP32-C6 default I2C header pins:
 *   SDA = D4 (GPIO22)
 *   SCL = D5 (GPIO23)
 *
 * Supports all 9 standard MeshCore I2C sensors (matching ARM & Xtensa parity):
 *   1. AHTX0  (0x38)           -> temp + humidity
 *   2. BME280 (0x76 / 0x77)    -> temp + pressure + humidity
 *   3. BMP280 (0x76 / 0x77)    -> temp + pressure
 *   4. SHTC3  (0x70)           -> temp + humidity (wake/measure/sleep)
 *   5. SHT4X  (0x44 / 0x45)    -> temp + humidity
 *   6. INA219 (0x40..0x43)     -> voltage + current + power (power-down after read)
 *   7. INA226 (0x40..0x43)     -> voltage + current + power (power-down after read)
 *   8. SHT3X  (0x44 / 0x45)    -> temp + humidity
 *   9. DS3231 (0x68)           -> RTC sync + board temperature
 *
 * Exports (identical ABI/names across arm, rv32, xtensa):
 *   void hal_sensors_init(NodeState *node)
 *   u32  hal_sensors_poll_lpp(u8 *buf, u32 cap, u32 pos) -> new_pos
 *   u32  hal_sensors_format_scan(char *out, u32 cap) -> len
 *   u32  hal_sensors_format_readings(NodeState *node, char *out, u32 cap) -> len
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

/* ESP32-C6 GPIO & IO_MUX registers */
.equ RV_IOMUX_BASE,             0x60090000
.equ RV_IOMUX_GPIO_OFF,         0x04
.equ RV_GPIO_BASE,              0x60091000
.equ RV_GPIO_OUT_W1TC,          0x0C
.equ RV_GPIO_ENABLE_W1TS,       0x24
.equ RV_GPIO_ENABLE_W1TC,       0x28
.equ RV_GPIO_IN,                0x3C
.equ RV_GPIO_PIN_BASE,          0x74
.equ RV_GPIO_FUNC_OUT_BASE,     0x554

/* XIAO ESP32-C6 I2C pins: D4 = GPIO22 (SDA), D5 = GPIO23 (SCL) */
.equ PIN_I2C_SDA,               22
.equ PIN_I2C_SCL,               23
.equ SDA_MASK,                  (1 << PIN_I2C_SDA)
.equ SCL_MASK,                  (1 << PIN_I2C_SCL)
.equ I2C_BOTH_MASK,             (SDA_MASK | SCL_MASK)

/* IO_MUX: MCU_SEL=1 (GPIO), FUN_DRV=2, FUN_IE=1, FUN_WPU=1 */
.equ IOMUX_I2C_OD_PU,           ((1 << 12) | (2 << 10) | (1 << 9) | (1 << 8))
.equ SIG_GPIO_OUT_RV,           128

/* Sensor type IDs */
.equ STYPE_AHTX0,               1
.equ STYPE_BME280,              2
.equ STYPE_BMP280,              3
.equ STYPE_SHTC3,               4
.equ STYPE_SHT4X,               5
.equ STYPE_INA219,              6
.equ STYPE_INA226,              7
.equ STYPE_SHT3X,               8
.equ STYPE_DS3231,              9

.equ SENS_MAX_SLOTS,            12

/* ============================================================================
 * .bss State
 * ============================================================================ */
.section .bss.i2c_sensors, "aw", @nobits
.balign 4
g_sens_node:        .word 0
g_sens_inited:      .word 0
g_sens_count:       .word 0
g_sens_ina226_id:   .word 0
g_sens_list:        .space (SENS_MAX_SLOTS * 4) /* [type, addr, ch, flags] */
g_sens_bme_tp26:    .space 28
g_sens_bme_hum7:    .space 8
g_sens_rx:          .space 32
g_sens_tx:          .space 8
g_sens_dec:         .space 16

/* ============================================================================
 * .rodata Strings & Helpers
 * ============================================================================ */
.section .rodata.i2c_sensors, "a", @progbits
.Ls_hex:            .ascii "0123456789ABCDEF"
.Ls_none:           .asciz "none"
.Ls_sp:             .asciz " "
.Ls_0x:             .asciz "0x"
.Ls_nl:             .asciz "\r\n"
.Ls_batt:           .asciz "batt="
.Ls_mv:             .asciz "mV"
.Ls_ch_pfx:         .asciz " ch"
.Ls_eq:             .asciz "="
.Ls_c:              .asciz "C"
.Ls_pct:            .asciz "%"
.Ls_hpa:            .asciz "hPa"
.Ls_v:              .asciz "V"
.Ls_ma:             .asciz "mA"
.Ls_mw:             .asciz "mW"
.Ls_rtc:            .asciz "rtc="
.Ls_name_unk:       .asciz "UNK"
.Ls_name_aht:       .asciz "AHTX0"
.Ls_name_bme:       .asciz "BME280"
.Ls_name_bmp:       .asciz "BMP280"
.Ls_name_shtc3:     .asciz "SHTC3"
.Ls_name_sht4x:     .asciz "SHT4X"
.Ls_name_ina219:    .asciz "INA219"
.Ls_name_ina226:    .asciz "INA226"
.Ls_name_sht3x:     .asciz "SHT3X"
.Ls_name_ds3231:    .asciz "DS3231"

.balign 4
.Ls_name_tbl:
    .word .Ls_name_unk
    .word .Ls_name_aht
    .word .Ls_name_bme
    .word .Ls_name_bmp
    .word .Ls_name_shtc3
    .word .Ls_name_sht4x
    .word .Ls_name_ina219
    .word .Ls_name_ina226
    .word .Ls_name_sht3x
    .word .Ls_name_ds3231

/* ============================================================================
 * 1. Bit-Banged Open-Drain I2C Master on XIAO ESP32-C6 (GPIO22 SDA / GPIO23 SCL)
 * ============================================================================ */
.section .text.rv_i2c_bb, "ax", @progbits
.balign 4

/* ~5 us half-period delay (100 kHz Standard-Mode I2C at 160 MHz CPU) */
_rv_i2c_half:
    li      t0, 240
1:  addi    t0, t0, -1
    bnez    t0, 1b
    ret

/* Drive SDA LOW (output enabled, latched 0) */
_rv_i2c_sda_lo:
    li      t0, RV_GPIO_BASE
    li      t1, SDA_MASK
    sw      t1, RV_GPIO_OUT_W1TC(t0)
    sw      t1, RV_GPIO_ENABLE_W1TS(t0)
    ret

/* Release SDA HIGH (input with internal/external pull-up) */
_rv_i2c_sda_hi:
    li      t0, RV_GPIO_BASE
    li      t1, SDA_MASK
    sw      t1, RV_GPIO_ENABLE_W1TC(t0)
    ret

/* Drive SCL LOW */
_rv_i2c_scl_lo:
    li      t0, RV_GPIO_BASE
    li      t1, SCL_MASK
    sw      t1, RV_GPIO_OUT_W1TC(t0)
    sw      t1, RV_GPIO_ENABLE_W1TS(t0)
    ret

/* Release SCL HIGH and wait for slave clock stretching (bounded) */
_rv_i2c_scl_hi:
    li      t0, RV_GPIO_BASE
    li      t1, SCL_MASK
    sw      t1, RV_GPIO_ENABLE_W1TC(t0)
    li      t2, 5000
1:  lw      t3, RV_GPIO_IN(t0)
    and     t3, t3, t1
    bnez    t3, 2f
    addi    t2, t2, -1
    bnez    t2, 1b
2:  ret

/* Configure GPIO22/23 as open-drain pull-up I2C pins + 9-clock bus recovery */
.section .text._rv_i2c_bus_init, "ax", @progbits
.balign 4
.weak _rv_i2c_bus_init
.type _rv_i2c_bus_init, @function
_rv_i2c_bus_init:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)

    /* IO_MUX pads: GPIO function, input enable, weak pull-up */
    li      t0, RV_IOMUX_BASE
    li      t1, IOMUX_I2C_OD_PU
    sw      t1, (RV_IOMUX_GPIO_OFF + PIN_I2C_SDA * 4)(t0)
    sw      t1, (RV_IOMUX_GPIO_OFF + PIN_I2C_SCL * 4)(t0)

    /* GPIO matrix + open-drain pad driver bit (bit 2) */
    li      t0, RV_GPIO_BASE
    li      t1, SIG_GPIO_OUT_RV
    sw      t1, (RV_GPIO_FUNC_OUT_BASE + PIN_I2C_SDA * 4)(t0)
    sw      t1, (RV_GPIO_FUNC_OUT_BASE + PIN_I2C_SCL * 4)(t0)
    li      t1, 4
    sw      t1, (RV_GPIO_PIN_BASE + PIN_I2C_SDA * 4)(t0)
    sw      t1, (RV_GPIO_PIN_BASE + PIN_I2C_SCL * 4)(t0)

    /* Pre-latch output 0 and release both lines (input/high) */
    li      t1, I2C_BOTH_MASK
    sw      t1, RV_GPIO_OUT_W1TC(t0)
    sw      t1, RV_GPIO_ENABLE_W1TC(t0)
    call    _rv_i2c_half

    /* 9-clock bus recovery if SDA is held low by a wedged slave */
    li      t0, RV_GPIO_BASE
    lw      t1, RV_GPIO_IN(t0)
    li      t2, SDA_MASK
    and     t1, t1, t2
    bnez    t1, .Lri_init_done

    li      s0, 9
.Lri_rec_lp:
    call    _rv_i2c_scl_lo
    call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    addi    s0, s0, -1
    bnez    s0, .Lri_rec_lp
    call    _rv_i2c_stop

.Lri_init_done:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Generate I2C START / Repeated-START condition */
.section .text.rv_i2c_bb, "ax", @progbits
.balign 4
_rv_i2c_start:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    _rv_i2c_sda_hi
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    call    _rv_i2c_sda_lo
    call    _rv_i2c_half
    call    _rv_i2c_scl_lo
    call    _rv_i2c_half
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Generate I2C STOP condition */
_rv_i2c_stop:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    _rv_i2c_sda_lo
    call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    call    _rv_i2c_sda_hi
    call    _rv_i2c_half
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Transmit 1 byte (a0), returns a0 = 1 if ACK received, 0 if NACK */
_rv_i2c_tx_byte:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    li      s1, 8
.Lri_tx_bit:
    andi    t0, s0, 0x80
    beqz    t0, 1f
    call    _rv_i2c_sda_hi
    j       2f
1:  call    _rv_i2c_sda_lo
2:  call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    call    _rv_i2c_scl_lo
    slli    s0, s0, 1
    addi    s1, s1, -1
    bnez    s1, .Lri_tx_bit

    /* Read ACK bit (9th clock) */
    call    _rv_i2c_sda_hi
    call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    li      t0, RV_GPIO_BASE
    lw      t1, RV_GPIO_IN(t0)
    li      t2, SDA_MASK
    and     t1, t1, t2
    seqz    s0, t1                      /* SDA=0 -> ACK (1) */
    call    _rv_i2c_scl_lo
    call    _rv_i2c_half

    mv      a0, s0
    lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Receive 1 byte (a0 = 1 send ACK, 0 send NACK), returns byte in a0 */
_rv_i2c_rx_byte:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    sw      s2, 0(sp)
    mv      s2, a0                      /* send_ack */
    li      s0, 0                       /* acc */
    li      s1, 8
    call    _rv_i2c_sda_hi
.Lri_rx_bit:
    call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    slli    s0, s0, 1
    li      t0, RV_GPIO_BASE
    lw      t1, RV_GPIO_IN(t0)
    li      t2, SDA_MASK
    and     t1, t1, t2
    beqz    t1, 1f
    ori     s0, s0, 1
1:  call    _rv_i2c_scl_lo
    addi    s1, s1, -1
    bnez    s1, .Lri_rx_bit

    /* Drive ACK (low) or NACK (high) */
    beqz    s2, 2f
    call    _rv_i2c_sda_lo
    j       3f
2:  call    _rv_i2c_sda_hi
3:  call    _rv_i2c_half
    call    _rv_i2c_scl_hi
    call    _rv_i2c_half
    call    _rv_i2c_scl_lo
    call    _rv_i2c_sda_hi
    call    _rv_i2c_half

    mv      a0, s0
    lw      s2, 0(sp)
    lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 _rv_i2c_probe(u32 addr7=a0) -> 1=ACK, 0=NACK */
.section .text._rv_i2c_probe, "ax", @progbits
.balign 4
.weak _rv_i2c_probe
.type _rv_i2c_probe, @function
_rv_i2c_probe:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    call    _rv_i2c_start
    slli    a0, s0, 1
    call    _rv_i2c_tx_byte
    mv      s0, a0
    call    _rv_i2c_stop
    mv      a0, s0
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 _rv_i2c_write(u32 addr7=a0, const u8 *buf=a1, u32 len=a2) -> 0=ok, 1=err */
.section .text._rv_i2c_write, "ax", @progbits
.balign 4
.weak _rv_i2c_write
.type _rv_i2c_write, @function
_rv_i2c_write:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    call    _rv_i2c_start
    slli    a0, s0, 1
    call    _rv_i2c_tx_byte
    beqz    a0, .Lriw_err
.Lriw_lp:
    beqz    s2, .Lriw_ok
    lbu     a0, 0(s1)
    call    _rv_i2c_tx_byte
    beqz    a0, .Lriw_err
    addi    s1, s1, 1
    addi    s2, s2, -1
    j       .Lriw_lp
.Lriw_ok:
    call    _rv_i2c_stop
    li      a0, 0
    j       .Lriw_ret
.Lriw_err:
    call    _rv_i2c_stop
    li      a0, 1
.Lriw_ret:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* u32 _rv_i2c_read(u32 addr7=a0, u8 *buf=a1, u32 len=a2) -> 0=ok, 1=err */
.section .text._rv_i2c_read, "ax", @progbits
.balign 4
.weak _rv_i2c_read
.type _rv_i2c_read, @function
_rv_i2c_read:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    beqz    s2, .Lrir_err
    call    _rv_i2c_start
    slli    a0, s0, 1
    ori     a0, a0, 1
    call    _rv_i2c_tx_byte
    beqz    a0, .Lrir_err
.Lrir_lp:
    li      a0, 1
    li      t0, 1
    bne     s2, t0, 1f
    li      a0, 0                       /* NACK on final byte */
1:  call    _rv_i2c_rx_byte
    sb      a0, 0(s1)
    addi    s1, s1, 1
    addi    s2, s2, -1
    bnez    s2, .Lrir_lp
    call    _rv_i2c_stop
    li      a0, 0
    j       .Lrir_ret
.Lrir_err:
    call    _rv_i2c_stop
    li      a0, 1
.Lrir_ret:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* u32 _rv_i2c_wr_rd(u32 addr7=a0, const u8 *tx=a1, u32 tx_len=a2,
 *                   u8 *rx=a3, u32 rx_len=a4) -> 0=ok, 1=err */
.section .text._rv_i2c_wr_rd, "ax", @progbits
.balign 4
.weak _rv_i2c_wr_rd
.type _rv_i2c_wr_rd, @function
_rv_i2c_wr_rd:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    mv      s0, a0                      /* addr7 */
    mv      s1, a1                      /* tx */
    mv      s2, a2                      /* tx_len */
    mv      s3, a3                      /* rx */
    mv      s4, a4                      /* rx_len */
    beqz    s4, .Lriwr_err

    /* Write phase */
    call    _rv_i2c_start
    slli    a0, s0, 1
    call    _rv_i2c_tx_byte
    beqz    a0, .Lriwr_err
.Lriwr_tx:
    beqz    s2, .Lriwr_rs
    lbu     a0, 0(s1)
    call    _rv_i2c_tx_byte
    beqz    a0, .Lriwr_err
    addi    s1, s1, 1
    addi    s2, s2, -1
    j       .Lriwr_tx

.Lriwr_rs:
    /* Repeated START + Read phase */
    call    _rv_i2c_start
    slli    a0, s0, 1
    ori     a0, a0, 1
    call    _rv_i2c_tx_byte
    beqz    a0, .Lriwr_err
.Lriwr_rx:
    li      a0, 1
    li      t0, 1
    bne     s4, t0, 1f
    li      a0, 0
1:  call    _rv_i2c_rx_byte
    sb      a0, 0(s3)
    addi    s3, s3, 1
    addi    s4, s4, -1
    bnez    s4, .Lriwr_rx
    call    _rv_i2c_stop
    li      a0, 0
    j       .Lriwr_ret
.Lriwr_err:
    call    _rv_i2c_stop
    li      a0, 1
.Lriwr_ret:
    lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Helper: read 16-bit BE register (addr7=a0, reg=a1) -> a0=val16 or -1 on err */
.section .text.rv_i2c_bb, "ax", @progbits
.balign 4
_rv_i2c_rd_reg16:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sb      a1, 0(sp)
    addi    a1, sp, 0
    li      a2, 1
    addi    a3, sp, 4
    li      a4, 2
    call    _rv_i2c_wr_rd
    bnez    a0, 1f
    lbu     t0, 4(sp)
    lbu     t1, 5(sp)
    slli    t0, t0, 8
    or      a0, t0, t1
    j       2f
1:  li      a0, -1
2:  lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Helper: write 16-bit BE register (addr7=a0, reg=a1, val16=a2) -> 0=ok, 1=err */
_rv_i2c_wr_reg16:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sb      a1, 0(sp)
    srli    t0, a2, 8
    sb      t0, 1(sp)
    sb      a2, 2(sp)
    addi    a1, sp, 0
    li      a2, 3
    call    _rv_i2c_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Helper: write 1-byte register (addr7=a0, reg=a1, val=a2) -> 0=ok, 1=err */
_rv_i2c_wr_reg8:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sb      a1, 0(sp)
    sb      a2, 1(sp)
    addi    a1, sp, 0
    li      a2, 2
    call    _rv_i2c_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Helper: register discovered sensor (type=a0, addr=a1) */
_rv_sens_add:
    la      t0, g_sens_count
    lw      t1, 0(t0)
    li      t2, SENS_MAX_SLOTS
    bgeu    t1, t2, 1f
    la      t3, g_sens_list
    slli    t4, t1, 2
    add     t3, t3, t4
    sb      a0, 0(t3)                   /* type */
    sb      a1, 1(t3)                   /* addr */
    addi    t2, t1, 2                   /* CayenneLPP ch = 2 + idx */
    sb      t2, 2(t3)
    sb      zero, 3(t3)
    addi    t1, t1, 1
    sw      t1, 0(t0)
1:  ret

/* Helper: check if I2C addr a0 is already registered -> 1/0 */
_rv_sens_has_addr:
    la      t0, g_sens_count
    lw      t1, 0(t0)
    la      t2, g_sens_list
1:  beqz    t1, 2f
    lbu     t3, 1(t2)
    beq     t3, a0, 3f
    addi    t2, t2, 4
    addi    t1, t1, -1
    j       1b
2:  li      a0, 0
    ret
3:  li      a0, 1
    ret

/* ============================================================================
 * 2. hal_sensors_init(NodeState *node) — Auto-Detect All 9 Standard Sensors
 * ============================================================================ */
.section .text.hal_sensors_init, "ax", @progbits
.balign 4
.globl hal_sensors_init
.type hal_sensors_init, @function
hal_sensors_init:
    /* Register map: s0=node, s1=addr loop, s2=scratch */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)

    mv      s0, a0
    la      t0, g_sens_node
    beqz    s0, 1f
    sw      s0, 0(t0)
1:  la      t0, g_sens_count
    sw      zero, 0(t0)
    la      t0, g_sens_inited
    li      t1, 1
    sw      t1, 0(t0)

    /* Skip hardware I2C under QEMU simulation */
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lhsi_done

    call    _rv_i2c_bus_init

    /* --- 1. AHTX0 (0x38) --- */
    li      a0, 0x38
    call    _rv_i2c_probe
    beqz    a0, .Lhsi_bme
    la      t0, g_sens_tx
    li      t1, 0xBE
    sb      t1, 0(t0)
    li      t1, 0x08
    sb      t1, 1(t0)
    sb      zero, 2(t0)
    li      a0, 0x38
    mv      a1, t0
    li      a2, 3
    call    _rv_i2c_write
    li      a0, 10
    call    hal_delay_ms
    li      a0, 0x38
    la      a1, g_sens_rx
    li      a2, 1
    call    _rv_i2c_read
    bnez    a0, .Lhsi_bme
    li      a0, STYPE_AHTX0
    li      a1, 0x38
    call    _rv_sens_add

.Lhsi_bme:
    /* --- 2 & 3. BME280 / BMP280 (0x76, 0x77) --- */
    li      s1, 0x76
.Lhsi_bme_lp:
    la      t0, g_sens_tx
    li      t1, 0xD0
    sb      t1, 0(t0)
    mv      a0, s1
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_rx
    li      a4, 1
    call    _rv_i2c_wr_rd
    bnez    a0, .Lhsi_bme_next
    la      t0, g_sens_rx
    lbu     s2, 0(t0)
    li      t1, 0x60
    beq     s2, t1, .Lhsi_bme_found
    li      t1, 0x58
    bne     s2, t1, .Lhsi_bme_next
.Lhsi_bme_found:
    /* Read 26-byte T+P calibration from 0x88 */
    la      t0, g_sens_tx
    li      t1, 0x88
    sb      t1, 0(t0)
    mv      a0, s1
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_bme_tp26
    li      a4, 26
    call    _rv_i2c_wr_rd
    bnez    a0, .Lhsi_bme_next
    li      t1, 0x60
    bne     s2, t1, .Lhsi_bmp_only
    /* BME280: also read 7-byte humidity calibration from 0xE1 */
    la      t0, g_sens_tx
    li      t1, 0xE1
    sb      t1, 0(t0)
    mv      a0, s1
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_bme_hum7
    li      a4, 7
    call    _rv_i2c_wr_rd
    mv      a0, s1
    li      a1, 0xF2                    /* ctrl_hum = 1x */
    li      a2, 0x01
    call    _rv_i2c_wr_reg8
    li      a0, STYPE_BME280
    mv      a1, s1
    call    _rv_sens_add
    j       .Lhsi_bme_cfg
.Lhsi_bmp_only:
    li      a0, STYPE_BMP280
    mv      a1, s1
    call    _rv_sens_add
.Lhsi_bme_cfg:
    mv      a0, s1
    li      a1, 0xF5                    /* config = 0 */
    li      a2, 0x00
    call    _rv_i2c_wr_reg8
    mv      a0, s1
    li      a1, 0xF4                    /* sleep mode until poll */
    li      a2, 0x24
    call    _rv_i2c_wr_reg8
    j       .Lhsi_shtc3
.Lhsi_bme_next:
    addi    s1, s1, 1
    li      t0, 0x77
    ble     s1, t0, .Lhsi_bme_lp

.Lhsi_shtc3:
    /* --- 4. SHTC3 (0x70) --- */
    la      t0, g_sens_tx
    li      t1, 0x35
    sb      t1, 0(t0)
    li      t1, 0x17
    sb      t1, 1(t0)
    li      a0, 0x70
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write
    bnez    a0, .Lhsi_sht4x
    li      a0, 1
    call    hal_delay_ms
    la      t0, g_sens_tx
    li      t1, 0xEF
    sb      t1, 0(t0)
    li      t1, 0xC8
    sb      t1, 1(t0)
    li      a0, 0x70
    mv      a1, t0
    li      a2, 2
    la      a3, g_sens_rx
    li      a4, 3
    call    _rv_i2c_wr_rd
    bnez    a0, .Lhsi_sht4x
    la      t0, g_sens_rx
    lbu     t1, 0(t0)
    lbu     t2, 1(t0)
    slli    t1, t1, 8
    or      t1, t1, t2
    li      t2, 0x083F
    and     t1, t1, t2
    li      t2, 0x0807
    bne     t1, t2, .Lhsi_sht4x
    li      a0, STYPE_SHTC3
    li      a1, 0x70
    call    _rv_sens_add
    /* Put SHTC3 back to sleep */
    la      t0, g_sens_tx
    li      t1, 0xB0
    sb      t1, 0(t0)
    li      t1, 0x98
    sb      t1, 1(t0)
    li      a0, 0x70
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write

.Lhsi_sht4x:
    /* --- 5. SHT4X (0x44, 0x45) --- */
    li      s1, 0x44
.Lhsi_sht4_lp:
    la      t0, g_sens_tx
    li      t1, 0x89                    /* Read serial */
    sb      t1, 0(t0)
    mv      a0, s1
    mv      a1, t0
    li      a2, 1
    call    _rv_i2c_write
    bnez    a0, .Lhsi_sht4_nx
    li      a0, 2
    call    hal_delay_ms
    mv      a0, s1
    la      a1, g_sens_rx
    li      a2, 6
    call    _rv_i2c_read
    bnez    a0, .Lhsi_sht4_nx
    la      t0, g_sens_rx
    lbu     t1, 0(t0)
    lbu     t2, 1(t0)
    and     t3, t1, t2
    li      t4, 0xFF
    beq     t3, t4, .Lhsi_sht4_nx
    li      a0, STYPE_SHT4X
    mv      a1, s1
    call    _rv_sens_add
.Lhsi_sht4_nx:
    addi    s1, s1, 1
    li      t0, 0x45
    ble     s1, t0, .Lhsi_sht4_lp

    /* --- 6 & 7. INA226 then INA219 (0x40..0x43) --- */
    li      s1, 0x40
.Lhsi_ina_lp:
    /* Try INA226 Die ID reg 0xFF first (0x2260 or 0x2261) */
    mv      a0, s1
    li      a1, 0xFF
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lhsi_ina_nx
    li      t0, 0x2260
    beq     a0, t0, .Lhsi_ina226_ok
    li      t0, 0x2261
    bne     a0, t0, .Lhsi_try_219
.Lhsi_ina226_ok:
    la      t0, g_sens_ina226_id
    sw      a0, 0(t0)
    /* Calibrate INA226 (CAL=2048 for 0.1R shunt) & power down (0x4520) */
    mv      a0, s1
    li      a1, 0x05
    li      a2, 0x0800
    call    _rv_i2c_wr_reg16
    mv      a0, s1
    li      a1, 0x00
    li      a2, 0x4520
    call    _rv_i2c_wr_reg16
    li      a0, STYPE_INA226
    mv      a1, s1
    call    _rv_sens_add
    j       .Lhsi_ina_nx

.Lhsi_try_219:
    /* Probe INA219: write 0x399F to config reg 0x00 & read back */
    mv      a0, s1
    li      a1, 0x00
    li      a2, 0x399F
    call    _rv_i2c_wr_reg16
    bnez    a0, .Lhsi_ina_nx
    mv      a0, s1
    li      a1, 0x00
    call    _rv_i2c_rd_reg16
    li      t0, 0x399F
    bne     a0, t0, .Lhsi_ina_nx
    /* Calibrate INA219 (CAL=4096) & power down (0x3998) */
    mv      a0, s1
    li      a1, 0x05
    li      a2, 0x1000
    call    _rv_i2c_wr_reg16
    mv      a0, s1
    li      a1, 0x00
    li      a2, 0x3998
    call    _rv_i2c_wr_reg16
    li      a0, STYPE_INA219
    mv      a1, s1
    call    _rv_sens_add
.Lhsi_ina_nx:
    addi    s1, s1, 1
    li      t0, 0x43
    ble     s1, t0, .Lhsi_ina_lp

    /* --- 8. SHT3X (0x44, 0x45 if not SHT4X) --- */
    li      s1, 0x44
.Lhsi_sht3_lp:
    mv      a0, s1
    call    _rv_sens_has_addr
    bnez    a0, .Lhsi_sht3_nx
    la      t0, g_sens_tx
    li      t1, 0xF3
    sb      t1, 0(t0)
    li      t1, 0x2D
    sb      t1, 1(t0)
    mv      a0, s1
    mv      a1, t0
    li      a2, 2
    la      a3, g_sens_rx
    li      a4, 3
    call    _rv_i2c_wr_rd
    bnez    a0, .Lhsi_sht3_nx
    la      t0, g_sens_rx
    lbu     t1, 0(t0)
    lbu     t2, 1(t0)
    and     t3, t1, t2
    li      t4, 0xFF
    beq     t3, t4, .Lhsi_sht3_nx
    li      a0, STYPE_SHT3X
    mv      a1, s1
    call    _rv_sens_add
.Lhsi_sht3_nx:
    addi    s1, s1, 1
    li      t0, 0x45
    ble     s1, t0, .Lhsi_sht3_lp

    /* --- 9. DS3231 RTC (0x68) --- */
    la      t0, g_sens_tx
    sb      zero, 0(t0)
    li      a0, 0x68
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_rx
    li      a4, 16
    call    _rv_i2c_wr_rd
    bnez    a0, .Lhsi_done
    li      a0, STYPE_DS3231
    li      a1, 0x68
    call    _rv_sens_add
    /* Sync NodeState RTC if DS3231 has valid time >= 1700000000 */
    la      a0, g_sens_rx
    lbu     a1, 14(a0)
    lbu     a2, 15(a0)
    la      a3, g_sens_dec
    call    mc_sensor_decode_ds3231
    beqz    a0, .Lhsi_done
    la      t0, g_sens_dec
    lw      t1, 0(t0)
    li      t2, 1700000000
    bltu    t1, t2, .Lhsi_done
    la      t0, g_sens_node
    lw      t0, 0(t0)
    beqz    t0, .Lhsi_done
    sw      t1, NODE_OFF_RTC_SEC(t0)

.Lhsi_done:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
.size hal_sensors_init, .-hal_sensors_init

/* ============================================================================
 * 3. Per-Sensor Live Read Helpers (return 1=ok, 0=err; write g_sens_dec[])
 * ============================================================================ */
.section .text.rv_sens_read, "ax", @progbits
.balign 4

/* Read AHTX0 (addr=a0): g_sens_dec[0]=temp_x100, [4]=hum_x100 -> 1/0 */
_rv_read_aht:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    la      t0, g_sens_tx
    li      t1, 0xAC
    sb      t1, 0(t0)
    li      t1, 0x33
    sb      t1, 1(t0)
    sb      zero, 2(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 3
    call    _rv_i2c_write
    bnez    a0, .Lraht_err
    li      a0, 80
    call    hal_delay_ms
    mv      a0, s0
    la      a1, g_sens_rx
    li      a2, 6
    call    _rv_i2c_read
    bnez    a0, .Lraht_err
    la      t0, g_sens_rx
    lbu     t1, 0(t0)
    andi    t1, t1, 0x80                /* busy bit */
    bnez    t1, .Lraht_err
    /* raw_h = (b1<<12) | (b2<<4) | (b3>>4) */
    lbu     t1, 1(t0)
    lbu     t2, 2(t0)
    lbu     t3, 3(t0)
    slli    t1, t1, 12
    slli    t2, t2, 4
    srli    t4, t3, 4
    or      t1, t1, t2
    or      t1, t1, t4
    srli    t1, t1, 4                   /* 16-bit */
    li      t2, 10000
    mul     t1, t1, t2
    srli    t1, t1, 16                  /* hum_x100 */
    /* raw_t = ((b3&0x0F)<<16) | (b4<<8) | b5 */
    andi    t3, t3, 0x0F
    slli    t3, t3, 16
    lbu     t2, 4(t0)
    slli    t2, t2, 8
    lbu     t4, 5(t0)
    or      t3, t3, t2
    or      t3, t3, t4
    srli    t3, t3, 4
    li      t2, 20000
    mul     t3, t3, t2
    srli    t3, t3, 16
    li      t2, -5000
    add     t3, t3, t2                  /* temp_x100 */
    la      t0, g_sens_dec
    sw      t3, 0(t0)
    sw      t1, 4(t0)
    li      a0, 1
    j       .Lraht_ret
.Lraht_err:
    li      a0, 0
.Lraht_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Read BME280/BMP280 (addr=a0): g_sens_dec[0]=t_x100, [4]=p_pa, [8]=hum_q22_10 -> 1/0 */
_rv_read_bme:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    /* Trigger forced measurement: ctrl_meas (0xF4) = 0x25 */
    mv      a0, s0
    li      a1, 0xF4
    li      a2, 0x25
    call    _rv_i2c_wr_reg8
    bnez    a0, .Lrbme_err
    li      a0, 12
    call    hal_delay_ms
    la      t0, g_sens_tx
    li      t1, 0xF7
    sb      t1, 0(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_rx
    li      a4, 8
    call    _rv_i2c_wr_rd
    bnez    a0, .Lrbme_err
    la      a0, g_sens_bme_tp26
    la      a1, g_sens_bme_hum7
    la      a2, g_sens_rx
    la      a3, g_sens_dec
    call    mc_sensor_decode_bme280
    j       .Lrbme_ret
.Lrbme_err:
    li      a0, 0
.Lrbme_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Read SHTC3 (addr=a0): g_sens_dec[0]=t_x100, [4]=hum_x100 -> 1/0 */
_rv_read_shtc3:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    la      t0, g_sens_tx
    li      t1, 0x35
    sb      t1, 0(t0)
    li      t1, 0x17
    sb      t1, 1(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write
    bnez    a0, .Lrshtc_err
    li      a0, 1
    call    hal_delay_ms
    la      t0, g_sens_tx
    li      t1, 0x78
    sb      t1, 0(t0)
    li      t1, 0x66
    sb      t1, 1(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write
    bnez    a0, .Lrshtc_err
    li      a0, 15
    call    hal_delay_ms
    mv      a0, s0
    la      a1, g_sens_rx
    li      a2, 6
    call    _rv_i2c_read
    bnez    a0, .Lrshtc_err
    /* Sleep */
    la      t0, g_sens_tx
    li      t1, 0xB0
    sb      t1, 0(t0)
    li      t1, 0x98
    sb      t1, 1(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write
    la      a0, g_sens_rx
    li      a1, 0
    la      a2, g_sens_dec
    call    mc_sensor_decode_sht3x_4x
    j       .Lrshtc_ret
.Lrshtc_err:
    li      a0, 0
.Lrshtc_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Read SHT4X (addr=a0): g_sens_dec[0]=t_x100, [4]=hum_x100 -> 1/0 */
_rv_read_sht4x:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    la      t0, g_sens_tx
    li      t1, 0xFD
    sb      t1, 0(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 1
    call    _rv_i2c_write
    bnez    a0, .Lrsht4_err
    li      a0, 10
    call    hal_delay_ms
    mv      a0, s0
    la      a1, g_sens_rx
    li      a2, 6
    call    _rv_i2c_read
    bnez    a0, .Lrsht4_err
    la      a0, g_sens_rx
    li      a1, 1
    la      a2, g_sens_dec
    call    mc_sensor_decode_sht3x_4x
    j       .Lrsht4_ret
.Lrsht4_err:
    li      a0, 0
.Lrsht4_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Read SHT3X (addr=a0): g_sens_dec[0]=t_x100, [4]=hum_x100 -> 1/0 */
_rv_read_sht3x:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    la      t0, g_sens_tx
    li      t1, 0x24
    sb      t1, 0(t0)
    sb      zero, 1(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 2
    call    _rv_i2c_write
    bnez    a0, .Lrsht3_err
    li      a0, 16
    call    hal_delay_ms
    mv      a0, s0
    la      a1, g_sens_rx
    li      a2, 6
    call    _rv_i2c_read
    bnez    a0, .Lrsht3_err
    la      a0, g_sens_rx
    li      a1, 0
    la      a2, g_sens_dec
    call    mc_sensor_decode_sht3x_4x
    j       .Lrsht3_ret
.Lrsht3_err:
    li      a0, 0
.Lrsht3_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Read INA219 (addr=a0): g_sens_dec[0]=mv, [4]=tenth_ma, [8]=mw -> 1/0 */
_rv_read_ina219:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    /* Trigger conversion (0x399F), wait 2 ms */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x399F
    call    _rv_i2c_wr_reg16
    bnez    a0, .Lr219_err
    li      a0, 2
    call    hal_delay_ms
    mv      a0, s0
    li      a1, 0x02
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr219_err
    mv      s1, a0                      /* bus */
    mv      a0, s0
    li      a1, 0x04
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr219_err
    mv      s2, a0                      /* cur */
    mv      a0, s0
    li      a1, 0x03
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr219_err
    mv      s3, a0                      /* pwr */
    /* Power down (0x3998) to save quiescent current */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x3998
    call    _rv_i2c_wr_reg16
    mv      a0, s1
    mv      a1, s2
    mv      a2, s3
    la      a3, g_sens_dec
    call    mc_sensor_decode_ina219
    j       .Lr219_ret
.Lr219_err:
    /* Always power down INA219 even on mid-read I2C error (solar battery life) */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x3998
    call    _rv_i2c_wr_reg16
    li      a0, 0
.Lr219_ret:
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Read INA226 (addr=a0): g_sens_dec[0]=mv, [4]=tenth_ma, [8]=mw -> 1/0 */
_rv_read_ina226:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    /* Triggered shunt+bus (0x4523), wait 4 ms */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x4523
    call    _rv_i2c_wr_reg16
    bnez    a0, .Lr226_err
    li      a0, 4
    call    hal_delay_ms
    mv      a0, s0
    li      a1, 0x02
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr226_err
    mv      s1, a0
    mv      a0, s0
    li      a1, 0x04
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr226_err
    mv      s2, a0
    mv      a0, s0
    li      a1, 0x03
    call    _rv_i2c_rd_reg16
    bltz    a0, .Lr226_err
    mv      s3, a0
    /* Power down (0x4520) */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x4520
    call    _rv_i2c_wr_reg16
    la      t0, g_sens_ina226_id
    lw      a0, 0(t0)
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    la      a4, g_sens_dec
    call    mc_sensor_decode_ina226
    j       .Lr226_ret
.Lr226_err:
    /* Always power down INA226 even on mid-read I2C error */
    mv      a0, s0
    li      a1, 0x00
    li      a2, 0x4520
    call    _rv_i2c_wr_reg16
    li      a0, 0
.Lr226_ret:
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Read DS3231 (addr=a0): g_sens_dec[0]=epoch, [4]=temp_deci_c -> 1/0 */
_rv_read_ds3231:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    la      t0, g_sens_tx
    sb      zero, 0(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_rx
    li      a4, 16
    call    _rv_i2c_wr_rd
    bnez    a0, .Lrds_err
    la      a0, g_sens_rx
    lbu     a1, 14(a0)
    lbu     a2, 15(a0)
    la      a3, g_sens_dec
    call    mc_sensor_decode_ds3231
    beqz    a0, .Lrds_no_ep
    la      t0, g_sens_dec
    lw      t1, 0(t0)
    li      t2, 1700000000
    bltu    t1, t2, .Lrds_temp
    la      t0, g_sens_node
    lw      t0, 0(t0)
    beqz    t0, .Lrds_temp
    sw      t1, NODE_OFF_RTC_SEC(t0)
    j       .Lrds_temp
.Lrds_no_ep:
    la      t0, g_sens_dec
    sw      zero, 0(t0)
.Lrds_temp:
    /* Read 2-byte temperature from 0x11 */
    la      t0, g_sens_tx
    li      t1, 0x11
    sb      t1, 0(t0)
    mv      a0, s0
    mv      a1, t0
    li      a2, 1
    la      a3, g_sens_rx
    li      a4, 2
    call    _rv_i2c_wr_rd
    bnez    a0, .Lrds_err
    la      t0, g_sens_rx
    lb      t1, 0(t0)                   /* signed integer deg C */
    lbu     t2, 1(t0)
    srli    t2, t2, 6                   /* quarter-degree fraction */
    slli    t1, t1, 2
    add     t1, t1, t2                  /* t_q4 */
    li      t3, 10
    mul     t1, t1, t3
    li      t3, 4
    div     t1, t1, t3                  /* deci_c */
    la      t0, g_sens_dec
    sw      t1, 4(t0)
    li      a0, 1
    j       .Lrds_ret
.Lrds_err:
    li      a0, 0
.Lrds_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ============================================================================
 * 4. hal_sensors_poll_lpp(u8 *buf=a0, u32 cap=a1, u32 pos=a2) -> new_pos
 * ============================================================================ */
.section .text.hal_sensors_poll_lpp, "ax", @progbits
.balign 4
.globl hal_sensors_poll_lpp
.type hal_sensors_poll_lpp, @function
hal_sensors_poll_lpp:
    /* Register map: s0=buf, s1=cap, s2=pos, s3=idx, s4=count, s5=slot_ptr, s6=ch, s7=type */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      s7, 12(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lpl_done

    la      t0, g_sens_count
    lw      s4, 0(t0)
    beqz    s4, .Lpl_done
    li      s3, 0
    la      s5, g_sens_list

.Lpl_loop:
    bgeu    s3, s4, .Lpl_done
    lbu     s7, 0(s5)                   /* type */
    lbu     a0, 1(s5)                   /* addr */
    lbu     s6, 2(s5)                   /* ch */

    li      t0, STYPE_AHTX0
    beq     s7, t0, .Lpl_aht
    li      t0, STYPE_BME280
    beq     s7, t0, .Lpl_bme
    li      t0, STYPE_BMP280
    beq     s7, t0, .Lpl_bme
    li      t0, STYPE_SHTC3
    beq     s7, t0, .Lpl_shtc3
    li      t0, STYPE_SHT4X
    beq     s7, t0, .Lpl_sht4x
    li      t0, STYPE_INA219
    beq     s7, t0, .Lpl_ina219
    li      t0, STYPE_INA226
    beq     s7, t0, .Lpl_ina226
    li      t0, STYPE_SHT3X
    beq     s7, t0, .Lpl_sht3x
    li      t0, STYPE_DS3231
    beq     s7, t0, .Lpl_ds3231
    j       .Lpl_next

.Lpl_aht:
    call    _rv_read_aht
    beqz    a0, .Lpl_next
    j       .Lpl_emit_th

.Lpl_shtc3:
    call    _rv_read_shtc3
    beqz    a0, .Lpl_next
    j       .Lpl_emit_th

.Lpl_sht4x:
    call    _rv_read_sht4x
    beqz    a0, .Lpl_next
    j       .Lpl_emit_th

.Lpl_sht3x:
    call    _rv_read_sht3x
    beqz    a0, .Lpl_next

.Lpl_emit_th:
    /* g_sens_dec[0] = temp_x100, [4] = hum_x100 */
    la      t0, g_sens_dec
    lw      a3, 0(t0)
    li      t1, 10
    div     a3, a3, t1                  /* deci_c */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_temp
    add     s2, s2, a0

    la      t0, g_sens_dec
    lw      a3, 4(t0)
    li      t1, 50
    divu    a3, a3, t1                  /* half_pct */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_hum
    add     s2, s2, a0
    j       .Lpl_next

.Lpl_bme:
    call    _rv_read_bme
    beqz    a0, .Lpl_next
    la      t0, g_sens_dec
    lw      a3, 0(t0)
    li      t1, 10
    div     a3, a3, t1                  /* deci_c */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_temp
    add     s2, s2, a0

    la      t0, g_sens_dec
    lw      a3, 4(t0)
    li      t1, 10
    divu    a3, a3, t1                  /* deci_hpa = Pa / 10 */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_baro
    add     s2, s2, a0

    li      t0, STYPE_BME280
    bne     s7, t0, .Lpl_next
    la      t0, g_sens_dec
    lw      a3, 8(t0)
    srli    a3, a3, 9                   /* half_pct = hum_q22_10 >> 9 */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_hum
    add     s2, s2, a0
    j       .Lpl_next

.Lpl_ina219:
    call    _rv_read_ina219
    beqz    a0, .Lpl_next
    j       .Lpl_emit_ina

.Lpl_ina226:
    call    _rv_read_ina226
    beqz    a0, .Lpl_next

.Lpl_emit_ina:
    /* g_sens_dec[0] = bus_mv, [4] = cur_tenth_ma, [8] = pwr_mw */
    la      t0, g_sens_dec
    lw      a3, 0(t0)
    li      t1, 10
    div     a3, a3, t1                  /* centi_v */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_volt
    add     s2, s2, a0

    la      t0, g_sens_dec
    lw      a3, 4(t0)
    li      t1, 10
    div     a3, a3, t1                  /* mA */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_curr
    add     s2, s2, a0

    la      t0, g_sens_dec
    lw      a3, 8(t0)
    li      t1, 1000
    divu    a3, a3, t1                  /* watts */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_power
    add     s2, s2, a0
    j       .Lpl_next

.Lpl_ds3231:
    call    _rv_read_ds3231
    beqz    a0, .Lpl_next
    la      t0, g_sens_dec
    lw      a3, 4(t0)                   /* deci_c */
    add     a0, s0, s2
    sub     a1, s1, s2
    mv      a2, s6
    call    mc_lpp_add_temp
    add     s2, s2, a0

.Lpl_next:
    addi    s3, s3, 1
    addi    s5, s5, 4
    j       .Lpl_loop

.Lpl_done:
    mv      a0, s2
    lw      s7, 12(sp)
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.size hal_sensors_poll_lpp, .-hal_sensors_poll_lpp

/* ============================================================================
 * 5. String Formatting Helpers + CLI formatters (scan & readings)
 * ============================================================================ */
.section .text.rv_sens_fmt, "ax", @progbits
.balign 4

/* Append NUL-terminated str a2 into (buf=a0, cap=a1, pos=a3) -> new pos in a0 */
_rv_fmt_puts:
    mv      t0, a3
1:  lbu     t1, 0(a2)
    beqz    t1, 2f
    bgeu    t0, a1, 2f
    add     t2, a0, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    addi    a2, a2, 1
    j       1b
2:  mv      a0, t0
    ret

/* Append char a2 into (buf=a0, cap=a1, pos=a3) -> new pos in a0 */
_rv_fmt_putc:
    bgeu    a3, a1, 1f
    add     t0, a0, a3
    sb      a2, 0(t0)
    addi    a0, a3, 1
    ret
1:  mv      a0, a3
    ret

/* Append 2-digit uppercase hex byte a2 into (buf=a0, cap=a1, pos=a3) -> new pos */
_rv_fmt_hex2:
    addi    t0, a3, 2
    bgtu    t0, a1, 1f
    la      t1, .Ls_hex
    srli    t2, a2, 4
    andi    t2, t2, 0x0F
    add     t2, t1, t2
    lbu     t2, 0(t2)
    add     t3, a0, a3
    sb      t2, 0(t3)
    andi    t2, a2, 0x0F
    add     t2, t1, t2
    lbu     t2, 0(t2)
    sb      t2, 1(t3)
    mv      a0, t0
    ret
1:  mv      a0, a3
    ret

/* Append unsigned decimal u32 a2 into (buf=a0, cap=a1, pos=a3) -> new pos */
_rv_fmt_u32:
    addi    sp, sp, -16
    li      t0, 0                       /* digit count */
    li      t1, 10
    mv      t2, a2
1:  remu    t3, t2, t1
    divu    t2, t2, t1
    addi    t3, t3, '0'
    add     t4, sp, t0
    sb      t3, 0(t4)
    addi    t0, t0, 1
    bnez    t2, 1b
    mv      t5, a3
2:  addi    t0, t0, -1
    bgeu    t5, a1, 3f
    add     t4, sp, t0
    lbu     t3, 0(t4)
    add     t4, a0, t5
    sb      t3, 0(t4)
    addi    t5, t5, 1
    bnez    t0, 2b
3:  mv      a0, t5
    addi    sp, sp, 16
    ret

/* Append signed fixed-point (val_x100 = a2) as [-]N.D (1 decimal) -> new pos */
_rv_fmt_x100_1d:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    bgez    s2, 1f
    neg     s2, s2
    mv      a0, s0
    mv      a1, s1
    li      a2, '-'
    mv      a3, s3
    call    _rv_fmt_putc
    mv      s3, a0
1:  li      t0, 100
    divu    a2, s2, t0
    mv      a0, s0
    mv      a1, s1
    mv      a3, s3
    call    _rv_fmt_u32
    mv      s3, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '.'
    mv      a3, s3
    call    _rv_fmt_putc
    mv      s3, a0
    li      t0, 100
    remu    a2, s2, t0
    li      t0, 10
    divu    a2, a2, t0
    mv      a0, s0
    mv      a1, s1
    mv      a3, s3
    call    _rv_fmt_u32
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Append signed fixed-point (val_x10 = a2) as [-]N.D -> new pos */
_rv_fmt_x10_1d:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    bgez    s2, 1f
    neg     s2, s2
    mv      a0, s0
    mv      a1, s1
    li      a2, '-'
    mv      a3, s3
    call    _rv_fmt_putc
    mv      s3, a0
1:  li      t0, 10
    divu    a2, s2, t0
    mv      a0, s0
    mv      a1, s1
    mv      a3, s3
    call    _rv_fmt_u32
    mv      s3, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '.'
    mv      a3, s3
    call    _rv_fmt_putc
    mv      s3, a0
    li      t0, 10
    remu    a2, s2, t0
    mv      a0, s0
    mv      a1, s1
    mv      a3, s3
    call    _rv_fmt_u32
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * u32 hal_sensors_format_scan(char *out=a0, u32 cap=a1) -> len
 *   Re-scans I2C bus (0x08..0x77) and formats detected devices & addresses.
 * ---------------------------------------------------------------------------- */
.section .text.hal_sensors_format_scan, "ax", @progbits
.balign 4
.globl hal_sensors_format_scan
.type hal_sensors_format_scan, @function
hal_sensors_format_scan:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)

    mv      s0, a0                      /* out */
    mv      s1, a1                      /* cap */
    li      s2, 0                       /* pos */

    /* Re-run sensor discovery */
    la      t0, g_sens_node
    lw      a0, 0(t0)
    call    hal_sensors_init

    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lfs_none

    /* Format all registered sensors first */
    la      t0, g_sens_count
    lw      s4, 0(t0)
    li      s3, 0
.Lfs_reg_lp:
    bgeu    s3, s4, .Lfs_raw_scan
    beqz    s2, 1f
    mv      a0, s0
    mv      a1, s1
    li      a2, ' '
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
1:  la      t0, g_sens_list
    slli    t1, s3, 2
    add     t0, t0, t1
    lbu     t2, 0(t0)                   /* type */
    la      t3, .Ls_name_tbl
    slli    t2, t2, 2
    add     t3, t3, t2
    lw      a2, 0(t3)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '@'
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_0x
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    la      t0, g_sens_list
    slli    t1, s3, 2
    add     t0, t0, t1
    lbu     a2, 1(t0)                   /* addr */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_hex2
    mv      s2, a0
    addi    s3, s3, 1
    j       .Lfs_reg_lp

.Lfs_raw_scan:
    /* Also probe unknown responding addresses 0x08..0x77 */
    li      s3, 0x08
.Lfs_probe_lp:
    mv      a0, s3
    call    _rv_sens_has_addr
    bnez    a0, .Lfs_probe_nx
    mv      a0, s3
    call    _rv_i2c_probe
    beqz    a0, .Lfs_probe_nx
    beqz    s2, 1f
    mv      a0, s0
    mv      a1, s1
    li      a2, ' '
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
1:  mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_0x
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    mv      a2, s3
    mv      a3, s2
    call    _rv_fmt_hex2
    mv      s2, a0
.Lfs_probe_nx:
    addi    s3, s3, 1
    li      t0, 0x77
    ble     s3, t0, .Lfs_probe_lp

    bnez    s2, .Lfs_nl
.Lfs_none:
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_none
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
.Lfs_nl:
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_nl
    mv      a3, s2
    call    _rv_fmt_puts
    lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
.size hal_sensors_format_scan, .-hal_sensors_format_scan

/* ----------------------------------------------------------------------------
 * u32 hal_sensors_format_readings(NodeState *node=a0, char *out=a1, u32 cap=a2) -> len
 *   Formats battery + all live I2C sensor readings for CLI `sensors` / `telemetry`.
 * ---------------------------------------------------------------------------- */
.section .text.hal_sensors_format_readings, "ax", @progbits
.balign 4
.globl hal_sensors_format_readings
.type hal_sensors_format_readings, @function
hal_sensors_format_readings:
    /* Register map: s0=out, s1=cap, s2=pos, s3=idx, s4=count, s5=slot_ptr, s6=node, s7=type */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      s7, 12(sp)

    mv      s6, a0                      /* node */
    mv      s0, a1                      /* out */
    mv      s1, a2                      /* cap */
    li      s2, 0                       /* pos */

    /* Battery voltage first */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_batt
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    lhu     a2, NODE_OFF_BATT_MV(s6)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_mv
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0

    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lfr_nl

    la      t0, g_sens_count
    lw      s4, 0(t0)
    li      s3, 0
    la      s5, g_sens_list

.Lfr_loop:
    bgeu    s3, s4, .Lfr_nl
    lbu     s7, 0(s5)                   /* type */
    lbu     a0, 1(s5)                   /* addr */

    li      t0, STYPE_AHTX0
    beq     s7, t0, .Lfr_aht
    li      t0, STYPE_BME280
    beq     s7, t0, .Lfr_bme
    li      t0, STYPE_BMP280
    beq     s7, t0, .Lfr_bme
    li      t0, STYPE_SHTC3
    beq     s7, t0, .Lfr_shtc3
    li      t0, STYPE_SHT4X
    beq     s7, t0, .Lfr_sht4x
    li      t0, STYPE_INA219
    beq     s7, t0, .Lfr_ina219
    li      t0, STYPE_INA226
    beq     s7, t0, .Lfr_ina226
    li      t0, STYPE_SHT3X
    beq     s7, t0, .Lfr_sht3x
    li      t0, STYPE_DS3231
    beq     s7, t0, .Lfr_ds3231
    j       .Lfr_next

.Lfr_pfx_hdr:
    /* Helper jumped to with ra? No, inline small block below */
.Lfr_aht:
    call    _rv_read_aht
    beqz    a0, .Lfr_next
    j       .Lfr_fmt_th
.Lfr_shtc3:
    call    _rv_read_shtc3
    beqz    a0, .Lfr_next
    j       .Lfr_fmt_th
.Lfr_sht4x:
    call    _rv_read_sht4x
    beqz    a0, .Lfr_next
    j       .Lfr_fmt_th
.Lfr_sht3x:
    call    _rv_read_sht3x
    beqz    a0, .Lfr_next

.Lfr_fmt_th:
    /* " chN=T.DC,H.D%" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_ch_pfx
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    lbu     a2, 2(s5)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '='
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 0(t0)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x100_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_c
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, ','
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 4(t0)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x100_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_pct
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    j       .Lfr_next

.Lfr_bme:
    call    _rv_read_bme
    beqz    a0, .Lfr_next
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_ch_pfx
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    lbu     a2, 2(s5)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '='
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 0(t0)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x100_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_c
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, ','
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 4(t0)
    li      t1, 10
    divu    a2, a2, t1                  /* deci_hpa */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x10_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_hpa
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    li      t0, STYPE_BME280
    bne     s7, t0, .Lfr_next
    mv      a0, s0
    mv      a1, s1
    li      a2, ','
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 8(t0)
    li      t1, 100
    mul     a2, a2, t1
    srli    a2, a2, 10                  /* hum_x100 */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x100_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_pct
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    j       .Lfr_next

.Lfr_ina219:
    call    _rv_read_ina219
    beqz    a0, .Lfr_next
    j       .Lfr_fmt_ina
.Lfr_ina226:
    call    _rv_read_ina226
    beqz    a0, .Lfr_next

.Lfr_fmt_ina:
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_ch_pfx
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    lbu     a2, 2(s5)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '='
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 0(t0)                   /* bus_mv */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_mv
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, ','
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 4(t0)                   /* cur_tenth_ma */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x10_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_ma
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, ','
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 8(t0)                   /* pwr_mw */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_mw
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    j       .Lfr_next

.Lfr_ds3231:
    call    _rv_read_ds3231
    beqz    a0, .Lfr_next
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_ch_pfx
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0
    lbu     a2, 2(s5)
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_u32
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    li      a2, '='
    mv      a3, s2
    call    _rv_fmt_putc
    mv      s2, a0
    la      t0, g_sens_dec
    lw      a2, 4(t0)                   /* deci_c */
    mv      a0, s0
    mv      a1, s1
    mv      a3, s2
    call    _rv_fmt_x10_1d
    mv      s2, a0
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_c
    mv      a3, s2
    call    _rv_fmt_puts
    mv      s2, a0

.Lfr_next:
    addi    s3, s3, 1
    addi    s5, s5, 4
    j       .Lfr_loop

.Lfr_nl:
    mv      a0, s0
    mv      a1, s1
    la      a2, .Ls_nl
    mv      a3, s2
    call    _rv_fmt_puts
    lw      s7, 12(sp)
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.size hal_sensors_format_readings, .-hal_sensors_format_readings
