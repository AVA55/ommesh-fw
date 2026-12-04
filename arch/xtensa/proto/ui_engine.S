/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Multi-Surface Russian UI Engine
 * Includes modular UI sub-files from arch/xtensa/proto/ui/.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"
#include "ui_consts.inc"

/* UiState layout (48 bytes):
 *   +0  u32 down_at_ms
 *   +4  u8  is_down
 *   +5  u8  long_sent
 *   +6  u8  clicks
 *   +7  u8  waking
 *   +8  u32 last_up_ms
 *   +12 u32 page_idx
 *   +16 u32 page_count
 *   +20 u32 screen_mode (0=auto, 1=manual, 2=off)
 *   +24 u32 lit_until_ms
 *   +28 u32 last_press_ms
 *   +32 u32 role (1=companion, 2=repeater)
 *   +36 u32 stat_val
 *   +40 u32 batt_mv
 *   +44 u32 last_action
 */
.equ UI_OFF_DOWN_AT,            0
.equ UI_OFF_IS_DOWN,            4
.equ UI_OFF_LONG_SENT,          5
.equ UI_OFF_CLICKS,             6
.equ UI_OFF_WAKING,             7
.equ UI_OFF_LAST_UP,            8
.equ UI_OFF_PAGE_IDX,           12
.equ UI_OFF_PAGE_CNT,           16
.equ UI_OFF_MODE,               20
.equ UI_OFF_LIT_UNTIL,          24
.equ UI_OFF_LAST_PRESS,         28
.equ UI_OFF_ROLE,               32
.equ UI_OFF_STAT,               36
.equ UI_OFF_BATT_MV,            40
.equ UI_OFF_ACTION,             44

.equ UI_EVT_NONE,               0
.equ UI_EVT_NEXT,               1
.equ UI_EVT_BACK,               2
.equ UI_EVT_ACT,                3
.equ UI_SCREEN_TIMEOUT_MS,      60000


#include "ui/ui_state.inc"
#include "ui/ui_canvas.inc"
#include "ui/ui_format.inc"
#include "ui/ui_render.inc"
