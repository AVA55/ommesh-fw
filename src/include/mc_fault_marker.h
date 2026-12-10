#ifndef MC_FAULT_MARKER_H
#define MC_FAULT_MARKER_H
#include "mc_types.h"

void mc_fault_marker_report(void);
/* Local wired serial text only; not part of the radio/remote CLI. */
bool mc_fault_marker_local_command(const u8 *line, u32 len);
#endif
