/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Nordic SoftDevice S140 6.1.1 BLE NUS + LESC Driver
 *
 * Full over-the-air 2.4 GHz Bluetooth LE peripheral stack over S140 6.1.1 SVCs
 * (resident below 0x00026000 on Heltec T096, ProMicro, T114, MeshPocket):
 *   - Safe coexistence with bare-metal USBD CDC-ACM, RTC1, WDT, SAADC, SX1262:
 *       * Priority-safe NVIC setup (SWI2_EGU2 @ P6 = 0xC0)
 *       * VBUS + HFCLK management via SVC (keeps USB 32 MHz XTAL alive!)
 *       * Synchronous flash erase/write via SVC 0x28/0x29 + SoC event poll
 *       * Clean SoftDevice teardown before 1200-baud UF2 reset or SRAM OTA
 *   - Nordic UART Service (6E400001-B5A3-F393-E0A9-E50E24DCCA9E):
 *       * RX (0x0002, Write + WriteNoRsp, SEC_AUTHENTICATED, wr_auth flow ctrl)
 *       * TX (0x0003, Read + Notify, SEC_AUTHENTICATED, CCCD)
 *       * ATT MTU 247, DLE + 1M/2M PHY negotiation, +8 dBm TX power
 *       * 8-slot RX frame queue + 16-slot TX notification FIFO (lossless sync!)
 *   - LE Secure Connections (LESC) Passkey Pairing:
 *       * Constant-time NIST P-256 keypair & ECDH via mc_p256_pubkey/mc_p256_ecdh
 *       * Live 6-digit passkey display (g_ui_ble_pin / g_ui_ble_pin_active)
 *       * 4-slot 50-byte MCRS-compatible Bond store + AES-128 IRK RPA resolution
 *       * Exponential brute-force lockout (3 free -> 60s..3600s; abandoned reset)
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .equ SD_INFO_BASE,                  0x00003000
    .equ SD_INFO_MAGIC,                 0x51B1E5DB
    .equ SD_APP_VECTORS,                0x00026000
    .equ SD_APP_RAM_BASE,               0x20004000
    .equ SD_FWID_S140_6_1_1,            0x00B6

    .equ SCB_VTOR,                      0xE000ED08
    .equ NVIC_ISER0,                    0xE000E100
    .equ NVIC_ICER0,                    0xE000E180
    .equ NVIC_ICPR0,                    0xE000E280
    .equ NVIC_IPR_SWI2,                 0xE000E416  /* IRQ 22 priority byte */
    .equ SWI2_IRQ_BIT,                  (1 << 22)

    .equ NRF_POWER_BASE,                0x40000000
    .equ CLK_TASKS_HFCLKSTART,          0x000
    .equ CLK_EVENTS_HFSTARTED,          0x100
    .equ PWR_INTENCLR,                  0x308
    .equ POWER_USBREGSTATUS,            0x438

    .equ BCFG_BOARD_ID,                 0
    .equ BCFG_LFCLK_SRC,                38

    /* --- S140 6.1.1 Supervisor Call Numbers --- */
    .equ SVC_SD_ENABLE,                 0x10
    .equ SVC_SD_DISABLE,                0x11
    .equ SVC_SD_VTOR_SET,               0x13
    .equ SVC_SD_FLASH_ERASE,            0x28
    .equ SVC_SD_FLASH_WRITE,            0x29
    .equ SVC_SD_RAND_GET,               0x31
    .equ SVC_SD_SYS_OFF,                0x33
    .equ SVC_SD_HFCLK_REQ,              0x42
    .equ SVC_SD_HFCLK_REL,              0x43
    .equ SVC_SD_HFCLK_IS_RUN,           0x44
    .equ SVC_SD_EVT_GET,                0x4B
    .equ SVC_SD_TEMP_GET,               0x4C
    .equ SVC_SD_USBPWRRDY_EN,           0x4D
    .equ SVC_SD_USBDETECTED_EN,         0x4E
    .equ SVC_SD_USBREMOVED_EN,          0x4F
    .equ SVC_SD_USBREGSTATUS_GET,       0x50

    .equ SVC_SD_BLE_ENABLE,             0x60
    .equ SVC_SD_BLE_EVT_GET,            0x61
    .equ SVC_SD_BLE_UUID_VS_ADD,        0x62
    .equ SVC_SD_BLE_USER_MEM_REPLY,     0x66
    .equ SVC_SD_BLE_OPT_SET,            0x67
    .equ SVC_SD_BLE_CFG_SET,            0x69
    .equ SVC_SD_GAP_ADV_CONFIGURE,      0x72
    .equ SVC_SD_GAP_ADV_START,          0x73
    .equ SVC_SD_GAP_ADV_STOP,           0x74
    .equ SVC_SD_GAP_CONN_PARAM_UPD,     0x75
    .equ SVC_SD_GAP_DISCONNECT,         0x76
    .equ SVC_SD_GAP_TX_POWER_SET,       0x77
    .equ SVC_SD_GAP_DEV_NAME_SET,       0x7C
    .equ SVC_SD_GAP_SEC_PARAMS_REPLY,   0x7F
    .equ SVC_SD_GAP_LESC_DHKEY_REPLY,   0x81
    .equ SVC_SD_GAP_SEC_INFO_REPLY,     0x86
    .equ SVC_SD_GAP_PHY_UPDATE,         0x8F
    .equ SVC_SD_GAP_DATA_LEN_UPDATE,    0x90
    .equ SVC_SD_GATTS_SERVICE_ADD,      0xA8
    .equ SVC_SD_GATTS_CHAR_ADD,         0xAA
    .equ SVC_SD_GATTS_HVX,              0xAE
    .equ SVC_SD_GATTS_RW_AUTH_REPLY,    0xB0
    .equ SVC_SD_GATTS_SYS_ATTR_SET,     0xB1
    .equ SVC_SD_GATTS_MTU_REPLY,        0xB5

    /* --- S140 SoC & BLE Event IDs --- */
    .equ NRF_EVT_FLASH_OP_SUCCESS,      2
    .equ NRF_EVT_FLASH_OP_ERROR,        3
    .equ NRF_EVT_USB_DETECTED,          10
    .equ NRF_EVT_USB_REMOVED,           11

    .equ BLE_EVT_USER_MEM_REQ,          0x01
    .equ BLE_GAP_EVT_CONNECTED,         0x10
    .equ BLE_GAP_EVT_DISCONNECTED,      0x11
    .equ BLE_GAP_EVT_SEC_PARAMS_REQ,    0x13
    .equ BLE_GAP_EVT_SEC_INFO_REQ,      0x14
    .equ BLE_GAP_EVT_PASSKEY_DISPLAY,   0x15
    .equ BLE_GAP_EVT_LESC_DHKEY_REQ,    0x18
    .equ BLE_GAP_EVT_AUTH_STATUS,       0x19
    .equ BLE_GAP_EVT_CONN_SEC_UPDATE,   0x1A
    .equ BLE_GAP_EVT_PHY_UPD_REQ,       0x21
    .equ BLE_GAP_EVT_DATA_LEN_UPD_REQ,  0x23
    .equ BLE_GATTS_EVT_WRITE,           0x50
    .equ BLE_GATTS_EVT_RW_AUTH_REQ,     0x51
    .equ BLE_GATTS_EVT_SYS_ATTR_MISS,   0x52
    .equ BLE_GATTS_EVT_MTU_REQ,         0x55
    .equ BLE_GATTS_EVT_TIMEOUT,         0x56

    /* --- BLE Config & Queue Constants --- */
    .equ BLE_CONN_TAG,                  1
    .equ BLE_ATT_MTU,                   247
    .equ BLE_MAX_PAYLOAD,               244
    .equ BLE_NO_CONN,                   0xFFFF
    .equ BLE_BOND_LEN,                  50
    .equ BLE_MAX_BONDS,                 4

    .equ BLE_RXQ_SLOTS,                 8
    .equ BLE_RXQ_STRIDE,                248     /* u16 len + u16 pad + u8 data[244] */
    .equ BLE_TXQ_SLOTS,                 16
    .equ BLE_TXQ_STRIDE,                248     /* u16 len + u16 pad + u8 data[244] */

/* ============================================================================
 * BSS State (4-byte aligned for SoftDevice DMA & struct pointers)
 * ============================================================================ */
    .bss
    .balign 4
sd_enabled_flag:        .word 0
sd_ble_running:         .word 0
sd_usb_hfclk:           .word 0
sd_evt_pending:         .word 0

    .global g_ble_connected
g_ble_connected:        .word 0
    .global g_ui_ble_pin
g_ui_ble_pin:           .word 0
    .global g_ui_ble_pin_active
g_ui_ble_pin_active:    .word 0
    .global g_ui_ble_redraw
g_ui_ble_redraw:        .word 0

/* BLE Link / Pairing State */
ble_conn_handle:        .hword 0xFFFF
ble_rx_handle:          .hword 0
ble_tx_handle:          .hword 0
ble_adv_handle:         .byte 0xFF
ble_authenticated:      .byte 0
ble_pairing_started:    .byte 0
ble_scan_len:           .byte 0
    .balign 4
ble_fixed_pin:          .word 0
ble_pair_failures:      .word 0
ble_pair_lock_until_ms: .word 0
ble_peer_addr:          .space 8        /* 7B ble_gap_addr_t + 1B pad */

/* Persistent SoftDevice Shared Buffers (must remain valid across SVCs!) */
    .balign 4
sh_evt_buf:             .space 512      /* BLE_EVT_LEN_MAX */
sh_adv_buf:             .space 32       /* 21B used */
sh_scan_buf:            .space 32       /* 2 + name_len used */
sh_passkey:             .space 8        /* 6 ASCII digits */
sh_own_enc:             .space 28       /* EncKey (28B): enc_info[17], pad, ediv(2), rand[8] */
sh_own_pk:              .space 64       /* Own P-256 public key (X_le[32] || Y_le[32]) */
sh_peer_id:             .space 24       /* IdKey (23B + 1B pad): irk[16], addr[7] */
sh_peer_pk:             .space 64       /* Peer P-256 public key (X_le[32] || Y_le[32]) */
ble_priv_be:            .space 32       /* Own P-256 secret scalar (big-endian) */

/* 4-slot MCRS-compatible Bond Table (4 x 50 = 200B) */
    .balign 4
g_sd_bonds:             .space (BLE_MAX_BONDS * BLE_BOND_LEN)
g_sd_bond_cnt:          .word 0
g_sd_bonds_dirty:       .word 0

/* Lockless RX (8 x 248B) and TX (16 x 248B) Frame Queues */
    .balign 4
