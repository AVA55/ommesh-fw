/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) OTA Engine, Trial Rollback,
 * Adaptive Pull Backoff & .mcrs ELF Metadata Section
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\{ota.rs, fwstate.rs, fwshare.rs, mcrs.rs}
 * + firmware\fw-core\src\esp_ota_trial.rs
 *
 * Struct OtaTargetVtable (40 bytes, 4-byte aligned):
 *   +0   u32 (*capacity)(void *ctx)
 *   +4   u32 (*erase)(void *ctx, u32 offset, u32 len)                    -> 1=ok, 0=err
 *   +8   u32 (*write)(void *ctx, u32 offset, const u8 *data, u32 len)    -> 1=ok, 0=err
 *   +12  u32 (*read)(void *ctx, u32 offset, u8 *buf, u32 len)            -> 1=ok, 0=err
 *   +16  u32 (*activate_with)(void *ctx, u32 size, u32 allow_no_rollback)-> OTA_ERR_*
 *   +20  u32 (*running_capacity)(void *ctx)                              -> 0 if unreadable
 *   +24  u32 (*read_running)(void *ctx, u32 offset, u8 *buf, u32 len)    -> 1=ok, 0=err
 *   +28  u32 (*get_format)(void *ctx)                                    -> 0=NRF, else ESP chip_id
 *   +32  u32 nrf_load_addr                                               (e.g. 0x26000)
 *   +36  u32 nrf_chip_id                                                 (e.g. 0x52840)
 *
 * Struct OtaSession (4096 bytes, 4-byte aligned):
 *   +0    const OtaTargetVtable *vt
 *   +4    void *ctx
 *   +8    const ReleasePolicy *policy       (NULL = unsigned allowed)
 *   +12   u32   state                       (0=idle, 1=active, 2=committed)
 *   +16   u32   session_gen                 (monotonic session generation, #47)
 *   +20   u32   owner_id                    (active owner gen, #47)
 *   +24   u32   requests
 *   +28   u32   size                        (transferred bytes)
 *   +32   u32   raw_size                    (final image bytes)
 *   +36   u32   chunk_size
 *   +40   u32   total_chunks
 *   +44   u32   received_count
 *   +48   u32   base_offset
 *   +52   u32   base_len
 *   +56   u8    flags                       (bit0=ZLIB, bit1=DELTA, bit2=CRC32)
 *   +57   u8    has_release
 *   +58   u8    board
 *   +59   u8    role
 *   +60   u32   counter
 *   +64   u8[32] expected_sha256
 *   +96   u8[32] base_sha256
 *   +128  ReleaseManifest accepted_manifest (96B)
 *   +224  u16   env_len
 *   +226  u16   env_total
 *   +228  u32   scratch_cap                 (optional external scratch; 0 -> static 16KB .bss)
 *   +232  u8   *scratch_buf
 *   +240  u8[1024] env_buf
 *   +1264 u8[2048] rx_bitmap                (up to 16,384 chunks)
 *   +3312 u8[128]  erased_bitmap            (up to 1,024 sectors)
 *
 * Struct FwState (16 bytes, 4-byte aligned):
 *   +0   u8  trial_active                   (0=normal, 1=trial, 2=rollback_triggered)
 *   +1   u8  slot
 *   +2   u8  prev_slot
 *   +3   u8  boots                          (0..3 unconfirmed trial boots)
 *   +4   u32 skip_counter
 *   +8   u32 flags
 *   +12  u32 reserved
 *
 * Exported functions:
 *   void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 *   u32  mc_ota_claim_owner(OtaSession *s)
 *   u32  mc_ota_owns_session(const OtaSession *s, u32 expected_gen)
 *   u32  mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                          u8 *out, u32 out_cap)
 *   u32  mc_fwstate_boot_trial(FwState *st)
 *   void mc_fwstate_confirm(FwState *st)
 *   u32  mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    /* OtaTargetVtable offsets */
    .equ VT_CAPACITY,           0
    .equ VT_ERASE,              4
    .equ VT_WRITE,              8
    .equ VT_READ,               12
    .equ VT_ACTIVATE_WITH,      16
    .equ VT_RUNNING_CAP,        20
    .equ VT_READ_RUNNING,       24
    .equ VT_GET_FORMAT,         28
    .equ VT_NRF_LOAD,           32
    .equ VT_NRF_CHIP,           36

    /* OtaSession offsets */
    .equ OS_VT,                 0
    .equ OS_CTX,                4
    .equ OS_POLICY,             8
    .equ OS_STATE,              12
    .equ OS_SESSION_GEN,        16
    .equ OS_OWNER_ID,           20
    .equ OS_REQUESTS,           24
    .equ OS_SIZE,               28
    .equ OS_RAW_SIZE,           32
    .equ OS_CHUNK_SIZE,         36
    .equ OS_TOTAL_CHUNKS,       40
    .equ OS_RECEIVED_CNT,       44
    .equ OS_BASE_OFFSET,        48
    .equ OS_BASE_LEN,           52
    .equ OS_FLAGS,              56
    .equ OS_HAS_RELEASE,        57
    .equ OS_BOARD,              58
    .equ OS_ROLE,               59
    .equ OS_COUNTER,            60
    .equ OS_EXP_SHA256,         64
    .equ OS_BASE_SHA256,        96
    .equ OS_MANIFEST,           128
    .equ OS_ENV_LEN,            224
    .equ OS_ENV_TOTAL,          226
    .equ OS_SCRATCH_CAP,        228
    .equ OS_SCRATCH_BUF,        232
    .equ OS_ENV_BUF,            240
    .equ OS_RX_BITMAP,          1264
    .equ OS_ERASED_BITMAP,      3312
    .equ OS_STRUCT_SIZE,        4096

    .equ OTA_MAX_CHUNKS,        16384
    .equ OTA_ERR_NOT_OWNER,     15
    .equ OTA_ERR_NO_ROOT,       16
    .equ OTA_ERR_INSTALLED,     17
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18

    /* ReleaseManifest offsets (must match release.S) */
    .equ RM_OFF_IMAGE_LEN,      8
    .equ RM_OFF_SHA256,         16
    .equ RM_OFF_VERSION,        48
    .equ RM_OFF_WIRE_LEN,       80

    /* ReleasePolicy offsets (must match release.S) */
    .equ RP_OFF_ROOTS_CNT,      4
    .equ RP_OFF_OWNERS_CNT,     12

    /* FwState offsets */
    .equ FW_TRIAL_ACTIVE,       0
    .equ FW_SLOT,               1
    .equ FW_PREV_SLOT,          2
    .equ FW_BOOTS,              3
    .equ FW_SKIP_COUNTER,       4
    .equ FW_FLAGS,              8
    .equ FW_MAX_TRIAL_BOOTS,    3

/* ============================================================================
 * .section .mcrs — ELF Metadata Record (exported in every firmware image!)
 * Non-allocatable ELF section so it survives --gc-sections and never conflicts
 * with board linker PHDRS, plus a runtime-readable copy in .rodata.mcrs_meta.
 * ============================================================================ */
#if defined(TARGET_BOARD_PROMICRO)
  #define MCRS_META_BOARD MCRS_BOARD_PROMICRO
#elif defined(TARGET_BOARD_T_ECHO)
  #define MCRS_META_BOARD MCRS_BOARD_T_ECHO
#elif defined(TARGET_BOARD_T114)
  #define MCRS_META_BOARD MCRS_BOARD_HELTEC_T114
#elif defined(TARGET_BOARD_T096)
  #define MCRS_META_BOARD MCRS_BOARD_HELTEC_T096
#elif defined(TARGET_BOARD_MESH_POCKET)
  #define MCRS_META_BOARD MCRS_BOARD_HELTEC_MESH_POCKET
#else
  #define MCRS_META_BOARD MCRS_BOARD_PROMICRO
#endif

#if defined(ROLE_COMPANION)
  #define MCRS_META_ROLE MCRS_ROLE_COMPANION
#elif defined(ROLE_REPEATER)
  #define MCRS_META_ROLE MCRS_ROLE_REPEATER
#else
  #define MCRS_META_ROLE MCRS_ROLE_REPEATER
#endif

    .section .mcrs, "a", %progbits
    .balign 4
    .global mc_mcrs_elf_meta
mc_mcrs_elf_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0                         /* release counter */
    .word (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_BLE_OTA | MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    .byte 11
    .ascii "v1.18.0-asm"
    .byte 0

    .section .rodata.ota_consts, "a", %progbits
    .balign 4
    .global mc_mcrs_meta
mc_mcrs_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0
    .word (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_BLE_OTA | MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    .byte 11
.Lota_ver_str:
    .asciz "v1.18.0-asm"
    .equ OTA_VER_STR_LEN, 12                    /* "v1.18.0-asm\0" */

    .balign 4
.Lnrf_trailer_magic:
    .ascii "MCRS-NRF"
.Lota_bs40_magic:
    .ascii "BSDIFF40"

/* Static fallback work buffer for inflate/delta when OtaSession.scratch_buf == NULL */
    .section .bss.ota_work, "aw", %nobits
    .weak g_nrf_sim_flash_ptr
    .balign 4
    .equ OTA_WORK_CAP, 16384
.Lota_work_buf:
    .space OTA_WORK_CAP

/* Shared OLED/E-Ink OTA UI Prompt & Live Progress Globals */
    .section .bss.ota_ui, "aw", %nobits
    .balign 4
    .global g_ui_ota_state
g_ui_ota_state:     .word 0
    .global g_ui_ota_decision
g_ui_ota_decision:  .word 0
    .global g_ui_ota_done
g_ui_ota_done:      .word 0
    .global g_ui_ota_total
g_ui_ota_total:     .word 0
    .global g_ui_ota_err
g_ui_ota_err:       .word 0
    .global g_ui_ota_prompt_en
g_ui_ota_prompt_en: .word 0
    .global g_ui_ota_ver
g_ui_ota_ver:       .space 32
    .global g_ui_ota_src
g_ui_ota_src:       .space 24

/* ============================================================================
 * Internal byte-safe helpers
 * ============================================================================ */
    .section .text.ota_helpers, "ax", %progbits
    .thumb_func
    .type ota_read_u16, %function
ota_read_u16:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r0, r1, r2, lsl #8
    bx      lr
    .size ota_read_u16, . - ota_read_u16

    .thumb_func
    .type ota_read_u32, %function
ota_read_u32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r0, r1, r12, lsl #24
    bx      lr
    .size ota_read_u32, . - ota_read_u32

    .thumb_func
    .type ota_bsdiff_offtin, %function
ota_bsdiff_offtin:
    /* r0 = ptr -> r0 = lo32, r1 = mag_hi32, r2 = neg_flag (0/1) */
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r1, r1, r12, lsl #24
    push    {r1}
    ldrb    r1, [r0, #4]
    ldrb    r2, [r0, #5]
    ldrb    r3, [r0, #6]
    ldrb    r12, [r0, #7]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    lsrs    r2, r12, #7
    bic     r12, r12, #0x80
    orr     r1, r1, r12, lsl #24
    pop     {r0}
    bx      lr
    .size ota_bsdiff_offtin, . - ota_bsdiff_offtin

    .thumb_func
    .type ota_wbuf_append, %function
ota_wbuf_append:
    /* r0 = frame_sp, r1 = src, r2 = len -> r0 = 1 (ok) or 0 (flash err) */
    push    {r4-r8, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r7, [r4, #68]           /* wbuf_fill */
    ldr     r8, [r4, #72]           /* flash_off */
.Lowba_lp:
    cbz     r6, .Lowba_ok
    rsb     r0, r7, #256            /* space = 256 - fill */
    cmp     r6, r0
    it      lo
    movlo   r0, r6                  /* chunk */
    add     r1, r4, #168
    add     r1, r1, r7              /* dst */
    mov     r2, r0
1:  ldrb    r3, [r5], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
    subs    r6, r6, r0
    adds    r7, r7, r0
    cmp     r7, #256
    blo     .Lowba_lp
    ldr     r0, [r4, #8]            /* ctx */
    mov     r1, r8                  /* flash_off */
    add     r2, r4, #168            /* wbuf */
    movw    r3, #256
    ldr     r12, [r4, #4]           /* vt */
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Lowba_err
    add     r8, r8, #256
    movs    r7, #0
    b       .Lowba_lp
.Lowba_ok:
    str     r7, [r4, #68]
    str     r8, [r4, #72]
    movs    r0, #1
    pop     {r4-r8, pc}
.Lowba_err:
    movs    r0, #0
    pop     {r4-r8, pc}
    .size ota_wbuf_append, . - ota_wbuf_append

    .thumb_func
    .type ota_bsdiff_stream_slot0, %function
ota_bsdiff_stream_slot0:
    /* r0 = OtaSession *s, r1 = patch, r2 = patch_len -> r0 = OTA_ERR_* */
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #428            /* 36 + 428 = 464 (8B aligned) */
    str     r0, [sp, #0]            /* s */
    ldr     r3, [r0, #OS_VT]
    cmp     r3, #0
    beq     .Lobds_fl_err
    ldr     r12, [r3, #VT_READ_RUNNING]
    cmp     r12, #0
    beq     .Lobds_fl_err
    str     r3, [sp, #4]            /* vt */
    ldr     r3, [r0, #OS_CTX]
    str     r3, [sp, #8]            /* ctx */
    ldr     r3, [r0, #OS_BASE_LEN]
    str     r3, [sp, #12]           /* old_len */
    ldr     r3, [r0, #OS_RAW_SIZE]
    str     r3, [sp, #16]           /* raw_size */

    mov     r4, r1                  /* patch */
    mov     r5, r2                  /* patch_len */
    cmp     r5, #32
    blo     .Lobds_raw_hdr
    ldr     r0, =.Lota_bs40_magic
    movs    r1, #0
1:  ldrb    r2, [r4, r1]
    ldrb    r3, [r0, r1]
    cmp     r2, r3
    bne     .Lobds_raw_hdr
    adds    r1, r1, #1
    cmp     r1, #8
    blo     1b

    /* BSDIFF40 32B header */
    movs    r0, #1
    str     r0, [sp, #20]           /* is_bs40 = 1 */
    adds    r0, r4, #8
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r6, r0                  /* ctrl_len */

    adds    r0, r4, #16
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r7, r0                  /* diff_len */

    adds    r0, r4, #24
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    ldr     r3, [sp, #16]           /* raw_size */
    cmp     r0, r3
    bne     .Lobds_bad_img

    subs    r0, r5, #32
    cmp     r6, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r6
    cmp     r7, r0
    bhi     .Lobds_bad_img

    adds    r0, r4, #32
    str     r0, [sp, #24]           /* ctrl_start */
    adds    r1, r0, r6
    str     r1, [sp, #28]           /* ctrl_end */
    str     r1, [sp, #32]           /* diff_start */
    adds    r2, r1, r7
    str     r2, [sp, #36]           /* diff_end */
    str     r2, [sp, #40]           /* extra_start */
    adds    r3, r4, r5
    str     r3, [sp, #44]           /* extra_end */
    b       .Lobds_pass0

.Lobds_raw_hdr:
    movs    r0, #0
    str     r0, [sp, #20]           /* is_bs40 = 0 */
    str     r4, [sp, #24]           /* ctrl_start = patch */
    adds    r0, r4, r5
    str     r0, [sp, #28]           /* ctrl_end = patch_end */
    str     r0, [sp, #32]
    str     r0, [sp, #36]
    str     r0, [sp, #40]
    str     r0, [sp, #44]

.Lobds_pass0:
    /* Dry-run validation pass before erasing staging flash */
    ldr     r4, [sp, #24]           /* c = ctrl_start */
    ldr     r5, [sp, #32]           /* d = diff_start */
    ldr     r6, [sp, #40]           /* e = extra_start */
    movs    r7, #0                  /* op = 0 */
    movs    r8, #0                  /* np = 0 */
.Lobds_p0_lp:
    ldr     r0, [sp, #20]
    cbz     r0, 1f
    ldr     r1, [sp, #16]
    cmp     r8, r1
    beq     .Lobds_p0_done
    b       2f
1:  ldr     r1, [sp, #28]
    cmp     r4, r1
    beq     .Lobds_p0_done
2:  ldr     r1, [sp, #28]
    subs    r1, r1, r4
    cmp     r1, #24
    blo     .Lobds_bad_img

    mov     r0, r4
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r9, r0                  /* mix */

    adds    r0, r4, #8
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r10, r0                 /* copy */

    adds    r0, r4, #16
    bl      ota_bsdiff_offtin
    cmp     r1, #0
    bne     .Lobds_bad_img
    mov     r11, r0                 /* seek_mag */
    str     r2, [sp, #88]           /* seek_neg */
    adds    r4, r4, #24

    ldr     r0, [sp, #16]           /* raw_size */
    subs    r0, r0, r8
    cmp     r9, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r9
    cmp     r10, r0
    bhi     .Lobds_bad_img

    ldr     r0, [sp, #12]           /* old_len */
    subs    r0, r0, r7
    cmp     r9, r0
    bhi     .Lobds_bad_img

    ldr     r0, [sp, #20]
    cbz     r0, .Lobds_p0_raw
    ldr     r0, [sp, #36]           /* diff_end */
    subs    r0, r0, r5
    cmp     r9, r0
    bhi     .Lobds_bad_img
    add     r5, r5, r9
    ldr     r0, [sp, #44]           /* extra_end */
    subs    r0, r0, r6
    cmp     r10, r0
    bhi     .Lobds_bad_img
    add     r6, r6, r10
    b       .Lobds_p0_adv
.Lobds_p0_raw:
    ldr     r0, [sp, #28]
    subs    r0, r0, r4
    cmp     r9, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r9
    cmp     r10, r0
    bhi     .Lobds_bad_img
    add     r4, r4, r9
    add     r4, r4, r10

.Lobds_p0_adv:
    add     r7, r7, r9
    add     r8, r8, r9
    add     r8, r8, r10

    ldr     r0, [sp, #20]
    cbz     r0, 3f
    ldr     r1, [sp, #16]
    cmp     r8, r1
    beq     .Lobds_p0_done
    b       4f
3:  ldr     r1, [sp, #28]
    cmp     r4, r1
    beq     .Lobds_p0_done
4:  ldr     r2, [sp, #88]           /* seek_neg */
    cbnz    r2, 5f
    ldr     r0, [sp, #12]
    subs    r0, r0, r7
    cmp     r11, r0
    bhi     .Lobds_bad_img
    add     r7, r7, r11
    b       .Lobds_p0_lp
5:  cmp     r11, r7
    bhi     .Lobds_bad_img
    sub     r7, r7, r11
    b       .Lobds_p0_lp

.Lobds_p0_done:
    ldr     r0, [sp, #16]
    cmp     r8, r0
    bne     .Lobds_bad_img

    /* Erase staging flash [0, align4096(raw_size)) */
    movw    r1, #4095
    adds    r2, r0, r1
    bic     r2, r2, r1
    ldr     r0, [sp, #8]            /* ctx */
    movs    r1, #0
    ldr     r12, [sp, #4]           /* vt */
    ldr     r12, [r12, #VT_ERASE]
    blx     r12
    cmp     r0, #0
    beq     .Lobds_fl_err

    /* Pass 1: stream reconstruction into wbuf[256] -> VT_WRITE */
    ldr     r0, [sp, #24]; str r0, [sp, #48] /* ctrl_cur */
    ldr     r0, [sp, #32]; str r0, [sp, #52] /* diff_cur */
    ldr     r0, [sp, #40]; str r0, [sp, #56] /* extra_cur */
    movs    r0, #0
    str     r0, [sp, #60]           /* old_pos */
    str     r0, [sp, #64]           /* new_pos */
    str     r0, [sp, #68]           /* wbuf_fill */
    str     r0, [sp, #72]           /* flash_off */

.Lobds_p1_lp:
    ldr     r0, [sp, #20]
    cbz     r0, 1f
    ldr     r1, [sp, #64]
    ldr     r2, [sp, #16]
    cmp     r1, r2
    beq     .Lobds_p1_flush
    b       2f
1:  ldr     r1, [sp, #48]
    ldr     r2, [sp, #28]
    cmp     r1, r2
    beq     .Lobds_p1_flush
2:  ldr     r4, [sp, #48]           /* ctrl_cur */
    mov     r0, r4; bl ota_read_u32; str r0, [sp, #76] /* mix */
    adds    r0, r4, #8; bl ota_read_u32; str r0, [sp, #80] /* copy */
    adds    r0, r4, #16; bl ota_bsdiff_offtin
    str     r0, [sp, #84]           /* seek_lo */
    str     r2, [sp, #88]           /* seek_neg */
    adds    r4, r4, #24

    ldr     r0, [sp, #20]
    cbz     r0, 3f
    str     r4, [sp, #48]
    ldr     r5, [sp, #52]; str r5, [sp, #92] /* diff_src */
    ldr     r0, [sp, #76]; add r5, r5, r0; str r5, [sp, #52]
    ldr     r6, [sp, #56]; str r6, [sp, #96] /* extra_src */
    ldr     r0, [sp, #80]; add r6, r6, r0; str r6, [sp, #56]
    b       4f
3:  str     r4, [sp, #92]           /* diff_src */
    ldr     r0, [sp, #76]; add r4, r4, r0
    str     r4, [sp, #96]           /* extra_src */
    ldr     r0, [sp, #80]; add r4, r4, r0
    str     r4, [sp, #48]
4:
    /* Mix loop in 64B chunks */
    ldr     r7, [sp, #76]           /* rem = mix */
.Lobds_mix_lp:
    cbz     r7, .Lobds_copy
    movs    r8, #64
    cmp     r7, r8
    it      lo
    movlo   r8, r7                  /* n = min(rem, 64) */

    ldr     r0, [sp, #8]            /* ctx */
    ldr     r1, [sp, #60]           /* old_pos */
    add     r2, sp, #104            /* rbuf */
    mov     r3, r8
    ldr     r12, [sp, #4]
    ldr     r12, [r12, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lobds_fl_err

    add     r0, sp, #104
    ldr     r1, [sp, #92]           /* diff_src */
    mov     r2, r8
5:  ldrb    r3, [r0]
    ldrb    r12, [r1], #1
    adds    r3, r3, r12
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     5b
    str     r1, [sp, #92]

    mov     r0, sp
    add     r1, sp, #104
    mov     r2, r8
    bl      ota_wbuf_append
    cmp     r0, #0
    beq     .Lobds_fl_err

    ldr     r0, [sp, #60]; add r0, r0, r8; str r0, [sp, #60]
    ldr     r0, [sp, #64]; add r0, r0, r8; str r0, [sp, #64]
    subs    r7, r7, r8
    b       .Lobds_mix_lp

.Lobds_copy:
    ldr     r2, [sp, #80]           /* copy */
    cbz     r2, .Lobds_seek
    mov     r0, sp
    ldr     r1, [sp, #96]           /* extra_src */
    bl      ota_wbuf_append
    cmp     r0, #0
    beq     .Lobds_fl_err
    ldr     r0, [sp, #64]
    ldr     r1, [sp, #80]
    add     r0, r0, r1
    str     r0, [sp, #64]

.Lobds_seek:
    ldr     r0, [sp, #20]
    cbz     r0, 6f
    ldr     r1, [sp, #64]
    ldr     r2, [sp, #16]
    cmp     r1, r2
    beq     .Lobds_p1_flush
    b       7f
6:  ldr     r1, [sp, #48]
    ldr     r2, [sp, #28]
    cmp     r1, r2
    beq     .Lobds_p1_flush
7:  ldr     r0, [sp, #60]           /* old_pos */
    ldr     r1, [sp, #84]           /* seek_lo */
    ldr     r2, [sp, #88]           /* seek_neg */
    cbnz    r2, 8f
    add     r0, r0, r1
    str     r0, [sp, #60]
    b       .Lobds_p1_lp
8:  sub     r0, r0, r1
    str     r0, [sp, #60]
    b       .Lobds_p1_lp

.Lobds_p1_flush:
    ldr     r7, [sp, #68]           /* wbuf_fill */
    cbz     r7, .Lobds_ok
    adds    r8, r7, #3
    bic     r8, r8, #3              /* align4(fill) */
    movs    r0, #0xFF
    add     r1, sp, #168
9:  cmp     r7, r8
    bhs     10f
    strb    r0, [r1, r7]
    adds    r7, r7, #1
    b       9b
10: ldr     r0, [sp, #8]            /* ctx */
    ldr     r1, [sp, #72]           /* flash_off */
    add     r2, sp, #168
    mov     r3, r8
    ldr     r12, [sp, #4]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Lobds_fl_err

.Lobds_ok:
    movs    r0, #OTA_ERR_OK
    add     sp, sp, #428
    pop     {r4-r11, pc}
.Lobds_bad_img:
    movs    r0, #OTA_ERR_BAD_IMAGE
    add     sp, sp, #428
    pop     {r4-r11, pc}
.Lobds_fl_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    add     sp, sp, #428
    pop     {r4-r11, pc}
    .size ota_bsdiff_stream_slot0, . - ota_bsdiff_stream_slot0
    .ltorg

    .thumb_func
    .type ota_write_u16, %function
ota_write_u16:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8
    strb    r2, [r0, #1]
    bx      lr
    .size ota_write_u16, . - ota_write_u16

    .thumb_func
    .type ota_write_u32, %function
ota_write_u32:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8
    strb    r2, [r0, #1]
    lsrs    r2, r1, #16
    strb    r2, [r0, #2]
    lsrs    r2, r1, #24
    strb    r2, [r0, #3]
    bx      lr
    .size ota_write_u32, . - ota_write_u32

    .thumb_func
    .type ota_memeq, %function
ota_memeq:
    push    {r4, lr}
    movs    r3, #0
1:
    cbz     r2, 2f
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       1b
2:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size ota_memeq, . - ota_memeq

/* Hash [0..len) of running firmware via vt->read_running -> out32. Returns 1=ok, 0=err */
    .thumb_func
    .type ota_hash_running, %function
ota_hash_running:
    push    {r4-r8, lr}
    /* r0=vt, r1=ctx, r2=len, r3=out32 */
    /* Stack: [sp..sp+107] sha256_ctx (108B), [sp+108..sp+363] buf (256B) -> 368B (24+368=392, 8B) */
    sub     sp, sp, #368
    mov     r4, r0                  /* vt */
    mov     r5, r1                  /* ctx */
    mov     r6, r2                  /* len */
    mov     r7, r3                  /* out32 */

    ldr     r0, [r4, #VT_READ_RUNNING]
    cbz     r0, .Lhr_err

    mov     r0, sp
    bl      mc_sha256_init

    movs    r8, #0                  /* off */
.Lhr_loop:
    cmp     r8, r6
    bhs     .Lhr_fin
    subs    r3, r6, r8
    cmp     r3, #256
    it      hi
    movhi   r3, #256                /* chunk */
    mov     r0, r5                  /* ctx */
    mov     r1, r8                  /* off */
    add     r2, sp, #108            /* buf */
    push    {r3, r12}
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    pop     {r3, r12}
    cbz     r0, .Lhr_err

    mov     r0, sp
    add     r1, sp, #108
    mov     r2, r3
    push    {r3, r12}
    bl      mc_sha256_update
    pop     {r3, r12}
    adds    r8, r8, r3
    b       .Lhr_loop

.Lhr_fin:
    mov     r0, sp
    mov     r1, r7
    bl      mc_sha256_final
    movs    r0, #1
    b       .Lhr_ret
.Lhr_err:
    movs    r0, #0
.Lhr_ret:
    add     sp, sp, #368
    pop     {r4-r8, pc}
    .size ota_hash_running, . - ota_hash_running

/* Discover running image length & hash [0..len) -> out32.
 * u32 ota_probe_running(const OtaTargetVtable *vt, void *ctx, u32 run_cap, u8 *out32) -> len (0 if none)
 *   - format == 0 (NRF): scans [0..run_cap-64] at 4B steps for "MCRS-NRF" trailer matching
 *     app_len == off, load == vt->nrf_load, chip == vt->nrf_chip; hashes [0..off+64).
 *   - format != 0 (ESP): parses 0xE9 header + segment lengths -> hashes [0..img_len). */
    .thumb_func
    .type ota_probe_running, %function
ota_probe_running:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #68             /* sp+0..63: 64B trailer/hdr buf; 36+68=104 (8B aligned) */
    mov     r4, r0                  /* vt */
    mov     r5, r1                  /* ctx */
    mov     r6, r2                  /* run_cap */
    mov     r7, r3                  /* out32 */

    ldr     r0, [r4, #VT_READ_RUNNING]
    cmp     r0, #0
    beq     .Lpr_none
    cmp     r6, #64
    blo     .Lpr_none

    movs    r8, #0                  /* fmt = 0 (NRF default) */
    ldr     r12, [r4, #VT_GET_FORMAT]
    cmp     r12, #0
    beq     1f
    mov     r0, r5
    blx     r12
    mov     r8, r0
1:
    cmp     r8, #0
    bne     .Lpr_esp

    /* NRF: scan at 4-byte steps for "MCRS-NRF" trailer */
    subs    r9, r6, #64             /* max_off */
    movs    r10, #0                 /* off */
.Lpr_nrf_scan:
    cmp     r10, r9
    bhi     .Lpr_none
    mov     r0, r5
    mov     r1, r10
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none

    ldr     r0, [sp, #0]
    ldr     r1, =0x5352434D         /* "MCRS" LE */
    cmp     r0, r1
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #4]
    ldr     r1, =0x46524E2D         /* "-NRF" LE */
    cmp     r0, r1
    bne     .Lpr_nrf_next

    /* Matched magic! Read full 64B trailer at off */
    mov     r0, r5
    mov     r1, r10
    mov     r2, sp
    movs    r3, #64
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none

    ldr     r0, [sp, #8]            /* app_len */
    cmp     r0, r10
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #12]           /* load_addr */
    ldr     r1, [r4, #VT_NRF_LOAD]
    cmp     r0, r1
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #16]           /* chip_id */
    ldr     r1, [r4, #VT_NRF_CHIP]
    cmp     r0, r1
    bne     .Lpr_nrf_next

    adds    r11, r10, #64           /* total running image len */
    b       .Lpr_do_hash

.Lpr_nrf_next:
    adds    r10, r10, #4
    b       .Lpr_nrf_scan

.Lpr_esp:
    mov     r0, r5
    movs    r1, #0
    mov     r2, sp
    movs    r3, #24
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none
    ldrb    r0, [sp, #0]
    cmp     r0, #OTA_ESP_IMAGE_MAGIC
    bne     .Lpr_none
    ldrb    r9, [sp, #1]            /* seg_count */
    ldrb    r10, [sp, #23]          /* hash_appended */
    movs    r11, #24                /* off */
.Lpr_esp_seg:
    cmp     r9, #0
    beq     .Lpr_esp_done
    adds    r0, r11, #8
    cmp     r0, r6
    bhi     .Lpr_none
    mov     r0, r5
    mov     r1, r11
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none
    ldr     r0, [sp, #4]            /* seg_len */
    adds    r11, r11, #8
    subs    r1, r6, r11
    cmp     r0, r1
    bhi     .Lpr_none
    add     r11, r11, r0
    subs    r9, r9, #1
    b       .Lpr_esp_seg
.Lpr_esp_done:
    lsrs    r11, r11, #4
    adds    r11, r11, #1
    lsls    r11, r11, #4
    cmp     r10, #1
    it      eq
    addeq   r11, r11, #32
    cmp     r11, r6
    bhi     .Lpr_none

.Lpr_do_hash:
    mov     r0, r4
    mov     r1, r5
    mov     r2, r11
    mov     r3, r7
    bl      ota_hash_running
    cbz     r0, .Lpr_none
    mov     r0, r11
    add     sp, sp, #68
    pop     {r4-r11, pc}

.Lpr_none:
    movs    r0, #0
    add     sp, sp, #68
    pop     {r4-r11, pc}
    .ltorg
    .size ota_probe_running, . - ota_probe_running

/* ============================================================================
 * void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 * ============================================================================ */
    .section .text.mc_ota_init, "ax", %progbits
    .global mc_ota_init
    .thumb_func
    .type mc_ota_init, %function
mc_ota_init:
    push    {r4, lr}
    movs    r3, #0
    movs    r4, #0
.Loi_zero:
    str     r3, [r0, r4]
    adds    r4, r4, #4
    cmp     r4, #OS_STRUCT_SIZE
    blo     .Loi_zero
    str     r1, [r0, #OS_VT]
    str     r2, [r0, #OS_CTX]
    movs    r3, #MCRS_META_BOARD
    strb    r3, [r0, #OS_BOARD]
    movs    r3, #MCRS_META_ROLE
    strb    r3, [r0, #OS_ROLE]
    movs    r3, #0
    ldr     r4, =g_ui_ota_state;    str  r3, [r4]
    ldr     r4, =g_ui_ota_decision; str  r3, [r4]
    ldr     r4, =g_ui_ota_done;     str  r3, [r4]
    ldr     r4, =g_ui_ota_total;    str  r3, [r4]
    ldr     r4, =g_ui_ota_err;      str  r3, [r4]
    ldr     r4, =g_ui_ota_ver;      strb r3, [r4]
    pop     {r4, pc}
    .size mc_ota_init, . - mc_ota_init

/* ============================================================================
 * Session ownership helpers (#47: retain pull session ownership through commit)
 *   u32 mc_ota_claim_owner(OtaSession *s) -> session_gen (or 0 if inactive)
 *   u32 mc_ota_owns_session(const OtaSession *s, u32 expected_gen) -> 1 or 0
 * ============================================================================ */
    .section .text.mc_ota_owner, "ax", %progbits
    .global mc_ota_claim_owner
    .thumb_func
    .type mc_ota_claim_owner, %function
mc_ota_claim_owner:
    ldr     r1, [r0, #OS_STATE]
    cmp     r1, #1
    bne     1f
    ldr     r1, [r0, #OS_SESSION_GEN]
    str     r1, [r0, #OS_OWNER_ID]
    mov     r0, r1
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_ota_claim_owner, . - mc_ota_claim_owner

    .global mc_ota_owns_session
    .thumb_func
    .type mc_ota_owns_session, %function
mc_ota_owns_session:
    cbz     r1, 1f
    ldr     r2, [r0, #OS_STATE]
    cmp     r2, #1
    bne     1f
    ldr     r2, [r0, #OS_SESSION_GEN]
    cmp     r2, r1
    bne     1f
    ldr     r2, [r0, #OS_OWNER_ID]
    cmp     r2, r1
    bne     1f
    movs    r0, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_ota_owns_session, . - mc_ota_owns_session

/* ============================================================================
 * Internal: u32 ota_verify_image(OtaSession *s, u32 image_len) -> OTA_ERR_*
 *   Verifies slot [0..image_len) against MCRS-NRF trailer (format==0) or
 *   ESP32 header 0xE9 + chip_id (format!=0) + SHA-256 against expected_sha256.
 *
 *   Stack layout (600 bytes + 36 saved = 636 -> use 604 so 604+36=640, 8B):
 *     [sp + 0..107]    whole_sha_ctx (108B)
 *     [sp + 108..215]  inner_sha_ctx (108B: app for NRF, body for ESP)
 *     [sp + 216..471]  chunk_buf (256B)
 *     [sp + 472..535]  trailer_or_hdr (64B)
 *     [sp + 536..567]  hash_a (32B)
 *     [sp + 568..599]  hash_b (32B)
 * ============================================================================ */
    .equ VI_WHOLE_CTX,      0
    .equ VI_INNER_CTX,      108
    .equ VI_BUF,            216
    .equ VI_META,           472
    .equ VI_HASH_A,         536
    .equ VI_HASH_B,         568
    .equ VI_FRAME_SIZE,     604

    .section .text.ota_verify_image, "ax", %progbits
    .thumb_func
    .type ota_verify_image, %function
ota_verify_image:
    push    {r4-r11, lr}
    sub     sp, sp, #VI_FRAME_SIZE

    mov     r4, r0                  /* s */
    mov     r5, r1                  /* image_len */
    ldr     r6, [r4, #OS_VT]        /* vt */
    ldr     r7, [r4, #OS_CTX]       /* ctx */

    cmp     r5, #64
    blo     .Lvi_bad_image

    /* Query target image format: 0 = NRF, else ESP chip_id */
    movs    r8, #0
    ldr     r12, [r6, #VT_GET_FORMAT]
    cmp     r12, #0
    beq     .Lvi_chk_nrf
    mov     r0, r7
    blx     r12
    mov     r8, r0
    cmp     r8, #0
    bne     .Lvi_chk_esp

/* ---- nRF52840 MCRS-NRF 64-byte trailer verification ---- */
.Lvi_chk_nrf:
    subs    r9, r5, #OTA_NRF_TRAILER_LEN /* app_len */
    /* Read 64-byte trailer from slot offset app_len */
    mov     r0, r7
    mov     r1, r9
    add     r2, sp, #VI_META
    movs    r3, #OTA_NRF_TRAILER_LEN
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Check magic "MCRS-NRF" */
    add     r0, sp, #VI_META
    ldr     r1, =.Lnrf_trailer_magic
    movs    r2, #8
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_bad_image

    /* Check trailer.app_len == app_len, load == vt->nrf_load, chip == vt->nrf_chip */
    add     r0, sp, #(VI_META + 8)
    bl      ota_read_u32
    cmp     r0, r9
    bne     .Lvi_bad_image

    add     r0, sp, #(VI_META + 12)
    bl      ota_read_u32
    ldr     r1, [r6, #VT_NRF_LOAD]
    cmp     r0, r1
    bne     .Lvi_bad_image

    add     r0, sp, #(VI_META + 16)
    bl      ota_read_u32
    ldr     r1, [r6, #VT_NRF_CHIP]
    cmp     r0, r1
    bne     .Lvi_bad_image

    /* Hash whole[0..image_len) and app[0..app_len) */
    add     r0, sp, #VI_WHOLE_CTX
    bl      mc_sha256_init
    add     r0, sp, #VI_INNER_CTX
    bl      mc_sha256_init

    movs    r10, #0                 /* off */
.Lvi_nrf_loop:
    cmp     r10, r5
    bhs     .Lvi_nrf_fin
    subs    r11, r5, r10
    cmp     r11, #256
    it      hi
    movhi   r11, #256

    mov     r0, r7
    mov     r1, r10
    add     r2, sp, #VI_BUF
    mov     r3, r11
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_BUF
    mov     r2, r11
    bl      mc_sha256_update

    /* Update app hash for portion below app_len (r9) */
    cmp     r10, r9
    bhs     .Lvi_nrf_next
    subs    r2, r9, r10
    cmp     r2, r11
    it      hi
    movhi   r2, r11
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_BUF
    bl      mc_sha256_update

.Lvi_nrf_next:
    adds    r10, r10, r11
    b       .Lvi_nrf_loop

.Lvi_nrf_fin:
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_HASH_A
    bl      mc_sha256_final

    /* Verify app_sha == trailer[32..64] */
    add     r0, sp, #VI_HASH_A
    add     r1, sp, #(VI_META + 32)
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_hash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_HASH_B
    bl      mc_sha256_final

    /* Verify whole_sha == s->expected_sha256 */
    add     r0, sp, #VI_HASH_B
    adds    r1, r4, #OS_EXP_SHA256
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_hash_err
    movs    r0, #OTA_ERR_OK
    b       .Lvi_ret

/* ---- ESP32-S3 / ESP32-C6 Image Verification (0xE9 + chip_id + SHA-256) ---- */
.Lvi_chk_esp:
    /* Read 24-byte ESP header at offset 0 */
    mov     r0, r7
    movs    r1, #0
    add     r2, sp, #VI_META
    movs    r3, #24
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Check magic 0xE9 and chip_id at +12..13 */
    add     r0, sp, #VI_META
    ldrb    r1, [r0, #0]
    cmp     r1, #OTA_ESP_IMAGE_MAGIC
    bne     .Lvi_bad_image
    adds    r0, r0, #12
    bl      ota_read_u16
    cmp     r0, r8
    bne     .Lvi_bad_image

    /* Read last 32 bytes into VI_META+32 (appended hash) */
    subs    r9, r5, #32             /* body_len */
    mov     r0, r7
    mov     r1, r9
    add     r2, sp, #(VI_META + 32)
    movs    r3, #32
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Stream whole[0..image_len) and body[0..body_len) */
    add     r0, sp, #VI_WHOLE_CTX
    bl      mc_sha256_init
    add     r0, sp, #VI_INNER_CTX
    bl      mc_sha256_init

    movs    r10, #0
.Lvi_esp_loop:
    cmp     r10, r5
    bhs     .Lvi_esp_fin
    subs    r11, r5, r10
    cmp     r11, #256
    it      hi
    movhi   r11, #256

    mov     r0, r7
    mov     r1, r10
    add     r2, sp, #VI_BUF
    mov     r3, r11
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_BUF
    mov     r2, r11
    bl      mc_sha256_update

    cmp     r10, r9
    bhs     .Lvi_esp_next
    subs    r2, r9, r10
    cmp     r2, r11
    it      hi
    movhi   r2, r11
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_BUF
    bl      mc_sha256_update
.Lvi_esp_next:
    adds    r10, r10, r11
    b       .Lvi_esp_loop

.Lvi_esp_fin:
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_HASH_A
    bl      mc_sha256_final

    /* If header[23] == 1 (hash_appended), verify body_sha == last32 */
    add     r0, sp, #VI_META
    ldrb    r1, [r0, #23]
    cmp     r1, #1
    bne     .Lvi_esp_whole
    add     r0, sp, #VI_HASH_A
    add     r1, sp, #(VI_META + 32)
    movs    r2, #32
    bl      ota_memeq
    cbz     r0, .Lvi_hash_err

.Lvi_esp_whole:
    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_HASH_B
    bl      mc_sha256_final

    add     r0, sp, #VI_HASH_B
    adds    r1, r4, #OS_EXP_SHA256
    movs    r2, #32
    bl      ota_memeq
    cbz     r0, .Lvi_hash_err
    movs    r0, #OTA_ERR_OK
    b       .Lvi_ret

.Lvi_flash_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    b       .Lvi_ret
.Lvi_hash_err:
    movs    r0, #OTA_ERR_HASH_MISMATCH
    b       .Lvi_ret
.Lvi_bad_image:
    movs    r0, #OTA_ERR_BAD_IMAGE
.Lvi_ret:
    add     sp, sp, #VI_FRAME_SIZE
    pop     {r4-r11, pc}
    .size ota_verify_image, . - ota_verify_image

/* ============================================================================
 * u32 mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                       u8 *out, u32 out_cap) -> u32 out_len
 *   r0=s, r1=req_type (0xF0..0xF6), r2=in, r3=in_len, [sp,#0]=out, [sp,#4]=out_cap
 * ============================================================================ */
    .section .text.mc_ota_handle_req, "ax", %progbits
    .global mc_ota_handle_req
    .thumb_func
    .type mc_ota_handle_req, %function
mc_ota_handle_req:
    push    {r4-r11, lr}
    /* Saved 9 regs = 36B: out=[sp,#36], out_cap=[sp,#40] */
    ldr     r8, [sp, #36]           /* out */
    ldr     r9, [sp, #40]           /* out_cap */
    /* Local frame: 204 bytes (36 + 204 = 240, 8B aligned):
     *   [sp + 0..7]     outgoing stack args
     *   [sp + 8..39]    sha_tmp[32]
     *   [sp + 40..199]  pad_chunk[160] (for word-aligned last chunk padding)
     *   [sp + 200]      req_type
     */
    sub     sp, sp, #204

    mov     r4, r0                  /* s */
    str     r1, [sp, #200]          /* req_type */
    mov     r5, r2                  /* in */
    mov     r6, r3                  /* in_len */

    /* Increment request counter */
    ldr     r0, [r4, #OS_REQUESTS]
    adds    r0, r0, #1
    str     r0, [r4, #OS_REQUESTS]

    /* Dispatch by req_type */
    cmp     r1, #REQ_TYPE_OTA_BEGIN
    beq     .Lreq_begin
    cmp     r1, #REQ_TYPE_OTA_DATA
    beq     .Lreq_data
    cmp     r1, #REQ_TYPE_OTA_STATUS
    beq     .Lreq_status
    cmp     r1, #REQ_TYPE_OTA_COMMIT
    beq     .Lreq_commit
    cmp     r1, #REQ_TYPE_OTA_ABORT
    beq     .Lreq_abort
    cmp     r1, #REQ_TYPE_OTA_INFO
    beq     .Lreq_info
    cmp     r1, #REQ_TYPE_OTA_MANIFEST
    beq     .Lreq_manifest
    movs    r0, #0
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_INFO (0xF5)
 *   -> [has_target 1][cap 4][ver... 0][run_len 4][run_sha8 8][board 1][role 1]
 *      [counter 4][roots_cnt 1][owners_cnt 1]
 * ============================================================================ */
.Lreq_info:
    cmp     r9, #37
    blo     .Lreq_ret_zero
    mov     r7, r8                  /* write cursor */

    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    strb    r0, [r7], #1            /* has_target */

    /* capacity */
    movs    r1, #0
    cmp     r10, #0
    beq     .Linfo_cap_w
    ldr     r12, [r10, #VT_CAPACITY]
    cmp     r12, #0
    beq     .Linfo_cap_w
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    mov     r1, r0
.Linfo_cap_w:
    mov     r0, r7
    bl      ota_write_u32
    adds    r7, r7, #4

    /* version string "v1.18.0-asm\0" */
    ldr     r0, =.Lota_ver_str
    movs    r1, #OTA_VER_STR_LEN
.Linfo_ver_cp:
    ldrb    r2, [r0], #1
    strb    r2, [r7], #1
    subs    r1, r1, #1
    bne     .Linfo_ver_cp

    /* running_len + running_sha256[0..8] */
    movs    r11, #0                 /* running_len */
    movs    r0, #0
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    cmp     r10, #0
    beq     .Linfo_run_w
    ldr     r12, [r10, #VT_RUNNING_CAP]
    cmp     r12, #0
    beq     .Linfo_run_w
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    mov     r11, r0
    cmp     r11, #0
    beq     .Linfo_run_w
    mov     r0, r10
    ldr     r1, [r4, #OS_CTX]
    mov     r2, r11
    add     r3, sp, #8
    bl      ota_probe_running
    mov     r11, r0
    cmp     r11, #0
    bne     .Linfo_run_w
    str     r11, [sp, #8]
    str     r11, [sp, #12]
.Linfo_run_w:
    mov     r0, r7
    mov     r1, r11
    bl      ota_write_u32
    adds    r7, r7, #4

    add     r0, sp, #8
    movs    r1, #8
.Linfo_sha8_cp:
    ldrb    r2, [r0], #1
    strb    r2, [r7], #1
    subs    r1, r1, #1
    bne     .Linfo_sha8_cp

    /* board, role, counter */
    ldrb    r0, [r4, #OS_BOARD]
    strb    r0, [r7], #1
    ldrb    r0, [r4, #OS_ROLE]
    strb    r0, [r7], #1
    mov     r0, r7
    ldr     r1, [r4, #OS_COUNTER]
    bl      ota_write_u32
    adds    r7, r7, #4

    /* pinned roots_count, owners_count */
    movs    r0, #0
    movs    r1, #0
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Linfo_pol_w
    ldr     r0, [r2, #RP_OFF_ROOTS_CNT]
    ldr     r1, [r2, #RP_OFF_OWNERS_CNT]
.Linfo_pol_w:
    strb    r0, [r7], #1
    strb    r1, [r7], #1

    subs    r0, r7, r8              /* out_len = 37 */
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_MANIFEST (0xF6)
 *   in: [offset u16][total u16][len u8][piece...] -> [status u8][received u16]
 * ============================================================================ */
.Lreq_manifest:
    cmp     r9, #3
    blo     .Lreq_ret_zero

    /* Already committed? */
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lman_open
    movs    r0, #OTA_ERR_INSTALLED
    strb    r0, [r8, #0]
    movs    r0, #0
    strb    r0, [r8, #1]
    strb    r0, [r8, #2]
    movs    r0, #3
    b       .Lreq_ret

.Lman_open:
    cmp     r6, #5
    blo     .Lman_bad_params
    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0                  /* offset */
    adds    r0, r5, #2
    bl      ota_read_u16
    mov     r10, r0                 /* total */
    ldrb    r11, [r5, #4]           /* piece len */

    cbnz    r7, .Lman_cont
    /* offset == 0: reset envelope buffer & accepted release */
    movs    r0, #0
    strh    r0, [r4, #OS_ENV_LEN]
    strh    r10, [r4, #OS_ENV_TOTAL]
    strb    r0, [r4, #OS_HAS_RELEASE]

.Lman_cont:
    /* Validate total in 1..=OTA_MAX_ENVELOPE (1024) */
    cmp     r10, #0
    beq     .Lman_bad_params
    cmp     r10, #OTA_MAX_ENVELOPE
    bhi     .Lman_bad_params

    /* Append piece if in-order and fits */
    ldrh    r0, [r4, #OS_ENV_LEN]
    cmp     r7, r0
    bne     .Lman_chk_done
    adds    r1, r7, r11
    cmp     r1, r10
    bhi     .Lman_chk_done
    adds    r2, r11, #5
    cmp     r2, r6
    bhi     .Lman_chk_done

    adds    r1, r4, #OS_ENV_BUF
    adds    r1, r1, r0
    adds    r2, r5, #5
    mov     r3, r11
.Lman_cp:
    cbz     r3, .Lman_cp_done
    ldrb    r12, [r2], #1
    strb    r12, [r1], #1
    subs    r3, r3, #1
    b       .Lman_cp
.Lman_cp_done:
    adds    r0, r0, r11
    strh    r0, [r4, #OS_ENV_LEN]

.Lman_chk_done:
    ldrh    r7, [r4, #OS_ENV_LEN]
    cmp     r7, r10
    blo     .Lman_reply_ok

    /* Full envelope received: verify structure + exact length + signatures */
    adds    r0, r4, #OS_ENV_BUF
    mov     r1, r10
    adds    r2, r4, #OS_MANIFEST
    bl      mc_release_parse_manifest
    cmp     r0, #0
    beq     .Lman_bad_man

    /* Check exact wire length: mlen + 1 + n * 96 == total */
    ldr     r0, [r4, #(OS_MANIFEST + RM_OFF_WIRE_LEN)]
    cmp     r0, r10
    bhs     .Lman_bad_man
    adds    r1, r4, #OS_ENV_BUF
    ldrb    r2, [r1, r0]            /* n */
    cmp     r2, #MCFW_MAX_SIGNATURES
    bhi     .Lman_bad_man
    movs    r3, #96
    mul     r2, r2, r3
    adds    r2, r2, #1
    adds    r2, r2, r0
    cmp     r2, r10
    bne     .Lman_bad_man

    /* If policy with pinned roots exists, run full Ed25519 envelope verify */
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Lman_accept
    ldr     r3, [r2, #RP_OFF_ROOTS_CNT]
    cbz     r3, .Lman_accept

    adds    r0, r4, #OS_ENV_BUF
    mov     r1, r10
    /* r2 = policy */
    adds    r3, r4, #OS_MANIFEST
    bl      mc_release_verify_envelope
    cbz     r0, .Lman_accept
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    b       .Lman_reply_code

.Lman_accept:
    movs    r0, #1
    strb    r0, [r4, #OS_HAS_RELEASE]
    /* Copy signed manifest version[32] to g_ui_ota_ver */
    adds    r1, r4, #(OS_MANIFEST + RM_OFF_VERSION)
    ldr     r2, =g_ui_ota_ver
    movs    r3, #0
1:  ldrb    r12, [r1, r3]
    strb    r12, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #31
    blo     1b
    movs    r12, #0
    strb    r12, [r2, #31]
    ldr     r1, [r4, #(OS_MANIFEST + RM_OFF_IMAGE_LEN)]
    ldr     r2, =g_ui_ota_total; str r1, [r2]
    ldr     r2, =g_ui_ota_done;  str r12, [r2]
    ldr     r2, =g_ui_ota_err;   str r12, [r2]
    ldr     r1, =g_ui_ota_prompt_en
    ldr     r1, [r1]
    cbz     r1, .Lman_reply_ok
    ldr     r1, =g_ui_ota_decision
    ldr     r1, [r1]
    cbnz    r1, .Lman_reply_ok
    movs    r1, #OTA_UI_PROMPT
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lman_reply_ok:
    movs    r0, #OTA_ERR_OK
.Lman_reply_code:
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    ldrh    r1, [r4, #OS_ENV_LEN]
    bl      ota_write_u16
    movs    r0, #3
    b       .Lreq_ret
.Lman_bad_man:
    movs    r0, #OTA_ERR_BAD_MANIFEST
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    b       .Lman_reply_code
.Lman_bad_params:
    movs    r0, #OTA_ERR_BAD_PARAMS
    b       .Lman_reply_code

/* ============================================================================
 * REQ_TYPE_OTA_BEGIN (0xF0)
 *   in: [size u32][sha256 32][chunk u16]([flags u8][raw_size u32][base_len u32][base_sha256 32])
 *   out: [status u8][total_chunks u16]
 * ============================================================================ */
.Lreq_begin:
    cmp     r9, #3
    blo     .Lreq_ret_zero

    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lbeg_reset
    movs    r0, #OTA_ERR_INSTALLED
    b       .Lbeg_reply_err

.Lbeg_reset:
    /* Clear any prior session and bump session_gen (#47) */
    movs    r0, #0
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    ldr     r0, [r4, #OS_SESSION_GEN]
    adds    r0, r0, #1
    str     r0, [r4, #OS_SESSION_GEN]

    /* Target present? */
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lbeg_no_target

    /* Minimum 38 bytes: size(4) + sha256(32) + chunk_size(2) */
    cmp     r6, #38
    blo     .Lbeg_bad_params

    mov     r0, r5
    bl      ota_read_u32
    mov     r7, r0                  /* size */

    /* Interactive UI confirmation check (when g_ui_ota_prompt_en != 0 or decision == REJECT) */
    ldr     r1, =g_ui_ota_decision
    ldr     r0, [r1]
    cmp     r0, #OTA_DECISION_REJECT
    bne     .Lbeg_chk_prompt
    movs    r0, #0
    str     r0, [r1]
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lbeg_reply_err_no_ui
.Lbeg_chk_prompt:
    cmp     r0, #OTA_DECISION_ACCEPT
    beq     .Lbeg_prompt_passed
    ldr     r1, =g_ui_ota_prompt_en
    ldr     r1, [r1]
    cbz     r1, .Lbeg_prompt_passed
    ldr     r1, =g_ui_ota_total; str r7, [r1]
    movs    r0, #0
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_PROMPT
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lbeg_reply_err_no_ui
.Lbeg_prompt_passed:

    adds    r0, r5, #36
    bl      ota_read_u16
    mov     r11, r0                 /* chunk_size */
    cmp     r11, #0
    beq     .Lbeg_bad_params
    tst     r11, #3
    bne     .Lbeg_bad_params

    /* Optional flags (+38), raw_size (+39..42) */
    movs    r0, #0
    cmp     r6, #39
    it      hs
    ldrbhs  r0, [r5, #38]
    strb    r0, [r4, #OS_FLAGS]

    mov     r1, r7                  /* image_len = size (raw default) */
    tst     r0, #OTA_FLAG_ZLIB
    beq     .Lbeg_imglen_ok
    cmp     r6, #43
    blo     .Lbeg_bad_params
    adds    r0, r5, #39
    bl      ota_read_u32
    mov     r1, r0                  /* image_len = raw_size */
.Lbeg_imglen_ok:
    str     r1, [r4, #OS_RAW_SIZE]

    /* Signed release policy check (if policy has pinned roots) */
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Lbeg_policy_ok
    ldr     r3, [r2, #RP_OFF_ROOTS_CNT]
    cbz     r3, .Lbeg_policy_ok

    ldrb    r0, [r4, #OS_HAS_RELEASE]
    cmp     r0, #0
    beq     .Lbeg_unsigned
    ldr     r0, [r4, #(OS_MANIFEST + RM_OFF_IMAGE_LEN)]
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r0, r1
    bne     .Lbeg_hash_mismatch
    adds    r0, r4, #(OS_MANIFEST + RM_OFF_SHA256)
    adds    r1, r5, #4              /* begin sha256 */
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lbeg_hash_mismatch

.Lbeg_policy_ok:
    /* Query target capacity */
    ldr     r0, [r4, #OS_CTX]
    ldr     r12, [r10, #VT_CAPACITY]
    blx     r12
    str     r0, [sp, #0]            /* cap */

    ldrb    r2, [r4, #OS_FLAGS]
    tst     r2, #OTA_FLAG_ZLIB
    bne     .Lbeg_zlib_mode

    /* Raw mode: size > 64 && size <= cap */
    cmp     r7, #64
    bls     .Lbeg_bad_params
    cmp     r7, r0
    bhi     .Lbeg_too_large
    movs    r1, #0
    str     r1, [r4, #OS_BASE_OFFSET]
    str     r1, [r4, #OS_BASE_LEN]
    b       .Lbeg_alloc_chunks

.Lbeg_zlib_mode:
    /* Zlib (and optional Delta): size > 0, raw_size > 64 */
    cmp     r7, #0
    beq     .Lbeg_bad_params
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r1, #64
    bls     .Lbeg_bad_params

    /* If DELTA: check base_len + base_sha256 against running image */
    movs    r3, #0
    str     r3, [r4, #OS_BASE_LEN]
    tst     r2, #OTA_FLAG_DELTA
    beq     .Lbeg_zlib_fit
    cmp     r6, #79
    blo     .Lbeg_bad_params
    adds    r0, r5, #43
    bl      ota_read_u32
    str     r0, [r4, #OS_BASE_LEN]
    cmp     r0, #0
    beq     .Lbeg_base_mismatch
    ldr     r12, [r10, #VT_RUNNING_CAP]
    cmp     r12, #0
    beq     .Lbeg_base_mismatch
    push    {r0, r12}
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    pop     {r1, r12}               /* base_len */
    cmp     r1, r0
    bhi     .Lbeg_base_mismatch

    /* Hash running[0..base_len) and compare to in[47..79] */
    mov     r0, r10
    mov     r2, r1                  /* base_len */
    ldr     r1, [r4, #OS_CTX]
    add     r3, sp, #8              /* sha_tmp */
    bl      ota_hash_running
    cmp     r0, #0
    beq     .Lbeg_base_mismatch
    add     r0, sp, #8
    adds    r1, r5, #47
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lbeg_base_mismatch

    /* Save base_sha256 */
    adds    r0, r5, #47
    adds    r1, r4, #OS_BASE_SHA256
    movs    r2, #32
1:  ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b

.Lbeg_zlib_fit:
    /* aligned(size) + aligned(raw_size) <= cap; base_offset = (cap & ~4095) - aligned(size) */
    ldr     r0, [sp, #0]            /* cap */
    movw    r3, #4095
    adds    r1, r7, r3
    bic     r1, r1, r3              /* aligned_size */
    ldr     r2, [r4, #OS_RAW_SIZE]
    adds    r2, r2, r3
    bic     r2, r2, r3              /* aligned_raw */
    adds    r12, r1, r2
    cmp     r12, r0
    bhi     .Lbeg_too_large
    bic     r0, r0, r3
    subs    r0, r0, r1
    str     r0, [r4, #OS_BASE_OFFSET]

.Lbeg_alloc_chunks:
    /* total_chunks = (size + chunk_size - 1) / chunk_size */
    adds    r0, r7, r11
    subs    r0, r0, #1
    udiv    r0, r0, r11             /* total_chunks */
    cmp     r0, #0
    beq     .Lbeg_bad_params
    cmp     r0, #OTA_MAX_CHUNKS
    bhi     .Lbeg_bad_params

    str     r7, [r4, #OS_SIZE]
    str     r11, [r4, #OS_CHUNK_SIZE]
    str     r0, [r4, #OS_TOTAL_CHUNKS]
    movs    r1, #0
    str     r1, [r4, #OS_RECEIVED_CNT]

    /* Copy expected_sha256 from in[4..36] */
    adds    r1, r5, #4
    adds    r2, r4, #OS_EXP_SHA256
    movs    r3, #32
.Lbeg_sha_cp:
    ldrb    r12, [r1], #1
    strb    r12, [r2], #1
    subs    r3, r3, #1
    bne     .Lbeg_sha_cp

    /* Zero rx_bitmap (2048B) and erased_bitmap (128B) */
    movs    r1, #0
    add     r2, r4, #OS_RX_BITMAP
    movw    r3, #(2048 + 128)
.Lbeg_zero_bm:
    str     r1, [r2], #4
    subs    r3, r3, #4
    bne     .Lbeg_zero_bm

    /* Activate session & set owner_id = session_gen */
    movs    r1, #1
    str     r1, [r4, #OS_STATE]
    ldr     r1, [r4, #OS_SESSION_GEN]
    str     r1, [r4, #OS_OWNER_ID]

    /* Update live UI progress globals: state = RECEIVING, total = size, done = 0, err = 0 */
    ldr     r1, =g_ui_ota_total; str r7, [r1]
    movs    r1, #0
    ldr     r2, =g_ui_ota_done;  str r1, [r2]
    ldr     r2, =g_ui_ota_err;   str r1, [r2]
    movs    r1, #OTA_UI_RECEIVING
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    ldr     r2, =g_ui_ota_ver
    ldrb    r1, [r2, #0]
    cbnz    r1, 1f
    movs    r1, #'r'; strb r1, [r2, #0]
    movs    r1, #'a'; strb r1, [r2, #1]
    movs    r1, #'w'; strb r1, [r2, #2]
    movs    r1, #0;   strb r1, [r2, #3]
1:

    /* Reply [OTA_ERR_OK, total_chunks u16 LE] */
    movs    r1, #OTA_ERR_OK
    strb    r1, [r8, #0]
    mov     r1, r0                  /* total_chunks */
    adds    r0, r8, #1
    bl      ota_write_u16
    movs    r0, #3
    b       .Lreq_ret

.Lbeg_no_target:
    movs    r0, #OTA_ERR_NO_TARGET
    b       .Lbeg_reply_err
.Lbeg_too_large:
    movs    r0, #OTA_ERR_TOO_LARGE
    b       .Lbeg_reply_err
.Lbeg_unsigned:
    movs    r0, #OTA_ERR_UNSIGNED
    b       .Lbeg_reply_err
.Lbeg_hash_mismatch:
    movs    r0, #OTA_ERR_HASH_MISMATCH
    b       .Lbeg_reply_err
.Lbeg_base_mismatch:
    movs    r0, #OTA_ERR_BASE_MISMATCH
    b       .Lbeg_reply_err
.Lbeg_bad_params:
    movs    r0, #OTA_ERR_BAD_PARAMS
.Lbeg_reply_err:
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lbeg_reply_err_no_ui:
    strb    r0, [r8, #0]
    movs    r0, #0
    strb    r0, [r8, #1]
    strb    r0, [r8, #2]
    movs    r0, #3
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_DATA (0xF1) — fire-and-forget (returns 0 bytes)
 *   in: [index u16][data...]([crc32 u32] if OTA_FLAG_CRC32)
 * ============================================================================ */
.Lreq_data:
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #1
    bne     .Lreq_ret_zero
    /* Check if user rejected OTA mid-transfer */
    ldr     r1, =g_ui_ota_decision
    ldr     r0, [r1]
    cmp     r0, #OTA_DECISION_REJECT
    bne     1f
    movs    r0, #0
    str     r0, [r1]
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    b       .Lreq_ret_zero
1:
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lreq_ret_zero
    cmp     r6, #2
    blo     .Lreq_ret_zero

    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0                  /* index */
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    cmp     r7, r1
    bhs     .Lreq_ret_zero

    /* offset = index * chunk_size; expected = min(chunk_size, size - offset) */
    ldr     r2, [r4, #OS_CHUNK_SIZE]
    mul     r8, r7, r2              /* offset */
    ldr     r3, [r4, #OS_SIZE]
    subs    r11, r3, r8
    cmp     r11, r2
    it      hi
    movhi   r11, r2                 /* expected_len */

    adds    r0, r11, #2
    cmp     r6, r0
    blo     .Lreq_ret_zero

    /* Optional CRC-32 check over in[0 .. 2 + expected_len] */
    ldrb    r1, [r4, #OS_FLAGS]
    tst     r1, #OTA_FLAG_CRC32
    beq     .Ldat_crc_ok
    adds    r0, r11, #6
    cmp     r6, r0
    blo     .Lreq_ret_zero
    movs    r0, #0
    mov     r1, r5
    adds    r2, r11, #2
    bl      mc_crc32
    mov     r9, r0                  /* computed crc32 */
    adds    r0, r5, #2
    adds    r0, r0, r11
    bl      ota_read_u32
    cmp     r0, r9
    bne     .Lreq_ret_zero          /* CRC mismatch -> drop chunk! */

.Ldat_crc_ok:
    /* Duplicate check in rx_bitmap */
    lsrs    r0, r7, #3
    and     r1, r7, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_RX_BITMAP
    ldrb    r12, [r3, r0]
    tst     r12, r2
    bne     .Lreq_ret_zero          /* already received */

    /* Lazy sector erase for [first_sec .. last_sec] */
    lsrs    r9, r8, #12             /* first_sec = offset >> 12 */
    adds    r0, r8, r11
    subs    r0, r0, #1
    lsrs    r6, r0, #12             /* last_sec */
.Ldat_erase_loop:
    cmp     r9, r6
    bhi     .Ldat_write
    lsrs    r0, r9, #3
    and     r1, r9, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_ERASED_BITMAP
    ldrb    r12, [r3, r0]
    tst     r12, r2
    bne     .Ldat_erase_next
    /* Erase sector at base_offset + (sec << 12) */
    push    {r0-r3}
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    add     r1, r1, r9, lsl #12
    mov     r2, #OTA_SECTOR_SIZE
    ldr     r12, [r10, #VT_ERASE]
    blx     r12
    mov     r12, r0
    pop     {r0-r3}
    cmp     r12, #0
    beq     .Lreq_ret_zero
    ldrb    r12, [r3, r0]
    orr     r12, r12, r2
    strb    r12, [r3, r0]
.Ldat_erase_next:
    adds    r9, r9, #1
    b       .Ldat_erase_loop

.Ldat_write:
    /* Write chunk (word-padded with 0xFF if last chunk not 4B-aligned) */
    adds    r2, r5, #2              /* data ptr */
    mov     r3, r11                 /* write_len */
    tst     r3, #3
    beq     .Ldat_do_write
    cmp     r3, #156
    bhi     .Lreq_ret_zero
    add     r0, sp, #40             /* pad_chunk[160] */
    movs    r1, #0
.Ldat_pad_cp:
    cmp     r1, r11
    bhs     .Ldat_pad_ff
    ldrb    r12, [r2, r1]
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       .Ldat_pad_cp
.Ldat_pad_ff:
    adds    r3, r11, #3
    bic     r3, r3, #3
    movs    r12, #0xFF
.Ldat_pad_fill:
    cmp     r1, r3
    bhs     .Ldat_pad_ready
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       .Ldat_pad_fill
.Ldat_pad_ready:
    add     r2, sp, #40

.Ldat_do_write:
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    adds    r1, r1, r8              /* base_offset + offset */
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lreq_ret_zero

    /* Mark chunk received in rx_bitmap and increment received_count */
    lsrs    r0, r7, #3
    and     r1, r7, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_RX_BITMAP
    ldrb    r12, [r3, r0]
    orr     r12, r12, r2
    strb    r12, [r3, r0]
    ldr     r0, [r4, #OS_RECEIVED_CNT]
    adds    r0, r0, #1
    str     r0, [r4, #OS_RECEIVED_CNT]
    ldr     r1, [r4, #OS_CHUNK_SIZE]
    mul     r0, r0, r1
    ldr     r1, [r4, #OS_SIZE]
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_RECEIVING
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    b       .Lreq_ret_zero

/* ============================================================================
 * REQ_TYPE_OTA_STATUS (0xF2)
 *   in: [from u16] -> [status 1][received u16][total u16][n 1][missing u16 x n]
 * ============================================================================ */
.Lreq_status:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #1
    beq     .Lst_active
    movs    r0, #OTA_ERR_NO_SESSION
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

.Lst_active:
    cmp     r9, #6
    blo     .Lreq_ret_zero
    movs    r7, #0                  /* from */
    cmp     r6, #2
    blo     .Lst_hdr
    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0
.Lst_hdr:
    movs    r0, #OTA_ERR_OK
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    ldr     r1, [r4, #OS_RECEIVED_CNT]
    bl      ota_write_u16
    adds    r0, r8, #3
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    bl      ota_write_u16

    movs    r10, #0                 /* n = 0 */
    ldr     r11, [r4, #OS_TOTAL_CHUNKS]
    adds    r5, r8, #6              /* missing write ptr */
    add     r6, r4, #OS_RX_BITMAP

.Lst_scan:
    cmp     r7, r11
    bhs     .Lst_done
    cmp     r10, #OTA_MAX_MISSING
    bhs     .Lst_done
    /* Check out_cap room for 2 more bytes */
    adds    r0, r5, #2
    subs    r0, r0, r8
    cmp     r0, r9
    bhi     .Lst_done

    lsrs    r0, r7, #3
    and     r1, r7, #7
    ldrb    r2, [r6, r0]
    lsr     r2, r2, r1
    tst     r2, #1
    bne     .Lst_next
    mov     r0, r5
    mov     r1, r7
    bl      ota_write_u16
    adds    r5, r5, #2
    adds    r10, r10, #1
.Lst_next:
    adds    r7, r7, #1
    b       .Lst_scan

.Lst_done:
    strb    r10, [r8, #5]           /* n */
    subs    r0, r5, r8              /* 6 + 2 * n */
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_COMMIT (0xF3)
 *   in: [flags u8 (optional; bit0 = OTA_COMMIT_ALLOW_NO_ROLLBACK)]
 *   out: [status u8]
 * ============================================================================ */
.Lreq_commit:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lcm_chk_act
    movs    r0, #OTA_ERR_INSTALLED
    b       .Lcm_reply
.Lcm_chk_act:
    cmp     r0, #1
    bne     .Lcm_no_sess
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lcm_no_target

    /* All chunks received? */
    ldr     r0, [r4, #OS_RECEIVED_CNT]
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    cmp     r0, r1
    bne     .Lcm_incomplete

    /* Transition UI to OTA_UI_VERIFYING */
    ldr     r0, [r4, #OS_SIZE]
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_VERIFYING
    ldr     r1, =g_ui_ota_state; str r0, [r1]

    /* Parse optional allow_no_rollback flag (#25) */
    movs    r7, #0
    cbz     r6, .Lcm_chk_zlib
    ldrb    r0, [r5, #0]
    and     r7, r0, #OTA_COMMIT_ALLOW_NO_ROLLBACK

.Lcm_chk_zlib:
    ldrb    r0, [r4, #OS_FLAGS]
    tst     r0, #OTA_FLAG_ZLIB
    beq     .Lcm_verify

    /* Locate scratch buffer (external if provided, else static 16KB .bss) */
    ldr     r5, [r4, #OS_SCRATCH_BUF]
    ldr     r6, [r4, #OS_SCRATCH_CAP]
    cbnz    r5, .Lcm_buf_ok
    ldr     r5, =.Lota_work_buf
    movw    r6, #OTA_WORK_CAP
.Lcm_buf_ok:

    /* Read compressed bytes from slot base_offset into scratch[0..size] */
    ldr     r11, [r4, #OS_SIZE]
    adds    r1, r11, #3
    bic     r1, r1, #3              /* aligned comp_size */
    cmp     r1, r6
    bhi     .Lcm_too_large

    push    {r1, r12}
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    mov     r2, r5
    mov     r3, r11
    ldr     r12, [r10, #VT_READ]
    blx     r12
    pop     {r1, r12}
    cmp     r0, #0
    beq     .Lcm_flash_err

    ldrb    r0, [r4, #OS_FLAGS]
    tst     r0, #OTA_FLAG_DELTA
    bne     .Lcm_zlib_delta

    /* --- ZLIB-only decompress into scratch + aligned(size) --- */
    ldr     r3, [r4, #OS_RAW_SIZE]
    adds    r2, r1, r3
    cmp     r2, r6
    bhi     .Lcm_too_large

    adds    r2, r5, r1              /* decomp_out */
    push    {r2, r12}
    mov     r0, r5                  /* comp_in */
    mov     r1, r11                 /* comp_len */
    /* r2 = decomp_out, r3 = raw_size */
    bl      mc_zlib_decompress
    pop     {r2, r12}
    ldr     r3, [r4, #OS_RAW_SIZE]
    cmp     r0, r3
    bne     .Lcm_bad_image
    mov     r5, r2                  /* final image ptr */
    b       .Lcm_write_final

.Lcm_zlib_delta:
    /* --- ZLIB + bsdiff delta (zero-extra-RAM streaming reconstruction) ---
     * Step 1: inflate comp_buf (r5[0..r11], aligned r1) into r5 + r1 (cap = r6 - r1)
     * Step 2: stream bsdiff40 / raw bsdiff directly into staging flash [0..raw_size) */
    cmp     r1, r6
    bhs     .Lcm_too_large
    subs    r3, r6, r1              /* inflate_cap */
    adds    r2, r5, r1              /* patch_buf */
    push    {r2, r12}
    mov     r0, r5
    mov     r1, r11
    bl      mc_zlib_decompress
    pop     {r2, r12}
    cmp     r0, #0
    blt     .Lcm_bad_image

    mov     r1, r2                  /* patch_buf */
    mov     r2, r0                  /* patch_len */
    mov     r0, r4                  /* OtaSession *s */
    bl      ota_bsdiff_stream_slot0
    cmp     r0, #OTA_ERR_OK
    bne     .Lcm_reply
    b       .Lcm_verify

.Lcm_write_final:
    /* Erase sectors [0, align4096(raw_size)) and write image to slot offset 0 */
    ldr     r3, [r4, #OS_RAW_SIZE]
    movw    r1, #4095
    adds    r2, r3, r1
    bic     r2, r2, r1              /* erase_len */
    ldr     r0, [r4, #OS_CTX]
    movs    r1, #0
    ldr     r12, [r10, #VT_ERASE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err

    /* Pad tail to 4-byte multiple if needed and write in whole words */
    ldr     r3, [r4, #OS_RAW_SIZE]
    bic     r11, r3, #3             /* aligned prefix */
    cmp     r11, #0
    beq     .Lcm_wr_tail
    ldr     r0, [r4, #OS_CTX]
    movs    r1, #0
    mov     r2, r5
    mov     r3, r11
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err
.Lcm_wr_tail:
    ldr     r3, [r4, #OS_RAW_SIZE]
    subs    r2, r3, r11             /* rem = 0..3 */
    cbz     r2, .Lcm_verify
    mvn     r0, #0
    str     r0, [sp, #40]           /* 0xFFFFFFFF */
    movs    r1, #0
1:  adds    r12, r11, r1
    ldrb    r0, [r5, r12]
    add     r12, sp, #40
    strb    r0, [r12, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     1b
    ldr     r0, [r4, #OS_CTX]
    mov     r1, r11
    add     r2, sp, #40
    movs    r3, #4
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err

.Lcm_verify:
    /* Verify image in slot [0..raw_size) */
    mov     r0, r4
    ldr     r1, [r4, #OS_RAW_SIZE]
    bl      ota_verify_image
    cmp     r0, #0
    bne     .Lcm_reply

    /* Call vt->activate_with(ctx, raw_size, allow_no_rollback) */
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_RAW_SIZE]
    mov     r2, r7                  /* allow_no_rollback */
    ldr     r12, [r10, #VT_ACTIVATE_WITH]
    blx     r12
    cmp     r0, #OTA_ERR_OK
    bne     .Lcm_reply              /* Keep session alive on NoRollbackSpace (#25/#47)! */

    /* Committed successfully! Transition to committed state, bump gen, clear owner */
    movs    r1, #2
    str     r1, [r4, #OS_STATE]
    movs    r1, #0
    str     r1, [r4, #OS_OWNER_ID]
    strb    r1, [r4, #OS_HAS_RELEASE]
    ldr     r2, =g_ui_ota_err;      str r1, [r2]
    ldr     r2, =g_ui_ota_decision; str r1, [r2]
    movs    r1, #OTA_UI_READY
    ldr     r2, =g_ui_ota_state;    str r1, [r2]
    ldr     r1, [r4, #OS_SESSION_GEN]
    adds    r1, r1, #1
    str     r1, [r4, #OS_SESSION_GEN]
    b       .Lcm_reply_ok

.Lcm_no_sess:
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lcm_reply
.Lcm_no_target:
    movs    r0, #OTA_ERR_NO_TARGET
    b       .Lcm_reply
.Lcm_incomplete:
    movs    r0, #OTA_ERR_INCOMPLETE
    b       .Lcm_reply
.Lcm_too_large:
    movs    r0, #OTA_ERR_TOO_LARGE
    b       .Lcm_reply
.Lcm_flash_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    b       .Lcm_reply
.Lcm_bad_image:
    movs    r0, #OTA_ERR_BAD_IMAGE
.Lcm_reply:
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lcm_reply_ok:
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_ABORT (0xF4) -> [0]
 * ============================================================================ */
.Lreq_abort:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2                  /* do not undo committed slot awaiting reboot */
    beq     .Lab_ok
    movs    r0, #0
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    strh    r0, [r4, #OS_ENV_LEN]
    strb    r0, [r4, #OS_HAS_RELEASE]
    ldr     r1, =g_ui_ota_state;    str r0, [r1]
    ldr     r1, =g_ui_ota_done;     str r0, [r1]
    ldr     r1, =g_ui_ota_total;    str r0, [r1]
    ldr     r1, =g_ui_ota_err;      str r0, [r1]
    ldr     r1, =g_ui_ota_decision; str r0, [r1]
    ldr     r0, [r4, #OS_SESSION_GEN]
    adds    r0, r0, #1
    str     r0, [r4, #OS_SESSION_GEN]
.Lab_ok:
    movs    r0, #OTA_ERR_OK
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

.Lreq_ret_zero:
    movs    r0, #0
.Lreq_ret:
    add     sp, sp, #204
    pop     {r4-r11, pc}
    .ltorg
    .size mc_ota_handle_req, . - mc_ota_handle_req

/* ============================================================================
 * u32 mc_fwstate_boot_trial(FwState *st)
 *   3-boot trial rollback FSM (#29, matching firmware/fw-core/src/esp_ota_trial.rs):
 *     - trial_active == 0 -> return 0 (normal)
 *     - trial_active == 2 -> return 2 (rollback already triggered)
 *     - boots >= 3        -> set trial_active=2, flags|=1, return 2 (rollback_triggered!)
 *     - else              -> boots += 1, return 1 (trial_ok)
 * ============================================================================ */
    .section .text.mc_fwstate, "ax", %progbits
    .global mc_fwstate_boot_trial
    .thumb_func
    .type mc_fwstate_boot_trial, %function
mc_fwstate_boot_trial:
    ldrb    r1, [r0, #FW_TRIAL_ACTIVE]
    cbz     r1, .Lfw_normal
    cmp     r1, #2
    beq     .Lfw_rollback
    ldrb    r2, [r0, #FW_BOOTS]
    cmp     r2, #FW_MAX_TRIAL_BOOTS
    bhs     .Lfw_trigger_rb
    adds    r2, r2, #1
    strb    r2, [r0, #FW_BOOTS]
    movs    r0, #1                  /* trial_ok */
    bx      lr
.Lfw_trigger_rb:
    movs    r1, #2
    strb    r1, [r0, #FW_TRIAL_ACTIVE]
    ldr     r2, [r0, #FW_FLAGS]
    orr     r2, r2, #1              /* rollback_selected */
    str     r2, [r0, #FW_FLAGS]
.Lfw_rollback:
    movs    r0, #2                  /* rollback_triggered */
    bx      lr
.Lfw_normal:
    movs    r0, #0                  /* normal */
    bx      lr
    .size mc_fwstate_boot_trial, . - mc_fwstate_boot_trial

/* ============================================================================
 * void mc_fwstate_confirm(FwState *st)
 *   Permanently confirms the running trial firmware.
 * ============================================================================ */
    .global mc_fwstate_confirm
    .thumb_func
    .type mc_fwstate_confirm, %function
mc_fwstate_confirm:
    movs    r1, #0
    strb    r1, [r0, #FW_TRIAL_ACTIVE]
    strb    r1, [r0, #FW_BOOTS]
    ldr     r2, [r0, #FW_FLAGS]
    bic     r2, r2, #1
    str     r2, [r0, #FW_FLAGS]
    bx      lr
    .size mc_fwstate_confirm, . - mc_fwstate_confirm

/* ============================================================================
 * u32 mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 *   Port of crates/meshcore/src/fwshare.rs (#40):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)  (or 8000 when rtt_ms == 0)
 *     for _ in 0..retry_idx: wait = min(wait * 3 / 2, 60000)
 *   For rtt_ms=0: 8000 -> 12000 -> 18000 -> 27000 -> 40500 -> 60000 (s).
 * ============================================================================ */
    .section .text.mc_fwpull_next_backoff_ms, "ax", %progbits
    .global mc_fwpull_next_backoff_ms
    .thumb_func
    .type mc_fwpull_next_backoff_ms, %function
mc_fwpull_next_backoff_ms:
    movw    r2, #8000               /* ANSWER_WAIT_MS */
    movw    r3, #30000              /* MAX_BASE_WAIT_MS */
    cbz     r1, .Lbp_base_ok
    adds    r1, r1, #4000
    /* Saturate on overflow */
    it      cs
    movcs   r1, r3
    cmp     r1, r2
    it      lo
    movlo   r1, r2
    cmp     r1, r3
    it      hi
    movhi   r1, r3
    mov     r2, r1                  /* base wait */
.Lbp_base_ok:
    movw    r3, #60000              /* MAX_RETRY_WAIT_MS */
.Lbp_retry_loop:
    cbz     r0, .Lbp_done
    /* wait = min((wait * 3) / 2, 60000) */
    add     r2, r2, r2, lsr #1      /* floor(wait * 1.5) == (wait * 3) / 2 for even, exact check below */
    /* Wait: for odd wait (e.g. 27001), (wait*3)/2 = wait + (wait+1)/2? No: (3*w)/2 = w + w/2!
     * Check: w=1 -> (3)/2 = 1 = 1 + 0; w=3 -> (9)/2 = 4 = 3 + 1; w=27000 -> 40500!
     * Exact integer identity: (3*w)/2 == w + (w >> 1) for ALL non-negative integers w! */
    cmp     r2, r3
    it      hi
    movhi   r2, r3
    subs    r0, r0, #1
    b       .Lbp_retry_loop
.Lbp_done:
    mov     r0, r2
    bx      lr
    .size mc_fwpull_next_backoff_ms, . - mc_fwpull_next_backoff_ms
