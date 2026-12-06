/* ============================================================================
 * MeshCore Companion Protocol (XTENSA) — Modular Top-Level Driver
 * Includes focused sub-modules from arch/xtensa/core/companion/.
 * ============================================================================ */

#include "companion/comp_state.inc"
#include "companion/comp_frame.inc"
#include "companion/comp_rx.inc"
#include "companion/comp_storage.inc"
#include "companion/comp_ota_check.inc"
    .weak mc_v119_cli_ext
    .weak hal_ble_diag
    .weak hal_ble_log
