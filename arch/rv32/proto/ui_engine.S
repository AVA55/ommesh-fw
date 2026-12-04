/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Multi-Surface Russian UI Engine
 * Includes modular UI sub-files from arch/rv32/proto/ui/.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"
#include "ui_consts.inc"

/* UiState layout (32 bytes):
 *   +0:  u32 down_at_ms
 *   +4:  u32 last_up_ms
 *   +8:  u32 lit_until_ms
 *   +12: u32 screen_timeout_ms (0 -> 60000)
 *   +16: u8  is_down
 *   +17: u8  long_sent
 *   +18: u8  clicks
 *   +19: u8  waking
 *   +20: u8  screen_mode (0=auto, 1=manual, 2=off)
 *   +21: u8  page_idx
 *   +22: u8  page_count (0 -> 4)
 *   +23: u8  role (1=Companion, 2=Repeater)
 *   +24: u32 last_now_ms
 *   +28: u32 reserved
 */
.equ UI_DOWN_AT,                0
.equ UI_LAST_UP,                4
.equ UI_LIT_UNTIL,              8
.equ UI_TIMEOUT,                12
.equ UI_IS_DOWN,                16
.equ UI_LONG_SENT,              17
.equ UI_CLICKS,                 18
.equ UI_WAKING,                 19
.equ UI_SCREEN_MODE,            20
.equ UI_PAGE_IDX,               21
.equ UI_PAGE_CNT,               22
.equ UI_ROLE,                   23
.equ UI_LAST_NOW,               24
.equ UI_DEF_TIMEOUT_MS,         60000


#include "ui/ui_state.inc"
#include "ui/ui_canvas.inc"
#include "ui/ui_format.inc"
#include "ui/ui_render.inc"
