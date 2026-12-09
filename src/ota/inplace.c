/* ============================================================================
 * MeshCore Shared Freestanding C — In-Place Sector Flash Planner (MCIP v1)
 * Power-loss safe in-place firmware update planner & step-logged installer.
 * ============================================================================ */
#include "mc_ota.h"

#define INPLACE_MAX_PAGES 1009u /* (4096 - 60) / 4 */
#define INPLACE_MAX_STEPS 1016u /* (4096 - 32) / 4 */

static i32 ip_read_varint(const u8 *buf, u32 len, u32 *at) {
    u32 val = 0, shift = 0;
    while (shift < 21u) {
        if (*at >= len) return -1;
        u8 b = buf[(*at)++];
        val |= (u32)(b & 0x7Fu) << shift;
        if ((b & 0x80u) == 0u) return (i32)val;
        shift += 7u;
    }
    return -1;
}

static i32 ip_write_varint(u8 *buf, u32 cap, u32 pos, u32 val) {
    for (;;) {
        if (pos >= cap) return -1;
        if (val < 0x80u) {
            buf[pos++] = (u8)val;
            return (i32)pos;
        }
        buf[pos++] = (u8)((val & 0x7Fu) | 0x80u);
        val >>= 7;
    }
}

u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out) {
    if (!page || !out || len < (u32)INPLACE_FIXED_HDR) return 0u;
    if (page[0] != 'M' || page[1] != 'C' || page[2] != 'I' || page[3] != 'P') return 0u;
    if (page[4] != (u8)INPLACE_VERSION) return 0u;

    u32 old_len  = mc_rd_le32(page + 8u);
    u32 new_len  = mc_rd_le32(page + 12u);
    u32 shift    = mc_rd_le32(page + 16u);
    u32 pages    = mc_rd_le32(page + 20u);
    u32 plan_len = mc_rd_le32(page + 24u);

    if ((shift & 4095u) != 0u || shift < (u32)INPLACE_PAGE) return 0u;
    if (pages == 0u || pages > INPLACE_MAX_PAGES || new_len == 0u) return 0u;
    if ((((new_len - 1u) >> 12) + 1u) != pages) return 0u;
    if (len < (u32)INPLACE_FIXED_HDR + (pages << 2)) return 0u;
    if (plan_len < (u32)INPLACE_PAGE) return 0u;

    out->old_len = old_len;
    out->new_len = new_len;
    out->shift   = shift;
    out->pages   = pages;
    out->len     = plan_len;
    memcpy(out->new_sha256, page + 28u, 32u);
    return 1u;
}

u32 mc_inplace_lowest(const InplaceHeader *h, u32 p) {
    if (p == 0u) return 0xFFFFFFFFu;
    u32 top = (p + 1u) << 12;
    return (top > h->shift) ? (top - h->shift) : 0u;
}

u32 mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec, u32 rec_len,
                         McInplaceReadCb cb, void *ctx, u8 *out4096) {
    if (!h || !rec || !cb || !out4096 || p >= h->pages) return 0u;
    u32 page_len = h->new_len - (p << 12);
    if (page_len > (u32)INPLACE_PAGE) page_len = (u32)INPLACE_PAGE;
    u32 lowest = mc_inplace_lowest(h, p);

    u32 at = 0, pos = 0;
    while (pos < page_len) {
        if (at >= rec_len) return 0u;
        u8 op = rec[at];
        if (op == (u8)INPLACE_OP_COPY) {
            if (at + 7u > rec_len) return 0u;
            u32 from = mc_rd_le32(rec + at + 1u);
            u32 n    = mc_rd_le16(rec + at + 5u);
            at += 7u;
            if (n == 0u || n > page_len - pos) return 0u;
            if (from < lowest || from > h->old_len || n > h->old_len - from) return 0u;
            if (!cb(ctx, from, out4096 + pos, n)) return 0u;

            u32 k = 0;
            while (k < n) {
                i32 zeros = ip_read_varint(rec, rec_len, &at);
                if (zeros < 0) return 0u;
                k += (u32)zeros;
                i32 m = ip_read_varint(rec, rec_len, &at);
                if (m < 0) return 0u;
                if (k > n || (u32)m > n - k || (u32)m > rec_len - at) return 0u;
                for (u32 j = 0; j < (u32)m; j++) {
                    out4096[pos + k + j] = (u8)(out4096[pos + k + j] + rec[at++]);
                }
                k += (u32)m;
            }
            if (k != n) return 0u;
            pos += n;
        } else if (op == (u8)INPLACE_OP_LITERAL) {
            if (at + 3u > rec_len) return 0u;
            u32 n = mc_rd_le16(rec + at + 1u);
            at += 3u;
            if (n == 0u || n > page_len - pos || n > rec_len - at) return 0u;
            memcpy(out4096 + pos, rec + at, n);
            at  += n;
            pos += n;
        } else {
            return 0u;
        }
    }
    return (at == rec_len) ? 1u : 0u;
}

