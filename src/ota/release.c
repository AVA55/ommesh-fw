/* ============================================================================
 * MeshCore Shared Freestanding C — Signed Release Envelope Verification (MCFW)
 * Uses arch/<isa>/crypto/ed25519.S (mc_ed25519_verify) and sha256.S (mc_sha256).
 * ============================================================================ */
#include "mc_ota.h"

#define MCFW_SIG_ENTRY_SIZE 96u

static u32 fp_in_list(const u8 *fp32, const u8 *list, u32 count) {
    if (!list || count == 0u) return 0u;
    for (u32 i = 0; i < count; i++) {
        u32 diff = 0;
        const u8 *cand = list + i * 32u;
        for (u32 b = 0; b < 32u; b++) diff |= (u32)(fp32[b] ^ cand[b]);
        if (diff == 0u) return 1u;
    }
    return 0u;
}

u32 mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out) {
    if (!buf || !out || len < (u32)MCFW_FIXED_LEN) return 0u;
    if (buf[0] != 'M' || buf[1] != 'C' || buf[2] != 'F' || buf[3] != 'W') return 0u;
    if (buf[4] != (u8)MCFW_FORMAT) return 0u;

    u32 ver_len = buf[52];
    if (ver_len > (u32)MCFW_VERSION_MAX) return 0u;
    u32 wire_len = (u32)MCFW_FIXED_LEN + ver_len;
    if (wire_len > len) return 0u;

    memset(out, 0, sizeof(*out));
    out->board             = buf[5];
    out->role              = buf[6];
    out->flags             = buf[7];
    out->version_len       = (u8)ver_len;
    out->counter           = mc_rd_le32(buf + 8u);
    out->image_len         = mc_rd_le32(buf + 12u);
    out->issued            = mc_rd_le32(buf + 48u);
    out->manifest_wire_len = wire_len;
    memcpy(out->image_sha256, buf + 16u, 32u);
    if (ver_len != 0u) memcpy(out->version, buf + (u32)MCFW_FIXED_LEN, ver_len);
    return 1u;
}

u32 mc_release_verify_envelope(const u8 *env, u32 env_len,
                               const ReleasePolicy *pol, ReleaseManifest *out_m) {
    if (!env || !pol || !out_m) return OTA_ERR_BAD_MANIFEST;
    if (!mc_release_parse_manifest(env, env_len, out_m)) return OTA_ERR_BAD_MANIFEST;

    u32 mlen = out_m->manifest_wire_len;
    if (mlen >= env_len) return OTA_ERR_BAD_MANIFEST;

    u32 n = env[mlen];
    if (n > (u32)MCFW_MAX_SIGNATURES) return OTA_ERR_BAD_MANIFEST;
    if (mlen + 1u + n * MCFW_SIG_ENTRY_SIZE > env_len) return OTA_ERR_BAD_MANIFEST;

    u8 signed_msg[96];
    memcpy(signed_msg, "MCFW-SIG", 8u);
    memcpy(signed_msg + 8u, env, mlen);
    u32 signed_len = 8u + mlen;

    u32 root_ok  = 0u;
    u32 owner_ok = (pol->owners_count == 0u) ? 1u : 0u;
    const u8 *entry = env + mlen + 1u;

    for (u32 i = 0; i < n; i++, entry += MCFW_SIG_ENTRY_SIZE) {
        if (!mc_ed25519_verify(entry, signed_msg, signed_len, entry + 32u)) continue;
        u8 fp[32];
        mc_sha256(entry, 32u, fp);
        if (fp_in_list(fp, pol->roots, pol->roots_count)) root_ok = 1u;
        if (pol->owners_count != 0u && fp_in_list(fp, pol->owners, pol->owners_count)) owner_ok = 1u;
    }

    if (!root_ok)  return OTA_ERR_UNTRUSTED;
    if (!owner_ok) return OTA_ERR_NOT_OWNER;
    if (out_m->board != pol->board || out_m->role != pol->role) return OTA_ERR_WRONG_TARGET;
    if (out_m->counter < pol->min_counter) return OTA_ERR_DOWNGRADE;
    return OTA_ERR_OK;
}
