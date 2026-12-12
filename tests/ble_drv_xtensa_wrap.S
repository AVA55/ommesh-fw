/* ============================================================================
 * QEMU Test Wrapper for Xtensa ESP32-S3 BLE 5.0 HCI Bridge (ble_s3_hci.inc)
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "ble_consts.inc"

#include "../arch/xtensa/hal/ble/ble_s3_hci.inc"
