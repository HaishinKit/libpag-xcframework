#include "HardwareDecodeContext.h"
#include <cstdlib>

// tgfx can register its worker-pool drain before the first VideoToolbox decode creates the
// shared context graveyard. Exercise that same exit ordering without a timing-dependent video.
static pag::VTDecodeContextPool* pool = nullptr;

static void reclaimDuringWorkerDrain() {
  pool->reclaimResolved();
  delete pool;
}

int main() {
  pool = new pag::VTDecodeContextPool();
  if (std::atexit(reclaimDuringWorkerDrain) != 0) return 1;
  pool->reclaimResolved();
  return 0;
}