ble_rxq_head:           .word 0
ble_rxq_tail:           .word 0
ble_rxq_count:          .word 0
ble_rxq_buf:            .space (BLE_RXQ_SLOTS * BLE_RXQ_STRIDE)

    .balign 4
ble_txq_head:           .word 0
ble_txq_tail:           .word 0
ble_txq_count:          .word 0
ble_txq_buf:            .space (BLE_TXQ_SLOTS * BLE_TXQ_STRIDE)

/* ============================================================================
 * Read-Only Constants & UUIDs
 * ============================================================================ */
    .section .rodata.sd_ble, "a", %progbits
    .balign 4
/* Nordic UART Service base UUID (little-endian; bytes 12..13 take u16 UUID) */
.Lnus_base_uuid:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x00,0x00,0x40,0x6E

/* Fast connection parameters for OTA upload: 7.5..15 ms, latency 0, timeout 20 s */
    .balign 2
.Lupload_conn_params:
    .hword 6, 12, 0, 2000

/* Config byte templates for SD_BLE_CFG_SET */
.Lcfg_gap:      .byte BLE_CONN_TAG, 0, 1, 0, 6, 0
.Lcfg_gatt:     .byte BLE_CONN_TAG, 0, 247, 0
.Lcfg_gatts:    .byte BLE_CONN_TAG, 0, 2
.Lcfg_roles:    .byte 1, 1, 0, 0, 0
.Lcfg_vsuuid:   .byte 1

.Ls_mc_pfx:     .asciz "MeshCore-"
.Ls_ota_pfx:    .asciz "MeshCore-OTA-"

/* ============================================================================
 * Direct S140 SVC Wrappers & Low-Level SoC Helpers
 * ============================================================================ */
    .text

    .global sd_present
    .type sd_present, %function
    .thumb_func
