#ifndef SWIFT_PROCESS_CURRENT_SHIMS_H
#define SWIFT_PROCESS_CURRENT_SHIMS_H

#include <stddef.h>

#if defined(__linux__)

// mimalloc's own reading of the process (mimalloc.h). Weak, so that a program whose allocator is not mimalloc links
// and reads nothing. A static musl binary of the Swift SDK holds it in the archive member that holds its malloc.
extern void mi_process_info(
    size_t *elapsed, size_t *user, size_t *system, size_t *resident, size_t *peak_resident,
    size_t *committed, size_t *peak_committed, size_t *faults
) __attribute__((weak));

#endif

// The bytes mimalloc holds committed; 0 when the program's allocator is not mimalloc.
static inline size_t swift_process_allocator_committed(void) {
#if defined(__linux__)
    if (&mi_process_info != 0) {
        size_t committed = 0;
        mi_process_info(0, 0, 0, 0, 0, &committed, 0, 0);
        return committed;
    }
#endif
    return 0;
}

#endif
