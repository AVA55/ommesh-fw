/* ============================================================================
 * MeshCore Shared Freestanding C — OTA Engine, Inflate, Release & Inplace ABI
 * ============================================================================ */
#ifndef MC_OTA_H
#define MC_OTA_H

#include "mc_types.h"
#include "mc_consts.h"

/* Streaming RFC 1950 + RFC 1951 Inflate Descriptor (32 bytes) */
typedef struct {
    i32 (*read_fn)(void *ctx, u8 *buf, u32 max_len);
    void *read_ctx;
    i32 (*write_fn)(void *ctx, const u8 *buf, u32 len);
    void *write_ctx;
    u8   *ring;         /* 32 KiB sliding window */
    u8   *in_buf;       /* input staging buffer */
    u32   in_buf_cap;
    u32   max_out;      /* 0 = unlimited (0x7FFFFFFF) */
} McZlibStream;

/* Signed Release Manifest (96 bytes, 4-byte aligned) */
typedef struct {
    u8  board;
    u8  role;
    u8  flags;
    u8  version_len;
    u32 counter;
    u32 image_len;
    u32 issued;
    u8  image_sha256[32];
    u8  version[32];
    u32 manifest_wire_len;
    u8  _reserved[12];
} ReleaseManifest;

_Static_assert(offsetof(ReleaseManifest, board)             == RM_OFF_BOARD,     "RM_OFF_BOARD");
_Static_assert(offsetof(ReleaseManifest, role)              == RM_OFF_ROLE,      "RM_OFF_ROLE");
_Static_assert(offsetof(ReleaseManifest, flags)             == RM_OFF_FLAGS,     "RM_OFF_FLAGS");
_Static_assert(offsetof(ReleaseManifest, version_len)       == RM_OFF_VER_LEN,   "RM_OFF_VER_LEN");
_Static_assert(offsetof(ReleaseManifest, counter)           == RM_OFF_COUNTER,   "RM_OFF_COUNTER");
_Static_assert(offsetof(ReleaseManifest, image_len)         == RM_OFF_IMAGE_LEN, "RM_OFF_IMAGE_LEN");
_Static_assert(offsetof(ReleaseManifest, issued)            == RM_OFF_ISSUED,    "RM_OFF_ISSUED");
_Static_assert(offsetof(ReleaseManifest, image_sha256)      == RM_OFF_SHA256,    "RM_OFF_SHA256");
_Static_assert(offsetof(ReleaseManifest, version)           == RM_OFF_VERSION,   "RM_OFF_VERSION");
_Static_assert(offsetof(ReleaseManifest, manifest_wire_len) == RM_OFF_WIRE_LEN,  "RM_OFF_WIRE_LEN");
_Static_assert(sizeof(ReleaseManifest)                      == 96u,              "ReleaseManifest size");

/* Signed Release Policy (24 bytes, 4-byte aligned) */
typedef struct {
    const u8 *roots;        /* roots_count * 32B SHA-256 fingerprints */
    u32       roots_count;
    const u8 *owners;       /* owners_count * 32B SHA-256 fingerprints */
    u32       owners_count;
    u8        board;
    u8        role;
    u16       _pad;
    u32       min_counter;
} ReleasePolicy;

_Static_assert(offsetof(ReleasePolicy, roots)       == RP_OFF_ROOTS,  "RP_OFF_ROOTS");
_Static_assert(offsetof(ReleasePolicy, owners)      == RP_OFF_OWNERS, "RP_OFF_OWNERS");
_Static_assert(offsetof(ReleasePolicy, board)       == RP_OFF_BOARD,  "RP_OFF_BOARD");
_Static_assert(offsetof(ReleasePolicy, role)        == RP_OFF_ROLE,   "RP_OFF_ROLE");
_Static_assert(sizeof(ReleasePolicy)                == 24u,           "ReleasePolicy size");

/* In-Place Plan Header (52 bytes, 4-byte aligned) */
typedef struct {
    u32 old_len;
    u32 new_len;
    u32 shift;
    u32 pages;
    u32 len;
    u8  new_sha256[32];
} InplaceHeader;