sd_present:
    ldr     r0, =SD_INFO_BASE
    ldr     r1, [r0, #4]
    ldr     r2, =SD_INFO_MAGIC
    cmp     r1, r2
    bne     1f
    ldr     r1, [r0, #8]
    ldr     r2, =SD_APP_VECTORS
    cmp     r1, r2
    bne     1f
    ldrh    r1, [r0, #12]
    movw    r2, #SD_FWID_S140_6_1_1
    cmp     r1, r2
    bne     1f
    movs    r0, #1
    bx      lr
1:  movs    r0, #0
    bx      lr
    .size sd_present, . - sd_present

    .global sd_is_enabled
    .type sd_is_enabled, %function
    .thumb_func
sd_is_enabled:
    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    bx      lr
    .size sd_is_enabled, . - sd_is_enabled

    .global sd_softdevice_enable
    .type sd_softdevice_enable, %function
    .thumb_func
sd_softdevice_enable:
    svc     #SVC_SD_ENABLE
    bx      lr

    .global sd_softdevice_disable
    .type sd_softdevice_disable, %function
    .thumb_func
sd_softdevice_disable:
    svc     #SVC_SD_DISABLE
    bx      lr

    .global sd_softdevice_vector_table_base_set
    .type sd_softdevice_vector_table_base_set, %function
    .thumb_func
sd_softdevice_vector_table_base_set:
    svc     #SVC_SD_VTOR_SET
    bx      lr

    .global sd_flash_page_erase
    .type sd_flash_page_erase, %function
    .thumb_func
sd_flash_page_erase:
    svc     #SVC_SD_FLASH_ERASE
    bx      lr

    .global sd_flash_write
    .type sd_flash_write, %function
    .thumb_func
sd_flash_write:
    svc     #SVC_SD_FLASH_WRITE
    bx      lr

    .global sd_rand_application_vector_get
    .type sd_rand_application_vector_get, %function
    .thumb_func
sd_rand_application_vector_get:
    svc     #SVC_SD_RAND_GET
    bx      lr

    .global sd_power_system_off
    .type sd_power_system_off, %function
    .thumb_func
sd_power_system_off:
    svc     #SVC_SD_SYS_OFF
    bx      lr

    .global sd_clock_hfclk_request
    .type sd_clock_hfclk_request, %function
    .thumb_func
sd_clock_hfclk_request:
    svc     #SVC_SD_HFCLK_REQ
    bx      lr

    .global sd_ble_enable
    .type sd_ble_enable, %function
    .thumb_func
sd_ble_enable:
    svc     #SVC_SD_BLE_ENABLE
    bx      lr

    .global sd_ble_gap_adv_start
    .type sd_ble_gap_adv_start, %function
    .thumb_func
sd_ble_gap_adv_start:
    svc     #SVC_SD_GAP_ADV_START
    bx      lr

/* Default fault handler for SoftDevice assertions -> safe reboot */
    .type _sd_fault_handler, %function
    .thumb_func
_sd_fault_handler:
    b       hal_reboot

/* SWI2_EGU2_IRQHandler: latches SoftDevice BLE/SoC event wakeup */
    .global SWI2_EGU2_IRQHandler
    .type SWI2_EGU2_IRQHandler, %function
    .thumb_func
SWI2_EGU2_IRQHandler:
    ldr     r0, =sd_evt_pending
    movs    r1, #1
    str     r1, [r0]
    sev
    bx      lr

/* u32 sd_usbregstatus_get() -> POWER->USBREGSTATUS (via SVC if SD active) */
    .global sd_usbregstatus_get
    .type sd_usbregstatus_get, %function
    .thumb_func
sd_usbregstatus_get:
    push    {lr}
    sub     sp, sp, #8
    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    cmp     r0, #0
    beq     1f
    movs    r0, #0
    str     r0, [sp, #0]
    mov     r0, sp
    svc     #SVC_SD_USBREGSTATUS_GET
    ldr     r0, [sp, #0]
    add     sp, sp, #8
    pop     {pc}
1:  ldr     r0, =NRF_POWER_BASE
    ldr     r0, [r0, #POWER_USBREGSTATUS]
    add     sp, sp, #8
    pop     {pc}
    .size sd_usbregstatus_get, . - sd_usbregstatus_get

/* void sd_ensure_usb_hfclk() — keeps 32 MHz crystal running for USBD while SD is on */
    .global sd_ensure_usb_hfclk
    .type sd_ensure_usb_hfclk, %function
    .thumb_func
sd_ensure_usb_hfclk:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Luhf_done
    ldr     r1, =sd_usb_hfclk
    ldr     r0, [r1]
    cmp     r0, #0
    bne     .Luhf_done
    movs    r0, #1
    str     r0, [r1]
    svc     #SVC_SD_HFCLK_REQ
    bl      hal_millis
    mov     r4, r0
1:  movs    r0, #0
    str     r0, [sp, #0]
    mov     r0, sp
    svc     #SVC_SD_HFCLK_IS_RUN
    ldr     r0, [sp, #0]
    cmp     r0, #0
    bne     .Luhf_done
    bl      hal_millis
    subs    r0, r0, r4
    cmp     r0, #15
    blo     1b
.Luhf_done:
    add     sp, sp, #8
    pop     {r4, pc}
    .size sd_ensure_usb_hfclk, . - sd_ensure_usb_hfclk

/* void sd_disable_if_enabled() — clean teardown before UF2 reset or SRAM OTA */
    .global sd_disable_if_enabled
    .type sd_disable_if_enabled, %function
    .thumb_func
sd_disable_if_enabled:
    push    {r4, lr}
    ldr     r4, =sd_enabled_flag
    ldr     r0, [r4]
    cmp     r0, #0
    beq     2f
    movs    r0, #0
    str     r0, [r4]
    ldr     r1, =sd_ble_running;     str r0, [r1]
    ldr     r1, =sd_usb_hfclk;       str r0, [r1]
    ldr     r1, =g_ble_connected;    str r0, [r1]
    ldr     r1, =g_ui_ble_pin_active;str r0, [r1]
    ldr     r1, =g_ui_ble_pin;       str r0, [r1]

    /* Mask SWI2_EGU2 before disabling SoftDevice */
    ldr     r1, =NVIC_ICER0
    mov     r0, #SWI2_IRQ_BIT
    str     r0, [r1]
    svc     #SVC_SD_DISABLE

    /* Restore VTOR to application vector table 0x00026000 */
    ldr     r1, =SCB_VTOR
    ldr     r0, =SD_APP_VECTORS
    str     r0, [r1]
    dsb
    isb

    /* Re-start 32 MHz HFCLK directly in case USB or radio needs it */
    ldr     r1, =NRF_POWER_BASE
    movs    r0, #0
    str     r0, [r1, #CLK_EVENTS_HFSTARTED]
    movs    r0, #1
    str     r0, [r1, #CLK_TASKS_HFCLKSTART]
    ldr     r2, =100000
1:  ldr     r0, [r1, #CLK_EVENTS_HFSTARTED]
    cmp     r0, #0
    bne     2f
    subs    r2, r2, #1
    bne     1b
2:  pop     {r4, pc}
    .size sd_disable_if_enabled, . - sd_disable_if_enabled

/* Internal: dispatch non-flash SoC events (USB VBUS detect/remove) */
    .type _sd_handle_soc_evt, %function
    .thumb_func
_sd_handle_soc_evt:
    push    {lr}
    cmp     r0, #NRF_EVT_USB_DETECTED
    bne     1f
    bl      sd_ensure_usb_hfclk
    pop     {pc}
1:  cmp     r0, #NRF_EVT_USB_REMOVED
    bne     2f
    ldr     r1, =sd_usb_hfclk
    ldr     r0, [r1]
    cmp     r0, #0
    beq     2f
    movs    r0, #0
    str     r0, [r1]
    svc     #SVC_SD_HFCLK_REL
2:  pop     {pc}

/* Internal: poll and dispatch pending SoC events */
    .type _sd_poll_soc, %function
    .thumb_func
_sd_poll_soc:
    push    {lr}
    sub     sp, sp, #8
1:  mov     r0, sp
    svc     #SVC_SD_EVT_GET
    cmp     r0, #0
    bne     2f
    ldr     r0, [sp, #0]
    bl      _sd_handle_soc_evt
    b       1b
2:  add     sp, sp, #8
    pop     {pc}

/* Internal: wait up to 2000 ms for NRF_EVT_FLASH_OP_SUCCESS(2) / ERROR(3) -> 1=ok, 0=err */
    .type _sd_wait_flash_done, %function
    .thumb_func
_sd_wait_flash_done:
    push    {r4, lr}
    sub     sp, sp, #8
    bl      hal_millis
    mov     r4, r0
1:  bl      hal_wdt_feed
    mov     r0, sp
    svc     #SVC_SD_EVT_GET
    cmp     r0, #0
    bne     2f
    ldr     r0, [sp, #0]
    cmp     r0, #NRF_EVT_FLASH_OP_SUCCESS
    beq     .Lwfd_ok
    cmp     r0, #NRF_EVT_FLASH_OP_ERROR
    beq     .Lwfd_err
    bl      _sd_handle_soc_evt
    b       1b
2:  bl      hal_millis
    subs    r0, r0, r4
    movw    r1, #2000
    cmp     r0, r1
    blo     1b
.Lwfd_err:
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4, pc}
.Lwfd_ok:
    movs    r0, #1
    add     sp, sp, #8
    pop     {r4, pc}

/* u32 sd_flash_erase_sync(u32 page_addr) -> 1=ok, 0=err */
    .global sd_flash_erase_sync
    .type sd_flash_erase_sync, %function
    .thumb_func
sd_flash_erase_sync:
    push    {r4-r5, lr}
    lsrs    r4, r0, #12             /* page number = addr / 4096 */
    movs    r5, #8                  /* up to 8 attempts if radio busy */
1:  mov     r0, r4
    svc     #SVC_SD_FLASH_ERASE
    cmp     r0, #0
    bne     2f
    bl      _sd_wait_flash_done
    cmp     r0, #0
    bne     3f
2:  movs    r0, #20
    bl      hal_delay_ms
    bl      _sd_poll_soc
    subs    r5, r5, #1
    bne     1b
    movs    r0, #0
    pop     {r4-r5, pc}
3:  movs    r0, #1
    pop     {r4-r5, pc}
    .size sd_flash_erase_sync, . - sd_flash_erase_sync

/* u32 sd_flash_write_sync(u32 addr, const u8 *src, u32 word_cnt) -> 1=ok, 0=err */
    .global sd_flash_write_sync
    .type sd_flash_write_sync, %function
    .thumb_func
sd_flash_write_sync:
    push    {r4-r8, lr}
    mov     r4, r0                  /* dst */
    mov     r5, r1                  /* src */
    mov     r6, r2                  /* rem_words */
.Lfws_chunk:
    cmp     r6, #0
    beq     .Lfws_ok
    /* Cap chunk to remainder of 4KB page (max 1024 words) */
    ubfx    r0, r4, #2, #10         /* word offset in page */
    movw    r7, #1024
    subs    r7, r7, r0
    cmp     r7, r6
    it      hi
    movhi   r7, r6                  /* chunk_words */

    movs    r8, #8
1:  mov     r0, r4
    mov     r1, r5
    mov     r2, r7
    svc     #SVC_SD_FLASH_WRITE
    cmp     r0, #0
    bne     2f
    bl      _sd_wait_flash_done
    cmp     r0, #0
    bne     3f
2:  movs    r0, #20
    bl      hal_delay_ms
    bl      _sd_poll_soc
    subs    r8, r8, #1
    bne     1b
    movs    r0, #0
    pop     {r4-r8, pc}
3:  add     r4, r4, r7, lsl #2
    add     r5, r5, r7, lsl #2
    subs    r6, r6, r7
    b       .Lfws_chunk
.Lfws_ok:
    movs    r0, #1
    pop     {r4-r8, pc}
    .size sd_flash_write_sync, . - sd_flash_write_sync

    .ltorg

/* ============================================================================
 * Internal Byte & Crypto Helpers for BLE S140 Stack
 * ============================================================================ */

/* _sd_memcpy(dst=r0, src=r1, len=r2) */
    .type _sd_memcpy, %function
    .thumb_func
_sd_memcpy:
    cmp     r2, #0
    beq     2f
1:  ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b
2:  bx      lr

/* _sd_memzero(dst=r0, len=r1) */
    .type _sd_memzero, %function
    .thumb_func
_sd_memzero:
    movs    r2, #0
    cmp     r1, #0
    beq     2f
1:  strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     1b
2:  bx      lr

/* _sd_rev_copy(dst=r0, src=r1, len=r2) — reverses byte order */
    .type _sd_rev_copy, %function
    .thumb_func
_sd_rev_copy:
    cmp     r2, #0
    beq     2f
    adds    r1, r1, r2
1:  ldrb    r3, [r1, #-1]!
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b
2:  bx      lr

/* _sd_cfg_set(id=r0, bytes_ptr=r1, len=r2) -> r0 (NRF_SUCCESS=0) */
    .type _sd_cfg_set, %function
    .thumb_func
_sd_cfg_set:
    push    {r4-r6, lr}
    sub     sp, sp, #20
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r0, sp
    movs    r1, #16
    bl      _sd_memzero
    mov     r0, sp
    mov     r1, r5
    mov     r2, r6
    bl      _sd_memcpy
    mov     r0, r4
    mov     r1, sp
    ldr     r2, =SD_APP_RAM_BASE
    svc     #SVC_SD_BLE_CFG_SET
    add     sp, sp, #20
    pop     {r4-r6, pc}

/* _sd_add_nus_char(svc_h=r0, vs_kind=r1, uuid16=r2, props=r3, [sp+0]=md_ptr, [sp+4]=cccd_ptr) -> val_handle or 0 */
    .type _sd_add_nus_char, %function
    .thumb_func
_sd_add_nus_char:
    push    {r4-r7, lr}             /* 20B */
    /* Stack (68B -> 20+68 = 88B, 8B aligned):
     *   [sp+0..3]    Uuid (4B)
     *   [sp+4..11]   CharHandles (8B)
     *   [sp+12..31]  Attr (20B)
     *   [sp+32..59]  CharMd (28B)
     *   [sp+88]      md_ptr
     *   [sp+92]      cccd_ptr */
    sub     sp, sp, #68
    mov     r4, r0                  /* svc_h */
    mov     r5, r1                  /* vs_kind */
    mov     r6, r2                  /* uuid16 */
    mov     r7, r3                  /* props */

    mov     r0, sp
    movs    r1, #60
    bl      _sd_memzero

    /* Uuid @ sp+0 */
    strh    r6, [sp, #0]
    strb    r5, [sp, #2]

    /* CharMd @ sp+32 (28B) */
    strb    r7, [sp, #32]           /* props */
    ldr     r0, [sp, #92]           /* cccd_ptr */
    str     r0, [sp, #(32 + 20)]    /* cccd_md */

    /* Attr @ sp+12 (20B) */
    mov     r0, sp
    str     r0, [sp, #(12 + 0)]     /* uuid = &Uuid */
    ldr     r0, [sp, #88]           /* md_ptr */
    str     r0, [sp, #(12 + 4)]     /* md */
    movs    r0, #1
    strh    r0, [sp, #(12 + 8)]     /* init_len = 1 */
    movs    r0, #BLE_MAX_PAYLOAD
    strh    r0, [sp, #(12 + 12)]    /* max_len = 244 */

    mov     r0, r4
    add     r1, sp, #32             /* &CharMd */
    add     r2, sp, #12             /* &Attr */
    add     r3, sp, #4              /* &CharHandles */
    svc     #SVC_SD_GATTS_CHAR_ADD
    cmp     r0, #0
    ite     eq
    ldrheq  r0, [sp, #4]            /* handles.value_handle */
    movne   r0, #0
    add     sp, sp, #68
    pop     {r4-r7, pc}

/* _sd_gen_lesc_keypair() -> 1=ok, 0=err */
    .type _sd_gen_lesc_keypair, %function
    .thumb_func
_sd_gen_lesc_keypair:
    push    {r4, lr}
    sub     sp, sp, #64             /* pub64_be */
    movs    r4, #4
1:  ldr     r0, =ble_priv_be
    movs    r1, #32
    bl      hal_rng_fill
    ldr     r0, =ble_priv_be
    mov     r1, sp
    bl      mc_p256_pubkey
    cmp     r0, #1
    beq     2f
    subs    r4, r4, #1
    bne     1b
    movs    r0, #0
    add     sp, sp, #64
    pop     {r4, pc}
2:  /* Reverse X_be -> X_le and Y_be -> Y_le into sh_own_pk[64] */
    ldr     r0, =sh_own_pk
    mov     r1, sp
    movs    r2, #32
    bl      _sd_rev_copy
    ldr     r0, =(sh_own_pk + 32)
    add     r1, sp, #32
    movs    r2, #32
    bl      _sd_rev_copy
    movs    r0, #1
    add     sp, sp, #64
    pop     {r4, pc}

/* _sd_start_advertising() -> r0 (0 = NRF_SUCCESS) */
    .type _sd_start_advertising, %function
    .thumb_func
_sd_start_advertising:
    push    {r4, lr}
    /* Stack (40B, 8B aligned):
     *   [sp+0..15]  AdvData (16B)
     *   [sp+16..39] AdvParams (24B) */
    sub     sp, sp, #40
    mov     r0, sp
    movs    r1, #40
    bl      _sd_memzero

    /* AdvData @ sp+0 */
    ldr     r0, =sh_adv_buf
    str     r0, [sp, #0]
    movs    r0, #21
    strh    r0, [sp, #4]
    ldr     r0, =sh_scan_buf
    str     r0, [sp, #8]
    ldr     r0, =ble_scan_len
    ldrb    r0, [r0]
    strh    r0, [sp, #12]

    /* AdvParams @ sp+16 */
    movs    r0, #0x01               /* connectable scannable undirected */
    strb    r0, [sp, #16]
    movs    r0, #160                /* 100 ms (0.625 ms units) */
    str     r0, [sp, #(16 + 8)]
    movs    r0, #1                  /* 1M PHY */
    strb    r0, [sp, #(16 + 21)]
    strb    r0, [sp, #(16 + 22)]

    ldr     r0, =ble_adv_handle
    mov     r1, sp
    add     r2, sp, #16
    svc     #SVC_SD_GAP_ADV_CONFIGURE
    cmp     r0, #0
    bne     1f

    ldr     r0, =ble_adv_handle
    ldrb    r1, [r0]
    movs    r0, #1                  /* BLE_GAP_TX_POWER_ROLE_ADV */
    movs    r2, #8                  /* +8 dBm */
    svc     #SVC_SD_GAP_TX_POWER_SET

    ldr     r0, =ble_adv_handle
    ldrb    r0, [r0]
    movs    r1, #BLE_CONN_TAG
    svc     #SVC_SD_GAP_ADV_START
1:  add     sp, sp, #40
    pop     {r4, pc}

/* Build UTF-8-safe truncated name "<pfx><node_name>" (<=29B) into sh_scan_buf+2,
 * set GAP device name & sh_scan_buf header -> returns name_len in r0 */
    .type _sd_build_and_set_name, %function
    .thumb_func
_sd_build_and_set_name:
    /* r0 = node_name (cstr), r1 = is_ota (0="MeshCore-", 1="MeshCore-OTA-") */
    push    {r4-r7, lr}
    sub     sp, sp, #8
    mov     r4, r0                  /* node_name */
    cmp     r1, #0
    ite     ne
    ldrne   r5, =.Ls_ota_pfx
    ldreq   r5, =.Ls_mc_pfx

    ldr     r6, =(sh_scan_buf + 2)
    movs    r7, #0                  /* len */
1:  ldrb    r0, [r5], #1
    cbz     r0, 2f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    b       1b
2:  cmp     r4, #0
    beq     6f
3:  cmp     r7, #29
    bhs     4f
    ldrb    r0, [r4], #1
    cbz     r0, 6f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    b       3b
4:  /* Truncated at 29B: if next byte [r4] is UTF-8 continuation (10xxxxxx), back up to lead byte */
    ldrb    r0, [r4, #0]
    and     r0, r0, #0xC0
    cmp     r0, #0x80
    bne     6f
5:  cmp     r7, #9
    bls     6f
    subs    r7, r7, #1
    ldrb    r0, [r6, r7]
    and     r0, r0, #0xC0
    cmp     r0, #0x80
    beq     5b

6:  /* Populate sh_scan_buf[0..2] */
    ldr     r0, =sh_scan_buf
    adds    r1, r7, #1
    strb    r1, [r0, #0]
    movs    r1, #0x09               /* AD_TYPE_COMPLETE_LOCAL_NAME */
    strb    r1, [r0, #1]
    adds    r1, r7, #2
    ldr     r0, =ble_scan_len
    strb    r1, [r0]

    /* SD_BLE_GAP_DEVICE_NAME_SET(&sec_none, sh_scan_buf+2, name_len) */
    movs    r0, #0
    str     r0, [sp, #0]
    mov     r0, sp
    mov     r1, r6
    mov     r2, r7
    svc     #SVC_SD_GAP_DEV_NAME_SET

    mov     r0, r7
    add     sp, sp, #8
    pop     {r4-r7, pc}

    .ltorg

/* ============================================================================
 * Bond Matching & IRK RPA Resolution (50-byte MCRS CompBlob::Bonds format)
 *   Bond[50]: +0 addr[7], +7 irk[16], +23 enc_info[17], +40 ediv(u16), +42 rand[8]
 * ============================================================================ */

/* _sd_bond_match_peer(bond_ptr=r0, addr7=r1) -> 1=match, 0=no */
    .type _sd_bond_match_peer, %function
    .thumb_func
_sd_bond_match_peer:
    push    {r4-r7, lr}
    /* Stack (212B -> 20+212 = 232B, 8B aligned):
     *   [sp+0..175]   aes_rk[176]
     *   [sp+176..191] key_be[16]
     *   [sp+192..207] block[16] (encrypted in-place by mc_aes128_encrypt_block!) */
    sub     sp, sp, #212
    mov     r4, r0                  /* bond */
    mov     r5, r1                  /* addr7 */

    /* 1. Direct identity address match: (a[0]>>1)==(b[0]>>1) && a[1..7]==b[1..7] */
    ldrb    r0, [r5, #0]
    ldrb    r1, [r4, #0]
    lsrs    r2, r0, #1
    lsrs    r3, r1, #1
    cmp     r2, r3
    bne     .Lbmp_chk_rpa
    movs    r3, #1
1:  ldrb    r6, [r5, r3]
    ldrb    r7, [r4, r3]
    cmp     r6, r7
    bne     .Lbmp_chk_rpa
    adds    r3, r3, #1
    cmp     r3, #7
    blo     1b
    b       .Lbmp_yes

.Lbmp_chk_rpa:
    /* 2. Resolvable Private Address: kind == 2 && bond->irk != [0; 16] */
    cmp     r2, #2
    bne     .Lbmp_no
    movs    r0, #0
    movs    r3, #7
2:  ldrb    r1, [r4, r3]
    orrs    r0, r0, r1
    adds    r3, r3, #1
    cmp     r3, #23
    blo     2b
    cmp     r0, #0
    beq     .Lbmp_no

    /* ah(IRK, prand) per ble.rs:381-388:
     *   key_be = reverse(bond->irk[0..16])
     *   block  = [0*13, addr[6], addr[5], addr[4]]
     *   out    = AES128_ECB(key_be, block)
     *   match if [out[15], out[14], out[13]] == [addr[1], addr[2], addr[3]] */
    add     r0, sp, #176
    adds    r1, r4, #7
    movs    r2, #16
    bl      _sd_rev_copy

    add     r0, sp, #192
    movs    r1, #16
    bl      _sd_memzero
    ldrb    r0, [r5, #6]; strb r0, [sp, #(192 + 13)]
    ldrb    r0, [r5, #5]; strb r0, [sp, #(192 + 14)]
    ldrb    r0, [r5, #4]; strb r0, [sp, #(192 + 15)]

    add     r0, sp, #176
    mov     r1, sp
    bl      mc_aes128_expand_key
    mov     r0, sp
    add     r1, sp, #192
    bl      mc_aes128_encrypt_block

    ldrb    r0, [sp, #(192 + 15)]; ldrb r1, [r5, #1]; cmp r0, r1; bne .Lbmp_no
    ldrb    r0, [sp, #(192 + 14)]; ldrb r1, [r5, #2]; cmp r0, r1; bne .Lbmp_no
    ldrb    r0, [sp, #(192 + 13)]; ldrb r1, [r5, #3]; cmp r0, r1; bne .Lbmp_no

.Lbmp_yes:
    movs    r0, #1
    add     sp, sp, #212
    pop     {r4-r7, pc}
.Lbmp_no:
    movs    r0, #0
    add     sp, sp, #212
    pop     {r4-r7, pc}

/* ============================================================================
 * Public BLE API: Start, Stop, Set PIN, Update Name, Poll, Send/Recv Frames
 * ============================================================================ */

/* void sd_ble_set_pin(u32 pin) — 0 = random screen passkey; 1..999999 = fixed PIN */
    .global sd_ble_set_pin
    .type sd_ble_set_pin, %function
    .thumb_func
sd_ble_set_pin:
    push    {r4-r5, lr}
    sub     sp, sp, #16
    ldr     r1, =ble_fixed_pin
    str     r0, [r1]
    ldr     r1, =sd_ble_running
    ldr     r1, [r1]
    cmp     r1, #0
    beq     3f
    cmp     r0, #0
    beq     2f

    /* Format 6 ASCII digits into sh_passkey[0..5] */
    ldr     r1, =1000000
    udiv    r2, r0, r1
    mls     r0, r2, r1, r0
    ldr     r4, =sh_passkey
    movs    r5, #6
    movs    r1, #10
1:  subs    r5, r5, #1
    udiv    r2, r0, r1
    mls     r3, r2, r1, r0
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    mov     r0, r2
    cmp     r5, #0
    bne     1b

    str     r4, [sp, #0]
    movs    r0, #0
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    movs    r0, #0x22               /* BLE_GAP_OPT_PASSKEY */
    mov     r1, sp
    svc     #SVC_SD_BLE_OPT_SET
    b       3f
2:  /* Clear static passkey option (NULL ptr -> SoftDevice generates random PIN per pairing) */
    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    movs    r0, #0x22
    mov     r1, sp
    svc     #SVC_SD_BLE_OPT_SET
3:  add     sp, sp, #16
    pop     {r4-r5, pc}
    .size sd_ble_set_pin, . - sd_ble_set_pin

/* void sd_ble_update_name(const char *node_name, u32 is_ota) */
    .global sd_ble_update_name
    .type sd_ble_update_name, %function
    .thumb_func
sd_ble_update_name:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r2, =sd_ble_running
    ldr     r2, [r2]
    cmp     r2, #0
    beq     2f
    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    movw    r1, #BLE_NO_CONN
    cmp     r0, r1
    bne     1f
    ldr     r0, =ble_adv_handle
    ldrb    r0, [r0]
    svc     #SVC_SD_GAP_ADV_STOP
1:  mov     r0, r4
    mov     r1, r5
    bl      _sd_build_and_set_name
    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    movw    r1, #BLE_NO_CONN
    cmp     r0, r1
    bne     2f
    bl      _sd_start_advertising
2:  pop     {r4-r5, pc}
    .size sd_ble_update_name, . - sd_ble_update_name

/* u32 sd_ble_start(const char *node_name=r0, u32 pin=r1, const u8 *bonds=r2, u32 bonds_len=r3, [sp+0]=is_ota)
 * Returns 1 if BLE started and advertising, 0 if SoftDevice absent/skipped. */
    .global sd_ble_start
    .type sd_ble_start, %function
    .thumb_func
sd_ble_start:
    push    {r4-r9, lr}             /* 28B */
    sub     sp, sp, #36             /* +36 = 64B (8B aligned); is_ota at [sp, #64] */
    mov     r4, r0                  /* node_name */
    mov     r5, r1                  /* pin */
    mov     r6, r2                  /* bonds_in */
    mov     r7, r3                  /* bonds_len */
    ldr     r8, [sp, #64]           /* is_ota */

    /* Skip T-Echo (RAM starts at 0x20000008 without 16KB SoftDevice reservation) */
    ldr     r0, =board_config
    ldrb    r9, [r0, #BCFG_BOARD_ID]
    cmp     r9, #BOARD_TECHO
    beq     .Lsbs_fail

    bl      sd_present
    cmp     r0, #0
    beq     .Lsbs_fail

    /* If already running, just update PIN & name and succeed */
    ldr     r0, =sd_ble_running
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lsbs_fresh
    mov     r0, r5
    bl      sd_ble_set_pin
    mov     r0, r4
    mov     r1, r8
    bl      _sd_build_and_set_name
    movs    r0, #1
    b       .Lsbs_ret

.Lsbs_fresh:
    /* Reset queues & connection state */
    movs    r0, #0
    ldr     r1, =ble_rxq_head;       str r0, [r1]
    ldr     r1, =ble_rxq_tail;       str r0, [r1]
    ldr     r1, =ble_rxq_count;      str r0, [r1]
    ldr     r1, =ble_txq_head;       str r0, [r1]
    ldr     r1, =ble_txq_tail;       str r0, [r1]
    ldr     r1, =ble_txq_count;      str r0, [r1]
    ldr     r1, =g_ble_connected;    str r0, [r1]
    ldr     r1, =g_ui_ble_pin;       str r0, [r1]
    ldr     r1, =g_ui_ble_pin_active;str r0, [r1]
    ldr     r1, =g_sd_bonds_dirty;   str r0, [r1]
    ldr     r1, =ble_authenticated;  strb r0, [r1]
    ldr     r1, =ble_pairing_started;strb r0, [r1]
    movw    r0, #BLE_NO_CONN
    ldr     r1, =ble_conn_handle;    strh r0, [r1]
    movs    r0, #0xFF
    ldr     r1, =ble_adv_handle;     strb r0, [r1]

    /* Load initial 50-byte bonds (up to 4) */
    movs    r0, #0
    cmp     r6, #0
    beq     1f
    movs    r1, #BLE_BOND_LEN
    udiv    r0, r7, r1
    cmp     r0, #BLE_MAX_BONDS
    it      hi
    movhi   r0, #BLE_MAX_BONDS
1:  ldr     r1, =g_sd_bond_cnt
    str     r0, [r1]
    cmp     r0, #0
    beq     2f
    movs    r2, #BLE_BOND_LEN
    mul     r2, r0, r2
    ldr     r0, =g_sd_bonds
    mov     r1, r6
    bl      _sd_memcpy
2:
    /* 1. Enable SoftDevice if not yet enabled */
    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lsbs_sd_up

    /* Mask all SoftDevice-owned IRQs in NVIC_ICER0 and clear POWER VBUS INTEN */
    ldr     r1, =NVIC_ICER0
    ldr     r0, =0x0200F903
    str     r0, [r1]
    ldr     r1, =NRF_POWER_BASE
    mov     r0, #0x0380
    str     r0, [r1, #PWR_INTENCLR]

    /* Route interrupts through MBR (0x0) -> SoftDevice -> 0x00026000 */
    ldr     r1, =SCB_VTOR
    movs    r0, #0
    str     r0, [r1]
    dsb
    isb
    ldr     r0, =SD_APP_VECTORS
    svc     #SVC_SD_VTOR_SET

    /* LFCLK config from board_config[38]: XTAL [1,0,0,0] or RC [0,16,2,1] */
    ldr     r0, =board_config
    ldrb    r0, [r0, #BCFG_LFCLK_SRC]
    cmp     r0, #1
    bne     3f
    movs    r0, #1; strb r0, [sp, #16]
    movs    r0, #0; strb r0, [sp, #17]; strb r0, [sp, #18]; strb r0, [sp, #19]
    b       4f
3:  movs    r0, #0;  strb r0, [sp, #16]
    movs    r0, #16; strb r0, [sp, #17]
    movs    r0, #2;  strb r0, [sp, #18]
    movs    r0, #1;  strb r0, [sp, #19]
4:  add     r0, sp, #16
    ldr     r1, =_sd_fault_handler
    svc     #SVC_SD_ENABLE
    cmp     r0, #0
    bne     .Lsbs_restore_vtor

    ldr     r1, =sd_enabled_flag
    movs    r0, #1
    str     r0, [r1]

    /* Enable SoftDevice USB VBUS events & keep 32 MHz HFCLK alive if USB plugged in! */
    movs    r0, #1; svc #SVC_SD_USBDETECTED_EN
    movs    r0, #1; svc #SVC_SD_USBREMOVED_EN
    movs    r0, #1; svc #SVC_SD_USBPWRRDY_EN
    bl      sd_usbregstatus_get
    tst     r0, #1
    beq     5f
    bl      sd_ensure_usb_hfclk
5:
    /* Enable SWI2_EGU2 (IRQ 22) at priority P6 (0xC0) */
    ldr     r1, =NVIC_IPR_SWI2
    movs    r0, #0xC0
    strb    r0, [r1]
    mov     r0, #SWI2_IRQ_BIT
    ldr     r1, =NVIC_ICPR0; str r0, [r1]
    ldr     r1, =NVIC_ISER0; str r0, [r1]

.Lsbs_sd_up:
    /* 2. Configure & enable BLE stack (RAM base = 0x20004000) */
    movs    r0, #0x20; ldr r1, =.Lcfg_gap;    movs r2, #6; bl _sd_cfg_set
    movs    r0, #0x23; ldr r1, =.Lcfg_gatt;   movs r2, #4; bl _sd_cfg_set
    movs    r0, #0x22; ldr r1, =.Lcfg_gatts;  movs r2, #3; bl _sd_cfg_set
    movs    r0, #0x40; ldr r1, =.Lcfg_roles;  movs r2, #5; bl _sd_cfg_set
    movs    r0, #0x01; ldr r1, =.Lcfg_vsuuid; movs r2, #1; bl _sd_cfg_set

    ldr     r0, =SD_APP_RAM_BASE
    str     r0, [sp, #16]
    add     r0, sp, #16
    svc     #SVC_SD_BLE_ENABLE
    cmp     r0, #0
    bne     .Lsbs_fail_sd

    /* 3. Register Nordic UART Service (0x0001), RX (0x0002), TX (0x0003) */
    movs    r0, #0
    str     r0, [sp, #16]           /* sp+16: vs_kind (u8) */
    str     r0, [sp, #20]           /* sp+20: svc_handle (u16) */
    ldr     r0, =.Lnus_base_uuid
    add     r1, sp, #16
    svc     #SVC_SD_BLE_UUID_VS_ADD
    cmp     r0, #0
    bne     .Lsbs_fail_sd

    ldrb    r9, [sp, #16]           /* r9 = vs_kind */
    movs    r0, #1
    strh    r0, [sp, #24]           /* Uuid.uuid = 0x0001 */
    strb    r9, [sp, #26]           /* Uuid.kind = vs_kind */
    movs    r0, #1                  /* BLE_GATTS_SRVC_TYPE_PRIMARY */
    add     r1, sp, #24
    add     r2, sp, #20
    svc     #SVC_SD_GATTS_SERVICE_ADD
    cmp     r0, #0
    bne     .Lsbs_fail_sd

    /* RX AttrMd @ sp+24: read=0x00, write=0x31 (SEC_AUTH), flags=0x13 (vlen|stack|wr_auth) */
    movs    r0, #0x00; strb r0, [sp, #24]
    movs    r0, #0x31; strb r0, [sp, #25]
    movs    r0, #0x13; strb r0, [sp, #26]
    add     r0, sp, #24; str r0, [sp, #0]
    movs    r0, #0;      str r0, [sp, #4]
    ldrh    r0, [sp, #20]
    mov     r1, r9
    movs    r2, #0x0002             /* NUS_RX */
    movs    r3, #0x0C               /* Write | WriteNoRsp */
    bl      _sd_add_nus_char
    cmp     r0, #0
    beq     .Lsbs_fail_sd
    ldr     r1, =ble_rx_handle
    strh    r0, [r1]

    /* TX AttrMd @ sp+24: read=0x31, write=0x00, flags=0x03; CCCD @ sp+28: [0x11, 0x31, 0x02] */
    movs    r0, #0x31; strb r0, [sp, #24]
    movs    r0, #0x00; strb r0, [sp, #25]
    movs    r0, #0x03; strb r0, [sp, #26]
    movs    r0, #0x11; strb r0, [sp, #28]
    movs    r0, #0x31; strb r0, [sp, #29]
    movs    r0, #0x02; strb r0, [sp, #30]
    add     r0, sp, #24; str r0, [sp, #0]
    add     r0, sp, #28; str r0, [sp, #4]
    ldrh    r0, [sp, #20]
    mov     r1, r9
    movs    r2, #0x0003             /* NUS_TX */
    movs    r3, #0x12               /* Read | Notify */
    bl      _sd_add_nus_char
    cmp     r0, #0
    beq     .Lsbs_fail_sd
    ldr     r1, =ble_tx_handle
    strh    r0, [r1]

    /* 4. Mark running, set GAP Device Name, Passkey, and generate LESC P-256 keypair */
    ldr     r1, =sd_ble_running
    movs    r0, #1
    str     r0, [r1]

    mov     r0, r4
    mov     r1, r8
    bl      _sd_build_and_set_name

    cmp     r5, #0
    beq     6f
    mov     r0, r5
    bl      sd_ble_set_pin
6:
    bl      _sd_gen_lesc_keypair
    cmp     r0, #0
    beq     .Lsbs_fail_sd

    /* 5. Build 21-byte Advertising Data: Flags(0x06) + Complete 128b UUID(NUS 0x0001) */
    ldr     r4, =sh_adv_buf
    movs    r0, #2;    strb r0, [r4, #0]
    movs    r0, #0x01; strb r0, [r4, #1]
    movs    r0, #0x06; strb r0, [r4, #2]
    movs    r0, #17;   strb r0, [r4, #3]
    movs    r0, #0x07; strb r0, [r4, #4]
    adds    r0, r4, #5
    ldr     r1, =.Lnus_base_uuid
    movs    r2, #16
    bl      _sd_memcpy
    movs    r0, #0x01; strb r0, [r4, #(5 + 12)]
    movs    r0, #0x00; strb r0, [r4, #(5 + 13)]

    bl      _sd_start_advertising
    cmp     r0, #0
    bne     .Lsbs_fail_sd

    movs    r0, #1
    b       .Lsbs_ret

.Lsbs_restore_vtor:
    ldr     r1, =SCB_VTOR
    ldr     r0, =SD_APP_VECTORS
    str     r0, [r1]
    dsb
    isb
    b       .Lsbs_fail

.Lsbs_fail_sd:
    bl      sd_disable_if_enabled
.Lsbs_fail:
    movs    r0, #0
.Lsbs_ret:
    add     sp, sp, #36
    pop     {r4-r9, pc}
    .size sd_ble_start, . - sd_ble_start

/* Legacy 0-arg hook (starts OTA window with random PIN if called directly) */
    .global sd_ble_init_hook
    .type sd_ble_init_hook, %function
    .thumb_func
sd_ble_init_hook:
    push    {lr}
    sub     sp, sp, #8
    movs    r0, #1
    str     r0, [sp, #0]
    movs    r0, #0
    ldr     r1, =123456
    movs    r2, #0
    movs    r3, #0
    bl      sd_ble_start
    add     sp, sp, #8
    pop     {pc}
    .size sd_ble_init_hook, . - sd_ble_init_hook

/* void sd_ble_stop() — disconnects active link and stops SoftDevice */
    .global sd_ble_stop
    .type sd_ble_stop, %function
    .thumb_func
sd_ble_stop:
    push    {lr}
    ldr     r0, =sd_ble_running
    ldr     r0, [r0]
    cmp     r0, #0
    beq     2f
    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    movw    r1, #BLE_NO_CONN
    cmp     r0, r1
    beq     1f
    movs    r1, #0x13               /* REMOTE_USER_TERMINATED_CONNECTION */
    svc     #SVC_SD_GAP_DISCONNECT
    movs    r0, #150
    bl      hal_delay_ms
1:  bl      sd_disable_if_enabled
2:  pop     {pc}
    .size sd_ble_stop, . - sd_ble_stop

    .ltorg

/* ============================================================================
 * RX / TX Frame Queues & BLE Event Loop (sd_ble_poll)
 * ============================================================================ */

/* Internal: enqueue incoming NUS RX frame (ptr=r0, len=r1) */
    .type _ble_rxq_push, %function
    .thumb_func
_ble_rxq_push:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     2f
    cmp     r1, #BLE_MAX_PAYLOAD
    it      hi
    movhi   r1, #BLE_MAX_PAYLOAD
    ldr     r4, =ble_rxq_count
    ldr     r2, [r4]
    cmp     r2, #BLE_RXQ_SLOTS
    bhs     2f

    /* Request fast connection interval (7.5..15 ms) when OTA BEGIN (0xF0) arrives */
    ldrb    r3, [r0, #0]
    cmp     r3, #REQ_TYPE_OTA_BEGIN
    bne     1f
    mov     r5, r0
    mov     r6, r1
    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    ldr     r1, =.Lupload_conn_params
    svc     #SVC_SD_GAP_CONN_PARAM_UPD
    mov     r0, r5
    mov     r1, r6
1:
    ldr     r5, =ble_rxq_head
    ldr     r3, [r5]
    movs    r6, #BLE_RXQ_STRIDE
    ldr     r12, =ble_rxq_buf
    mla     r6, r3, r6, r12
    strh    r1, [r6, #0]
    adds    r3, r3, #1
    and     r3, r3, #(BLE_RXQ_SLOTS - 1)
    str     r3, [r5]
    ldr     r2, [r4]
    adds    r2, r2, #1
    str     r2, [r4]

    mov     r2, r1
    mov     r1, r0
    adds    r0, r6, #4
    bl      _sd_memcpy
2:  pop     {r4-r6, pc}

/* u32 sd_ble_recv_frame(u8 *out_buf=r0, u32 max_len=r1) -> u32 len (0 if empty) */
    .global sd_ble_recv_frame
    .type sd_ble_recv_frame, %function
    .thumb_func
sd_ble_recv_frame:
    push    {r4-r6, lr}
    ldr     r4, =ble_rxq_count
    ldr     r2, [r4]
    cmp     r2, #0
    beq     2f
    ldr     r5, =ble_rxq_tail
    ldr     r3, [r5]
    movs    r6, #BLE_RXQ_STRIDE
    ldr     r12, =ble_rxq_buf
    mla     r6, r3, r6, r12
    ldrh    r2, [r6, #0]
    cmp     r2, r1
    it      hi
    movhi   r2, r1
    mov     r12, r2
    adds    r1, r6, #4
    bl      _sd_memcpy

    ldr     r3, [r5]
    adds    r3, r3, #1
    and     r3, r3, #(BLE_RXQ_SLOTS - 1)
    str     r3, [r5]
    ldr     r2, [r4]
    subs    r2, r2, #1
    str     r2, [r4]
    mov     r0, r12
    pop     {r4-r6, pc}
2:  movs    r0, #0
    pop     {r4-r6, pc}
    .size sd_ble_recv_frame, . - sd_ble_recv_frame

/* Internal: drain queued TX notifications via SD_BLE_GATTS_HVX */
    .type _ble_txq_drain, %function
    .thumb_func
_ble_txq_drain:
    push    {r4-r7, lr}
    sub     sp, sp, #24             /* HvxParams (16B) @ sp+0, u16 hvx_len @ sp+16 */
    ldr     r0, =g_ble_connected
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lbtd_done

    ldr     r4, =ble_txq_count
    ldr     r5, =ble_txq_tail
.Lbtd_loop:
    ldr     r0, [r4]
    cmp     r0, #0
    beq     .Lbtd_done

    ldr     r6, [r5]
    movs    r7, #BLE_TXQ_STRIDE
    ldr     r1, =ble_txq_buf
    mla     r7, r6, r7, r1          /* slot ptr */
    ldrh    r0, [r7, #0]
    strh    r0, [sp, #16]           /* hvx_len */

    /* Build HvxParams (16B) @ sp+0 */
    ldr     r0, =ble_tx_handle
    ldrh    r0, [r0]
    strh    r0, [sp, #0]            /* handle */
    movs    r0, #1                  /* BLE_GATT_HVX_NOTIFICATION */
    strb    r0, [sp, #2]
    movs    r0, #0
    strb    r0, [sp, #3]
    strh    r0, [sp, #4]            /* offset = 0 */
    strh    r0, [sp, #6]
    add     r0, sp, #16
    str     r0, [sp, #8]            /* p_len = &hvx_len */
    adds    r0, r7, #4
    str     r0, [sp, #12]           /* p_data = slot + 4 */

    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    mov     r1, sp
    svc     #SVC_SD_GATTS_HVX
    cmp     r0, #19                 /* NRF_ERROR_RESOURCES -> SoftDevice queue full, wait */
    beq     .Lbtd_done
    cmp     r0, #17                 /* NRF_ERROR_BUSY -> wait */
    beq     .Lbtd_done
    movw    r1, #0x3401             /* BLE_ERROR_GATTS_SYS_ATTR_MISSING -> init sys_attr & retry */
    cmp     r0, r1
    bne     .Lbtd_adv
    ldr     r0, =ble_conn_handle
    ldrh    r0, [r0]
    movs    r1, #0
    movs    r2, #0
    movs    r3, #0
    svc     #SVC_SD_GATTS_SYS_ATTR_SET
    b       .Lbtd_loop
.Lbtd_adv:

    /* Sent (or dropped if peer hasn't subscribed CCCD yet): advance tail */
    adds    r6, r6, #1
    and     r6, r6, #(BLE_TXQ_SLOTS - 1)
    str     r6, [r5]
    ldr     r0, [r4]
    subs    r0, r0, #1
    str     r0, [r4]
    b       .Lbtd_loop

.Lbtd_done:
    add     sp, sp, #24
    pop     {r4-r7, pc}

/* u32 sd_ble_send_frame(const u8 *buf=r0, u32 len=r1) -> 1=queued, 0=dropped */
    .global sd_ble_send_frame
    .type sd_ble_send_frame, %function
    .thumb_func
sd_ble_send_frame:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     2f
    cmp     r1, #BLE_MAX_PAYLOAD
    bhi     2f
    ldr     r2, =g_ble_connected
    ldr     r2, [r2]
    cmp     r2, #0
    beq     2f

    ldr     r4, =ble_txq_count
    ldr     r2, [r4]
    cmp     r2, #BLE_TXQ_SLOTS
    bhs     2f

    ldr     r5, =ble_txq_head
    ldr     r3, [r5]
    movs    r6, #BLE_TXQ_STRIDE
    ldr     r12, =ble_txq_buf
    mla     r6, r3, r6, r12
    strh    r1, [r6, #0]
    adds    r3, r3, #1
    and     r3, r3, #(BLE_TXQ_SLOTS - 1)
    str     r3, [r5]
    adds    r2, r2, #1
    str     r2, [r4]

    mov     r2, r1
    mov     r1, r0
    adds    r0, r6, #4
    bl      _sd_memcpy

    bl      _ble_txq_drain
    movs    r0, #1
    pop     {r4-r6, pc}
2:  movs    r0, #0
    pop     {r4-r6, pc}
    .size sd_ble_send_frame, . - sd_ble_send_frame

/* u32 sd_ble_tx_has_room() -> 1 if TX queue has room (or BLE disconnected), 0 if full */
    .global sd_ble_tx_has_room
    .type sd_ble_tx_has_room, %function
    .thumb_func
sd_ble_tx_has_room:
    ldr     r0, =g_ble_connected
    ldr     r0, [r0]
    cmp     r0, #0
    beq     1f
    ldr     r0, =ble_txq_count
    ldr     r0, [r0]
    cmp     r0, #BLE_TXQ_SLOTS
    bhs     2f
1:  movs    r0, #1
    bx      lr
2:  movs    r0, #0
    bx      lr
    .size sd_ble_tx_has_room, . - sd_ble_tx_has_room

/* u32 sd_ble_is_connected() -> 0 or 1 */
    .global sd_ble_is_connected
    .type sd_ble_is_connected, %function
    .thumb_func
sd_ble_is_connected:
    ldr     r0, =g_ble_connected
    ldr     r0, [r0]
    bx      lr
    .size sd_ble_is_connected, . - sd_ble_is_connected

/* u32 sd_ble_take_bonds_dirty(const u8 **out_ptr=r0) -> byte_len (0 if clean) */
    .global sd_ble_take_bonds_dirty
    .type sd_ble_take_bonds_dirty, %function
    .thumb_func
sd_ble_take_bonds_dirty:
    ldr     r1, =g_sd_bonds_dirty
    ldr     r2, [r1]
    cmp     r2, #0
    beq     1f
    movs    r2, #0
    str     r2, [r1]
    ldr     r1, =g_sd_bonds
    str     r1, [r0]
    ldr     r0, =g_sd_bond_cnt
    ldr     r0, [r0]
    movs    r1, #BLE_BOND_LEN
    mul     r0, r0, r1
    bx      lr
1:  movs    r0, #0
    bx      lr
    .size sd_ble_take_bonds_dirty, . - sd_ble_take_bonds_dirty

/* void sd_ble_poll(u32 now_ms=r0) — drains SoC events, BLE events, and TX notifications */
    .global sd_ble_poll
    .type sd_ble_poll, %function
    .thumb_func
sd_ble_poll:
    push    {r4-r10, lr}            /* 32B */
    /* Stack (112B -> 32+112 = 144B, 8B aligned):
     *   [sp+0..3]    u16 evt_len / scratch
     *   [sp+4..11]   sec_params[8]
     *   [sp+12..43]  KeySet (32B) / AuthorizeReply (16B)
     *   [sp+44..107] peer_be[64]
     *   [sp+76..107] dhkey[32] (shares after peer_be consumed -> use sp+44 & sp+12!) */
    sub     sp, sp, #112
    mov     r8, r0                  /* now_ms */

    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lsbp_exit

    bl      _sd_poll_soc

    ldr     r0, =sd_ble_running
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lsbp_exit

    ldr     r4, =sh_evt_buf
.Lsbp_evt_loop:
    movw    r0, #512
    strh    r0, [sp, #0]
    mov     r0, r4
    mov     r1, sp
    svc     #SVC_SD_BLE_EVT_GET
    cmp     r0, #0
    bne     .Lsbp_after_evts

    ldrh    r5, [r4, #0]            /* evt_id */
    ldrh    r6, [r4, #4]            /* conn_handle */

    cmp     r5, #BLE_GAP_EVT_CONNECTED
    beq     .Levt_connected
    cmp     r5, #BLE_GAP_EVT_DISCONNECTED
    beq     .Levt_disconnected
    cmp     r5, #BLE_GAP_EVT_SEC_PARAMS_REQ
    beq     .Levt_sec_params
    cmp     r5, #BLE_GAP_EVT_SEC_INFO_REQ
    beq     .Levt_sec_info
    cmp     r5, #BLE_GAP_EVT_PASSKEY_DISPLAY
    beq     .Levt_passkey
    cmp     r5, #BLE_GAP_EVT_LESC_DHKEY_REQ
    beq     .Levt_dhkey
    cmp     r5, #BLE_GAP_EVT_AUTH_STATUS
    beq     .Levt_auth_status
    cmp     r5, #BLE_GAP_EVT_CONN_SEC_UPDATE
    beq     .Levt_conn_sec
    cmp     r5, #BLE_GAP_EVT_PHY_UPD_REQ
    beq     .Levt_phy_upd
    cmp     r5, #BLE_GAP_EVT_DATA_LEN_UPD_REQ
    beq     .Levt_dlen_upd
    cmp     r5, #BLE_EVT_USER_MEM_REQ
    beq     .Levt_user_mem
    cmp     r5, #BLE_GATTS_EVT_SYS_ATTR_MISS
    beq     .Levt_sys_attr
    cmp     r5, #BLE_GATTS_EVT_MTU_REQ
    beq     .Levt_mtu_req
    cmp     r5, #BLE_GATTS_EVT_TIMEOUT
    beq     .Levt_timeout
    cmp     r5, #BLE_GATTS_EVT_WRITE
    beq     .Levt_gatts_write
    cmp     r5, #BLE_GATTS_EVT_RW_AUTH_REQ
    beq     .Levt_rw_auth
    b       .Lsbp_evt_loop

/* --- 0x10 BLE_GAP_EVT_CONNECTED --- */
.Levt_connected:
    ldr     r0, =ble_conn_handle;     strh r6, [r0]
    movs    r0, #0
    ldr     r1, =ble_authenticated;   strb r0, [r1]
    ldr     r1, =ble_pairing_started; strb r0, [r1]
    ldr     r1, =ble_txq_head;        str  r0, [r1]
    ldr     r1, =ble_txq_tail;        str  r0, [r1]
    ldr     r1, =ble_txq_count;       str  r0, [r1]
    ldr     r0, =ble_peer_addr
    adds    r1, r4, #8
    movs    r2, #7
    bl      _sd_memcpy
    movs    r0, #3                  /* BLE_GAP_TX_POWER_ROLE_CONN */
    mov     r1, r6
    movs    r2, #8                  /* +8 dBm */
    svc     #SVC_SD_GAP_TX_POWER_SET
    b       .Lsbp_evt_loop

/* --- 0x11 BLE_GAP_EVT_DISCONNECTED --- */
.Levt_disconnected:
    /* If pairing began but ended before completion (abandoned prompt), undo lockout! */
    ldr     r0, =ble_pairing_started
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     1f
    movs    r1, #0
    strb    r1, [r0]
    ldr     r0, =ble_pair_failures
    ldr     r2, [r0]
    cmp     r2, #0
    it      hi
    subhi   r2, r2, #1
    str     r2, [r0]
    ldr     r0, =ble_pair_lock_until_ms
    str     r1, [r0]
1:
    ldr     r0, =g_ui_ble_pin_active
    ldr     r1, [r0]
    movs    r2, #0
    str     r2, [r0]
    ldr     r0, =g_ui_ble_pin;    str r2, [r0]
    cmp     r1, #0
    beq     2f
    ldr     r0, =g_ui_ble_redraw; movs r1, #1; str r1, [r0]
2:
    movw    r0, #BLE_NO_CONN
    ldr     r1, =ble_conn_handle;   strh r0, [r1]
    movs    r0, #0
    ldr     r1, =ble_authenticated; strb r0, [r1]
    ldr     r1, =g_ble_connected;   str  r0, [r1]
    ldr     r1, =ble_txq_count;     str  r0, [r1]
    bl      _sd_start_advertising
    b       .Lsbp_evt_loop

/* --- 0x13 BLE_GAP_EVT_SEC_PARAMS_REQUEST --- */
.Levt_sec_params:
    /* Brute-force backoff check (3 free attempts, then 60s..3600s) */
    ldr     r0, =ble_pair_lock_until_ms
    ldr     r1, [r0]
    cmp     r1, #0
    beq     1f
    subs    r2, r1, r8
    cmp     r2, #0
    ble     1f
    mov     r0, r6
    movs    r1, #0x85               /* BLE_GAP_SEC_STATUS_PAIRING_NOT_SUPP */
    movs    r2, #0
    movs    r3, #0
    svc     #SVC_SD_GAP_SEC_PARAMS_REPLY
    mov     r0, r6
    movs    r1, #0x13
    svc     #SVC_SD_GAP_DISCONNECT
    b       .Lsbp_evt_loop
1:
    ldr     r2, =ble_pair_failures
    ldr     r3, [r2]
    adds    r3, r3, #1
    str     r3, [r2]
    cmp     r3, #3
    blo     2f
    subs    r3, r3, #3
    cmp     r3, #6; it hi; movhi r3, #6
    ldr     r1, =60000
    lsls    r1, r1, r3
    ldr     r2, =3600000
    cmp     r1, r2; it hi; movhi r1, r2
    adds    r1, r8, r1
    cbnz    r1, 3f
    movs    r1, #1
3:  str     r1, [r0]
2:
    ldr     r0, =ble_pairing_started
    movs    r1, #1
    strb    r1, [r0]

    /* sec_params: [0x07 (bond|mitm|lesc, DISPLAY_ONLY), 7, 16, 0x01 (own enc), 0x02 (peer id)] */
    movs    r0, #0x07; strb r0, [sp, #4]
    movs    r0, #7;    strb r0, [sp, #5]
    movs    r0, #16;   strb r0, [sp, #6]
    movs    r0, #0x01; strb r0, [sp, #7]
    movs    r0, #0x02; strb r0, [sp, #8]

    /* KeySet (32B = 8 pointers) @ sp+12 */
    movs    r0, #0
    ldr     r1, =sh_own_enc; str r1, [sp, #12]
    str     r0, [sp, #16]
    str     r0, [sp, #20]
    ldr     r1, =sh_own_pk;  str r1, [sp, #24]
    str     r0, [sp, #28]
    ldr     r1, =sh_peer_id; str r1, [sp, #32]
    str     r0, [sp, #36]
    ldr     r1, =sh_peer_pk; str r1, [sp, #40]

    mov     r0, r6
    movs    r1, #0
    add     r2, sp, #4
    add     r3, sp, #12
    svc     #SVC_SD_GAP_SEC_PARAMS_REPLY
    b       .Lsbp_evt_loop

/* --- 0x15 BLE_GAP_EVT_PASSKEY_DISPLAY --- */
.Levt_passkey:
    movs    r0, #0
    movs    r1, #0
    movs    r2, #10
1:  adds    r3, r1, #8
    ldrb    r3, [r4, r3]
    subs    r3, r3, #'0'
    cmp     r3, #9; it hi; movhi r3, #0
    mla     r0, r0, r2, r3
    adds    r1, r1, #1
    cmp     r1, #6
    blo     1b
    ldr     r1, =g_ui_ble_pin;        str r0, [r1]
    movs    r0, #1
    ldr     r1, =g_ui_ble_pin_active; str r0, [r1]
    ldr     r1, =g_ui_ble_redraw;     str r0, [r1]
    b       .Lsbp_evt_loop

/* --- 0x14 BLE_GAP_EVT_SEC_INFO_REQUEST (Bonded Reconnect!) --- */
.Levt_sec_info:
    /* ev[8..15]=addr7, ev[16..18]=ediv, ev[18..26]=rand8 */
    ldrh    r7, [r4, #16]           /* ediv */
    mov     r0, r7
    movs    r1, #18
1:  ldrb    r2, [r4, r1]
    orrs    r0, r0, r2
    adds    r1, r1, #1
    cmp     r1, #26
    blo     1b
    mov     r9, r0                  /* r9 != 0 -> legacy bond lookup; r9 == 0 -> LESC addr/IRK lookup */

    ldr     r10, =g_sd_bond_cnt
    ldr     r10, [r10]
    movs    r5, #0                  /* idx */
.Lsi_loop:
    cmp     r5, r10
    bhs     .Lsi_none
    movs    r0, #BLE_BOND_LEN
    ldr     r1, =g_sd_bonds
    mla     r7, r5, r0, r1          /* r7 = &bonds[idx] */

    cmp     r9, #0
    beq     .Lsi_lesc
    /* Legacy: match ediv (@+40) & rand[8] (@+42) */
    ldrh    r0, [r7, #40]
    ldrh    r1, [r4, #16]
    cmp     r0, r1
    bne     .Lsi_next
    movs    r1, #0
2:  adds    r2, r1, #42; ldrb r2, [r7, r2]
    adds    r3, r1, #18; ldrb r3, [r4, r3]
    cmp     r2, r3
    bne     .Lsi_next
    adds    r1, r1, #1
    cmp     r1, #8
    blo     2b
    b       .Lsi_found

.Lsi_lesc:
    mov     r0, r7
    adds    r1, r4, #8
    bl      _sd_bond_match_peer
    cmp     r0, #0
    bne     .Lsi_found

.Lsi_next:
    adds    r5, r5, #1
    b       .Lsi_loop

.Lsi_found:
    adds    r1, r7, #23             /* &bond.enc_info */
    b       .Lsi_reply
.Lsi_none:
    movs    r1, #0
.Lsi_reply:
    mov     r0, r6
    movs    r2, #0
    movs    r3, #0
    svc     #SVC_SD_GAP_SEC_INFO_REPLY
    b       .Lsbp_evt_loop

/* --- 0x18 BLE_GAP_EVT_LESC_DHKEY_REQUEST --- */
.Levt_dhkey:
    ldr     r7, [r4, #8]            /* peer_pk_le ptr (X_le[32] || Y_le[32]) */
    /* Reverse X_le -> peer_be[0..32] and Y_le -> peer_be[32..64] @ sp+44 */
    add     r0, sp, #44
    mov     r1, r7
    movs    r2, #32
    bl      _sd_rev_copy
    add     r0, sp, #(44 + 32)
    adds    r1, r7, #32
    movs    r2, #32
    bl      _sd_rev_copy

    ldr     r0, =ble_priv_be
    add     r1, sp, #44
    add     r2, sp, #12             /* dhkey_be[32] @ sp+12 */
    bl      mc_p256_ecdh
    cmp     r0, #1
    bne     1f
    /* Reverse dhkey_be @ sp+12 -> dhkey_le @ sp+44 */
    add     r0, sp, #44
    add     r1, sp, #12
    movs    r2, #32
    bl      _sd_rev_copy
    b       2f
1:  add     r0, sp, #44
    movs    r1, #32
    bl      _sd_memzero
2:  mov     r0, r6
    add     r1, sp, #44
    svc     #SVC_SD_GAP_LESC_DHKEY_REPLY
    b       .Lsbp_evt_loop

/* --- 0x19 BLE_GAP_EVT_AUTH_STATUS --- */
.Levt_auth_status:
    movs    r0, #0
    ldr     r1, =ble_pairing_started; strb r0, [r1]
    ldr     r1, =g_ui_ble_pin_active
    ldr     r2, [r1]
    str     r0, [r1]
    ldr     r1, =g_ui_ble_pin; str r0, [r1]
    cmp     r2, #0
    beq     1f
    ldr     r1, =g_ui_ble_redraw; movs r2, #1; str r2, [r1]
1:
    ldrb    r0, [r4, #8]            /* status */
    cmp     r0, #0
    bne     .Lsbp_evt_loop

    ldrb    r0, [r4, #10]           /* sm1_levels */
    tst     r0, #0x0C               /* lv3 or lv4 */
    beq     2f
    movs    r0, #0
    ldr     r1, =ble_pair_failures;      str r0, [r1]
    ldr     r1, =ble_pair_lock_until_ms; str r0, [r1]
2:
    ldrb    r0, [r4, #9]            /* flags: bit 2 = bonded */
    tst     r0, #0x04
    beq     .Lsbp_evt_loop

    /* Build 50-byte Bond in sp+12..61: [addr7 | irk16 | enc_info17 | ediv2 | rand8] */
    ldrb    r0, [r4, #13]           /* kdist_peer: bit 1 = id */
    tst     r0, #0x02
    beq     3f
    add     r0, sp, #12
    ldr     r1, =(sh_peer_id + 16)  /* peer_id.addr[7] */
    movs    r2, #7
    bl      _sd_memcpy
    add     r0, sp, #(12 + 7)
    ldr     r1, =sh_peer_id         /* peer_id.irk[16] */
    movs    r2, #16
    bl      _sd_memcpy
    b       4f
3:  add     r0, sp, #12
    ldr     r1, =ble_peer_addr
    movs    r2, #7
    bl      _sd_memcpy
    add     r0, sp, #(12 + 7)
    movs    r1, #16
    bl      _sd_memzero
4:  ldr     r7, =sh_own_enc
    add     r0, sp, #(12 + 23)
    mov     r1, r7                  /* own_enc.enc_info[17] */
    movs    r2, #17
    bl      _sd_memcpy
    ldrh    r0, [r7, #18]           /* own_enc.ediv */
    strb    r0, [sp, #(12 + 40)]
    lsrs    r0, r0, #8
    strb    r0, [sp, #(12 + 41)]
    add     r0, sp, #(12 + 42)
    adds    r1, r7, #20             /* own_enc.rand[8] */
    movs    r2, #8
    bl      _sd_memcpy

    /* Replace matching addr[7] in g_sd_bonds or append (evicting oldest at 0 if full) */
    ldr     r9, =g_sd_bond_cnt
    ldr     r10, [r9]
    movs    r5, #0
.Lbs_find:
    cmp     r5, r10
    bhs     .Lbs_append
    movs    r0, #BLE_BOND_LEN
    ldr     r1, =g_sd_bonds
    mla     r7, r5, r0, r1
    movs    r2, #0
5:  ldrb    r0, [r7, r2]
    add     r3, sp, #12
    ldrb    r3, [r3, r2]
    cmp     r0, r3
    bne     6f
    adds    r2, r2, #1
    cmp     r2, #7
    blo     5b
    /* Overwrite existing slot r7 */
    mov     r0, r7
    add     r1, sp, #12
    movs    r2, #BLE_BOND_LEN
    bl      _sd_memcpy
    b       .Lbs_mark_dirty
6:  adds    r5, r5, #1
    b       .Lbs_find

.Lbs_append:
    cmp     r10, #BLE_MAX_BONDS
    blo     7f
    /* Shift slots 1..3 -> 0..2 */
    ldr     r0, =g_sd_bonds
    adds    r1, r0, #BLE_BOND_LEN
    movs    r2, #(3 * BLE_BOND_LEN)
    bl      _sd_memcpy
    movs    r10, #(BLE_MAX_BONDS - 1)
7:  movs    r0, #BLE_BOND_LEN
    ldr     r1, =g_sd_bonds
    mla     r0, r10, r0, r1
    add     r1, sp, #12
    movs    r2, #BLE_BOND_LEN
    bl      _sd_memcpy
    adds    r10, r10, #1
    str     r10, [r9]

.Lbs_mark_dirty:
    ldr     r1, =g_sd_bonds_dirty
    movs    r0, #1
    str     r0, [r1]
    b       .Lsbp_evt_loop

/* --- 0x1A BLE_GAP_EVT_CONN_SEC_UPDATE --- */
.Levt_conn_sec:
    ldrb    r0, [r4, #8]            /* sec_mode: low nibble=sm, high nibble=lv */
    and     r1, r0, #0x0F
    lsrs    r0, r0, #4
    movs    r2, #0
    cmp     r1, #1
    bne     1f
    cmp     r0, #3
    it      hs
    movhs   r2, #1
1:  ldr     r1, =ble_authenticated; strb r2, [r1]
    ldr     r1, =g_ble_connected;   str  r2, [r1]
    b       .Lsbp_evt_loop

/* --- 0x21 / 0x23 / 0x01 / 0x52 / 0x55 / 0x56 Protocol Plumbing --- */
.Levt_phy_upd:
    movs    r0, #0
    strh    r0, [sp, #4]
    mov     r0, r6
    add     r1, sp, #4
    svc     #SVC_SD_GAP_PHY_UPDATE
    b       .Lsbp_evt_loop

.Levt_dlen_upd:
    mov     r0, r6
    movs    r1, #0
    movs    r2, #0
    svc     #SVC_SD_GAP_DATA_LEN_UPDATE
    b       .Lsbp_evt_loop

.Levt_user_mem:
    mov     r0, r6
    movs    r1, #0
    svc     #SVC_SD_BLE_USER_MEM_REPLY
    b       .Lsbp_evt_loop

.Levt_sys_attr:
    mov     r0, r6
    movs    r1, #0
    movs    r2, #0
    movs    r3, #0
    svc     #SVC_SD_GATTS_SYS_ATTR_SET
    b       .Lsbp_evt_loop

.Levt_mtu_req:
    mov     r0, r6
    movs    r1, #BLE_ATT_MTU
    svc     #SVC_SD_GATTS_MTU_REPLY
    b       .Lsbp_evt_loop

.Levt_timeout:
    mov     r0, r6
    movs    r1, #0x13
    svc     #SVC_SD_GAP_DISCONNECT
    b       .Lsbp_evt_loop

/* --- 0x50 BLE_GATTS_EVT_WRITE (Write Without Response) --- */
.Levt_gatts_write:
    ldrh    r0, [r4, #6]            /* handle */
    ldr     r1, =ble_rx_handle
    ldrh    r1, [r1]
    cmp     r0, r1
    bne     .Lsbp_evt_loop
    ldrh    r1, [r4, #16]           /* len */
    cmp     r1, #BLE_MAX_PAYLOAD
    it      hi
    movhi   r1, #BLE_MAX_PAYLOAD
    adds    r0, r4, #18             /* data */
    bl      _ble_rxq_push
    b       .Lsbp_evt_loop

/* --- 0x51 BLE_GATTS_EVT_RW_AUTHORIZE_REQUEST (Write Request) --- */
.Levt_rw_auth:
    ldrb    r0, [r4, #6]            /* type */
    cmp     r0, #2                  /* BLE_GATTS_AUTHORIZE_TYPE_WRITE */
    bne     .Lsbp_evt_loop

    ldrh    r0, [r4, #8]            /* handle */
    ldrb    r1, [r4, #14]           /* op */
    ldrh    r2, [r4, #16]           /* offset */
    ldrh    r7, [r4, #18]           /* len */
    cmp     r7, #BLE_MAX_PAYLOAD
    it      hi
    movhi   r7, #BLE_MAX_PAYLOAD

    movs    r9, #0                  /* ok = 0 */
    cmp     r1, #1                  /* BLE_GATTS_OP_WRITE_REQ */
    bne     1f
    cmp     r2, #0
    bne     1f
    ldr     r3, =ble_rx_handle
    ldrh    r3, [r3]
    cmp     r0, r3
    bne     1f
    movs    r9, #1
    adds    r0, r4, #20
    mov     r1, r7
    bl      _ble_rxq_push
1:
    /* Build AuthorizeReply (16B) @ sp+12 */
    movs    r0, #2; strb r0, [sp, #12]          /* kind = WRITE */
    movs    r0, #0
    strb    r0, [sp, #13]; strb r0, [sp, #14]; strb r0, [sp, #15]
    cmp     r9, #0
    ite     ne
    movne   r0, #0
    movweq  r0, #0x0106                         /* ATTERR_REQUEST_NOT_SUPPORTED */
    strh    r0, [sp, #16]                       /* gatt_status */
    strb    r9, [sp, #18]                       /* update */
    movs    r0, #0; strb r0, [sp, #19]
    ldrh    r2, [r4, #16]
    strh    r2, [sp, #20]                       /* offset */
    strh    r7, [sp, #22]                       /* len */
    adds    r0, r4, #20
    str     r0, [sp, #24]                       /* data */

    mov     r0, r6
    add     r1, sp, #12
    svc     #SVC_SD_GATTS_RW_AUTH_REPLY
    b       .Lsbp_evt_loop

.Lsbp_after_evts:
    bl      _ble_txq_drain

.Lsbp_exit:
    add     sp, sp, #112
    pop     {r4-r10, pc}
    .size sd_ble_poll, . - sd_ble_poll
