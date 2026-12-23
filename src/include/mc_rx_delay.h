/* Repeater-only, main-loop-owned inbound scheduler. No IRQ uses this queue. */
#ifndef MC_RX_DELAY_H
#define MC_RX_DELAY_H
#include "mc_core.h"

enum { MC_RX_DELAY_CAP = 16, MC_RX_DELAY_MIN_MS = 50, MC_RX_DELAY_MAX_MS = 32000 };
typedef struct {
    Packet pkt;
    u32 due;
    u8 wire_len; /* zero means free; SX1262 and LR2021 receive at most 255 bytes */
} McRxDelaySlot;
typedef struct {
    McRxDelaySlot slots[MC_RX_DELAY_CAP];
    u8 order[MC_RX_DELAY_CAP]; /* insertion order, independent of slot reuse */
    u8 count;
} McRxDelayQueue;

/* Only call for parsed over-the-air packets, before routing/deduplication.
 * True: accounted on arrival; queued, or dropped because the queue was full.
 * False: unchanged immediate path (not yet accounted). */
bool mc_rx_delay_offer(McRxDelayQueue *q, NodeState *node, const Packet *pkt,
                       u32 wire_len, u32 now_ms, u16 base_x1000);
/* Bound an existing platform sleep, without holding the CPU awake.
 * One millisecond for a ready packet: HAL sleep(0) is platform-specific. */
u32 mc_rx_delay_limit_idle(const McRxDelayQueue *q, u32 now_ms, u32 duration);
u32 mc_rx_delay_take(McRxDelayQueue *q, u32 now_ms, Packet *out);
u32 mc_rx_delay_ms(u16 base_x1000, u8 sf, i8 snr_x4, u32 wire_len, u32 air_ms);

#endif
