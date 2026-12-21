#ifndef MC_NOISE_FLOOR_H
#define MC_NOISE_FLOOR_H
#include "mc_types.h"

/* Runtime only (not stored or on the wire). Zero-init: first window open. */
typedef struct {
    i16 floor;             /* last complete batch; 0 = not measured */
    u8 samples;
    u8 filtered;
    i32 sum;
    u32 last_start_ms;
    u8 remaining;          /* RF reads left in this burst; 0 = idle */
} McNoiseFloor;

u32 mc_noise_floor_poll(McNoiseFloor *nf, u32 now_ms,
                        i32 (*sample)(u32), u32 (*millis)(void));
#endif
