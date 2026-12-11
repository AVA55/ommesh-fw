.syntax unified
.thumb
.equ BLE_MAX_PAYLOAD, 244
.equ BLE_NO_CONN, 0xFFFF

.bss
.balign 4
.global g_ble_connected
g_ble_connected: .space 4
.global ble_txq_count
ble_txq_count: .space 4
.global ble_rxq_count
ble_rxq_count: .space 4
.global ble_rxq_head
ble_rxq_head: .space 4
.global ble_rxq_tail
ble_rxq_tail: .space 4
.global ble_conn_handle
ble_conn_handle: .space 2
.global ble_tx_handle
ble_tx_handle: .space 2

#include "../arch/arm/hal/sd/sd_ble_alert_notify.inc"
.section .note.GNU-stack, "", %progbits