i32 mc_inplace_build_plan(const u8 *old_img, u32 old_len,
                          const u8 *new_img, u32 new_len,
                          u32 shift, u8 *plan_buf, u32 plan_cap) {
    if (!new_img || new_len == 0u || !plan_buf) return -1;
    if ((shift & 4095u) != 0u || shift < (u32)INPLACE_PAGE || plan_cap < (u32)INPLACE_PAGE) return -1;

    u32 pages = ((new_len - 1u) >> 12) + 1u;
    if (pages > INPLACE_MAX_PAGES) return -1;

    memset(plan_buf, 0, (u32)INPLACE_PAGE);
    u32 wp = (u32)INPLACE_PAGE;

    for (u32 p = 0; p < pages; p++) {
        mc_wr_le32(plan_buf + (u32)INPLACE_FIXED_HDR + (p << 2), wp);
        u32 page_start = p << 12;
        u32 page_len   = new_len - page_start;
        if (page_len > (u32)INPLACE_PAGE) page_len = (u32)INPLACE_PAGE;

        u32 copy_len = 0;
        if (p != 0u && old_img && page_start < old_len) {
            copy_len = old_len - page_start;
            if (copy_len > page_len) copy_len = page_len;

            if (plan_cap - wp < 7u) return -1;
            plan_buf[wp] = (u8)INPLACE_OP_COPY;
            mc_wr_le32(plan_buf + wp + 1u, page_start);
            mc_wr_le16(plan_buf + wp + 5u, (u16)copy_len);
            wp += 7u;

            const u8 *op = old_img + page_start;
            const u8 *np = new_img + page_start;
            u32 i = 0;
            while (i < copy_len) {
                u32 zeros = 0;
                while (i + zeros < copy_len && op[i + zeros] == np[i + zeros]) zeros++;
                u32 start = i + zeros;
                u32 end   = start;
                while (end < copy_len) {
                    if (op[end] != np[end]) {
                        end++;
                    } else if (end + 1u < copy_len && op[end + 1u] != np[end + 1u]) {
                        end++;
                    } else {
                        break;
                    }
                }
                i32 r = ip_write_varint(plan_buf, plan_cap, wp, zeros);
                if (r < 0) return -1;
                wp = (u32)r;
                u32 run = end - start;
                r = ip_write_varint(plan_buf, plan_cap, wp, run);
                if (r < 0) return -1;
                wp = (u32)r;
                if (run > plan_cap - wp) return -1;
                for (u32 j = start; j < end; j++) {
                    plan_buf[wp++] = (u8)(np[j] - op[j]);
                }
                i = end;
            }
        }

        u32 rem = page_len - copy_len;
        if (rem != 0u) {
            if (rem + 3u > plan_cap - wp) return -1;
            plan_buf[wp] = (u8)INPLACE_OP_LITERAL;
            mc_wr_le16(plan_buf + wp + 1u, (u16)rem);
            wp += 3u;
            memcpy(plan_buf + wp, new_img + page_start + copy_len, rem);
            wp += rem;
        }
    }

    memcpy(plan_buf, "MCIP", 4u);
    plan_buf[4] = (u8)INPLACE_VERSION;
    mc_wr_le32(plan_buf + 8u,  old_len);
    mc_wr_le32(plan_buf + 12u, new_len);
    mc_wr_le32(plan_buf + 16u, shift);
    mc_wr_le32(plan_buf + 20u, pages);
    mc_wr_le32(plan_buf + 24u, wp);
    mc_sha256(new_img, new_len, plan_buf + 28u);
    return (i32)wp;
}

i32 mc_inplace_reverse_plan(const u8 *old_img, u32 old_len,
                            const u8 *new_img, u32 new_len,
                            u32 shift, u8 *rev_buf, u32 rev_cap) {
    return mc_inplace_build_plan(new_img, new_len, old_img, old_len, shift, rev_buf, rev_cap);
}

