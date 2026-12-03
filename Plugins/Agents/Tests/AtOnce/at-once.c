// How many of these tests run at once: 8, not all 277. Most start a program of
// their own, 45 at a time (measured 12-03), and on a busy Mac each then got so
// little of it that waits of 30 s ran out: on the efficiency cores alone 44
// tests failed, and 3 with 8 at once. No slower on a Mac at rest.
//
// Swift Testing has no setting in code for it; it reads this one when a run
// begins, and this file is loaded before. Set by hand, the value stays.

#include <stdlib.h>

__attribute__((constructor)) static void run_eight_at_once(void) {
    setenv("SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH", "8", 0);
}
