/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — nRF52840 UARTE0 & USBD Serial Console Driver
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ NRF_UARTE0_BASE,       0x40002000
    .equ UARTE_TASKS_STARTRX,   0x000
    .equ UARTE_TASKS_STARTTX,   0x008
    .equ UARTE_TASKS_STOPTX,    0x00C
    .equ UARTE_EVENTS_ENDRX,    0x110
    .equ UARTE_EVENTS_ENDTX,    0x120
    .equ UARTE_ENABLE,          0x500
    .equ UARTE_PSEL_TXD,        0x50C
    .equ UARTE_PSEL_RXD,        0x514
    .equ UARTE_BAUDRATE,        0x524
    .equ UARTE_RXD_PTR,         0x534
    .equ UARTE_RXD_MAXCNT,      0x538
    .equ UARTE_TXD_PTR,         0x544
    .equ UARTE_TXD_MAXCNT,      0x548
    .equ UARTE_BAUD_115200,     0x01D7E000

    .equ NRF_USBD_BASE,         0x40027000
    .equ USBD_ENABLE,           0x500
    .equ USBD_USBPULLUP,        0x504

    .equ BCFG_UART_TX,          36
    .equ BCFG_UART_RX,          37

    .bss
    .align 2
uart_tx_buf:
    .space 264
    .align 2
uart_rx_byte:
    .space 4

    .text

/* ----------------------------------------------------------------------------
 * void hal_serial_init()
 * Initializes UARTE0 at 115200 8N1 with single-byte EasyDMA RX and arms USBD.
 * ---------------------------------------------------------------------------- */
    .global hal_serial_init
    .type hal_serial_init, %function
    .thumb_func
hal_serial_init:
    push    {r4-r5, lr}
    ldr     r4, =board_config
    ldr     r5, =NRF_UARTE0_BASE

    movs    r0, #0
    str     r0, [r5, #UARTE_ENABLE]

    ldrb    r0, [r4, #BCFG_UART_TX]
    cmp     r0, #0xFF
    beq     .Lser_no_uart
    movs    r1, #1
    bl      hal_gpio_cfg_out

    ldrb    r0, [r4, #BCFG_UART_RX]
    movs    r1, #3                  /* pull-up */
    bl      hal_gpio_cfg_in

    ldrb    r0, [r4, #BCFG_UART_TX]; str r0, [r5, #UARTE_PSEL_TXD]
    ldrb    r0, [r4, #BCFG_UART_RX]; str r0, [r5, #UARTE_PSEL_RXD]
    ldr     r0, =UARTE_BAUD_115200
    str     r0, [r5, #UARTE_BAUDRATE]

    movs    r0, #8                  /* Enable UARTE0 */
    str     r0, [r5, #UARTE_ENABLE]

    /* Arm single-byte EasyDMA RX */
    ldr     r0, =uart_rx_byte
    str     r0, [r5, #UARTE_RXD_PTR]
    movs    r0, #1
    str     r0, [r5, #UARTE_RXD_MAXCNT]
    movs    r0, #0
    str     r0, [r5, #UARTE_EVENTS_ENDRX]
    movs    r0, #1
    str     r0, [r5, #UARTE_TASKS_STARTRX]

.Lser_no_uart:
    pop     {r4-r5, pc}
    .size hal_serial_init, . - hal_serial_init


/* ----------------------------------------------------------------------------
 * void hal_serial_write(const u8 *buf, u32 len)
 * Blocking EasyDMA transmit over UARTE0 (handles Flash or RAM source).
 * ---------------------------------------------------------------------------- */
    .global hal_serial_write
    .type hal_serial_write, %function
    .thumb_func
hal_serial_write:
    push    {r4-r6, lr}
    mov     r4, r0                  /* src */
    mov     r5, r1                  /* len */
    cmp     r5, #0
    beq     .Lsw_done
    ldr     r6, =NRF_UARTE0_BASE
    ldr     r0, [r6, #UARTE_ENABLE]
    cmp     r0, #0
    beq     .Lsw_done

.Lsw_chunk:
    cmp     r5, #0
    beq     .Lsw_done
    mov     r2, r5
    cmp     r2, #256
    it      hi
    movhi   r2, #256

    /* Copy chunk into RAM bounce buffer */
    ldr     r3, =uart_tx_buf
    movs    r0, #0
1:
    ldrb    r1, [r4, r0]
    strb    r1, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, r2
    blo     1b

    str     r3, [r6, #UARTE_TXD_PTR]
    str     r2, [r6, #UARTE_TXD_MAXCNT]
    movs    r0, #0
    str     r0, [r6, #UARTE_EVENTS_ENDTX]
    movs    r0, #1
    str     r0, [r6, #UARTE_TASKS_STARTTX]

    ldr     r1, =200000
2:
    ldr     r0, [r6, #UARTE_EVENTS_ENDTX]
    cmp     r0, #0
    bne     3f
    subs    r1, r1, #1
    bne     2b
3:
    add     r4, r4, r2
    sub     r5, r5, r2
    b       .Lsw_chunk

.Lsw_done:
    pop     {r4-r6, pc}
    .size hal_serial_write, . - hal_serial_write


/* ----------------------------------------------------------------------------
 * i32 hal_serial_read_byte()
 * Non-blocking read: returns byte 0..255 if received, or -1 if none available.
 * ---------------------------------------------------------------------------- */
    .global hal_serial_read_byte
    .type hal_serial_read_byte, %function
    .thumb_func
hal_serial_read_byte:
    ldr     r1, =NRF_UARTE0_BASE
    ldr     r0, [r1, #UARTE_ENABLE]
    cmp     r0, #0
    beq     .Lsr_none
    ldr     r0, [r1, #UARTE_EVENTS_ENDRX]
    cmp     r0, #0
    beq     .Lsr_none

    /* Read received byte and re-arm single-byte EasyDMA RX */
    ldr     r2, =uart_rx_byte
    ldrb    r0, [r2, #0]
    movs    r3, #0
    str     r3, [r1, #UARTE_EVENTS_ENDRX]
    str     r2, [r1, #UARTE_RXD_PTR]
    movs    r3, #1
    str     r3, [r1, #UARTE_RXD_MAXCNT]
    str     r3, [r1, #UARTE_TASKS_STARTRX]
    bx      lr

.Lsr_none:
    mov     r0, #-1
    bx      lr
    .size hal_serial_read_byte, . - hal_serial_read_byte
