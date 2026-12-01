#ifndef BOUND_PROBE_H
#define BOUND_PROBE_H
#include <stddef.h>

// Returns zero on success. The two output strings are always NUL-terminated.
int measure_download(const char *device, const char *url, size_t bytes,
                     double *mbps, char *source, size_t source_size,
                     char *error, size_t error_size);
#endif