static u32 sim_old_read_cb(void *moved_base, u32 old_off, u8 *dst, u32 len) {
    memcpy(dst, (const u8 *)moved_base + old_off, len);
    return 1u;
}

u32 mc_inplace_install_one_step(u8 *flash_sim, u32 flash_size,
                                u32 app_off, u32 plan_off, u32 req_off) {
    if (!flash_sim || flash_size < (u32)INPLACE_PAGE ||
        req_off > flash_size - (u32)INPLACE_PAGE || plan_off >= flash_size) return 0u;
    u8 *req = flash_sim + req_off;
    if (memcmp(req, "MCRS-IP1", 8u) != 0) return 0u;

    u32 plan_at  = mc_rd_le32(req + 8u);
    if (mc_rd_le32(req + 12u) != ~plan_at) return 0u;
    u32 plan_len = mc_rd_le32(req + 16u);
    if (mc_rd_le32(req + 20u) != ~plan_len) return 0u;
    u32 req_old  = mc_rd_le32(req + 24u);
    if (mc_rd_le32(req + 28u) != ~req_old) return 0u;

    if (plan_at > flash_size - plan_off) return 0u;
    u32 plan_abs = plan_off + plan_at;
    if (plan_abs >= flash_size || plan_len > flash_size - plan_abs) return 0u;
    const u8 *plan = flash_sim + plan_abs;

    InplaceHeader h;
    if (!mc_inplace_parse_header(plan, plan_len, &h)) return 0u;
    if (h.len != plan_len || h.old_len != req_old) return 0u;
    if (app_off >= flash_size) return 0u;
    u32 room = flash_size - app_off;
    if (h.old_len > 0xFFFFF000u || h.new_len > room) return 0u;
    u32 moved = (h.old_len + 4095u) & ~4095u;   /* page move writes whole 4 KiB pages */
    if (moved > room || h.shift > room - moved) return 0u;

    u32 old_pages = (h.old_len != 0u) ? (((h.old_len - 1u) >> 12) + 1u) : 0u;
    u32 steps = old_pages + h.pages;
    if (steps > INPLACE_MAX_STEPS) return 0u;

    u32 done = 0;
    while (done < steps && mc_rd_le32(req + (u32)INPLACE_REQ_LOG_OFF + (done << 2)) == 0u) {
        done++;
    }
    if (done >= steps) return 1u;

    if (done < old_pages) {
        u32 k = old_pages - 1u - done;
        u8 *src = flash_sim + app_off + (k << 12);
        memcpy(src + h.shift, src, (u32)INPLACE_PAGE);
    } else {
        u32 i = done - old_pages;
        u32 p = (i + 1u < h.pages) ? (i + 1u) : 0u;
        u32 rec_from = mc_rd_le32(plan + (u32)INPLACE_FIXED_HDR + (p << 2));
        u32 rec_to   = (p + 1u < h.pages) ? mc_rd_le32(plan + (u32)INPLACE_FIXED_HDR + ((p + 1u) << 2)) : h.len;
        if (rec_from < (u32)INPLACE_PAGE || rec_from > rec_to || rec_to > h.len) return 0u;

        u8 page_buf[INPLACE_PAGE];
        memset(page_buf, 0xFF, sizeof(page_buf));
        if (!mc_inplace_make_page(&h, p, plan + rec_from, rec_to - rec_from,
                                  sim_old_read_cb, flash_sim + app_off + h.shift, page_buf)) {
            return 0u;
        }
        /* Write last word first (matching NOR flash commit ordering) */
        u8 *dst = flash_sim + app_off + (p << 12);
        for (u32 off = (u32)INPLACE_PAGE; off > 0u; off -= 4u) {
            memcpy(dst + off - 4u, page_buf + off - 4u, 4u);
        }
    }

    mc_wr_le32(req + (u32)INPLACE_REQ_LOG_OFF + (done << 2), 0u);
    return (done + 1u >= steps) ? 1u : 2u;
}

u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size,
                            u32 app_off, u32 plan_off, u32 req_off) {
    u32 r;
    do {
        r = mc_inplace_install_one_step(flash_sim, flash_size, app_off, plan_off, req_off);
    } while (r == 2u);
    return r;
}