_Static_assert(offsetof(InplaceHeader, old_len)    == IPH_OFF_OLD_LEN, "IPH_OFF_OLD_LEN");
_Static_assert(offsetof(InplaceHeader, new_len)    == IPH_OFF_NEW_LEN, "IPH_OFF_NEW_LEN");
_Static_assert(offsetof(InplaceHeader, shift)      == IPH_OFF_SHIFT,   "IPH_OFF_SHIFT");
_Static_assert(offsetof(InplaceHeader, pages)      == IPH_OFF_PAGES,   "IPH_OFF_PAGES");
_Static_assert(offsetof(InplaceHeader, len)        == IPH_OFF_LEN,     "IPH_OFF_LEN");
_Static_assert(offsetof(InplaceHeader, new_sha256) == IPH_OFF_SHA256,  "IPH_OFF_SHA256");
_Static_assert(sizeof(InplaceHeader)               == 52u,             "InplaceHeader size");

/* Target Storage VTable (per-ISA ABI matching existing app/hal/tests) */
typedef struct {
    u32 (*capacity)(void *ctx);
    u32 (*erase)(void *ctx, u32 offset, u32 len);
    u32 (*write)(void *ctx, u32 offset, const u8 *data, u32 len);
    u32 (*read)(void *ctx, u32 offset, u8 *buf, u32 len);
    u32 (*activate_with)(void *ctx, u32 size, u32 allow_no_rollback);
    u32 (*running_capacity)(void *ctx);
    u32 (*read_running)(void *ctx, u32 offset, u8 *buf, u32 len);
#if defined(ARCH_ARM)
    u32 (*get_format)(void *ctx);       /* 0 = NRF, else ESP chip_id */
    u32 nrf_load_addr;
    u32 nrf_chip_id;
#else
    u32 format_type;                    /* 0 = ESP, 1 = NRF */
    u32 chip_id;
    u32 load_addr;
    const char *fw_ver;
#endif
} OtaTargetVtable;

/* Crypto prototypes (implemented in arch/<isa>/crypto/) */
extern void mc_sha256(const u8 *data, u32 len, u8 *out32);
extern void mc_sha256_init(void *ctx);
extern void mc_sha256_update(void *ctx, const u8 *data, u32 len);
extern void mc_sha256_final(void *ctx, u8 *out32);
extern u32  mc_ed25519_verify(const u8 *pub32, const u8 *msg, u32 msg_len, const u8 *sig64);

/* Inflate / CRC32 / Adler32 / bsdiff (src/ota/inflate.c) */
u32 mc_adler32(u32 state, const u8 *buf, u32 len);
u32 mc_crc32(u32 state, const u8 *buf, u32 len);
i32 mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap);
i32 mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap);
i32 mc_zlib_inflate_stream(const McZlibStream *st);
i32 mc_bsdiff_apply(const u8 *old_img, u32 old_len, const u8 *patch, u32 patch_len,
                    u8 *new_out, u32 new_cap);

/* Signed Release Verification (src/ota/release.c) */
u32 mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out);
u32 mc_release_verify_envelope(const u8 *env, u32 env_len,
                               const ReleasePolicy *pol, ReleaseManifest *out_m);

/* In-Place Flash Planner (src/ota/inplace.c) */
typedef u32 (*McInplaceReadCb)(void *ctx, u32 old_off, u8 *dst, u32 len);
u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out);
u32 mc_inplace_lowest(const InplaceHeader *h, u32 p);
u32 mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec, u32 rec_len,
                         McInplaceReadCb cb, void *ctx, u8 *out4096);
i32 mc_inplace_build_plan(const u8 *old_img, u32 old_len,
                          const u8 *new_img, u32 new_len,
                          u32 shift, u8 *plan_buf, u32 plan_cap);
i32 mc_inplace_reverse_plan(const u8 *old_img, u32 old_len,
                            const u8 *new_img, u32 new_len,
                            u32 shift, u8 *rev_buf, u32 rev_cap);
u32 mc_inplace_install_one_step(u8 *flash_sim, u32 flash_size,
                                u32 app_off, u32 plan_off, u32 req_off);
u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size,
                            u32 app_off, u32 plan_off, u32 req_off);

/* OTA Session Engine, FwState & Pull Backoff (src/ota/ota.c) */
void mc_ota_init(void *s, const OtaTargetVtable *vt, void *ctx);
u32  mc_ota_dispatch_active(u8 req_type, const u8 *in, u32 in_len, u8 *out, u32 out_cap);
u32  mc_ota_claim_owner(void *s);
u32  mc_ota_owns_session(const void *s, u32 expected_gen);
u32  mc_ota_handle_req(void *s, u8 req_type, const u8 *in, u32 in_len, u8 *out, u32 out_cap);
u32  mc_fwstate_boot_trial(void *st);
void mc_fwstate_confirm(void *st);
u32  mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms);

#endif /* MC_OTA_H */
