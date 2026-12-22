#ifndef PRISM_SPLEETER_ONNX_H
#define PRISM_SPLEETER_ONNX_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PrismSpleeter PrismSpleeter;

/// Loads Spleeter's vocals and accompaniment ONNX networks. Returns NULL and sets *error_message
/// (caller frees with prism_spleeter_free_error) on failure.
PrismSpleeter *prism_spleeter_create(const char *vocals_path, const char *accompaniment_path, char **error_message);

void prism_spleeter_destroy(PrismSpleeter *spleeter);

/// Runs both networks on one Spleeter chunk (input magnitudes, shape [2, 1, 512, 1024]) and writes
/// the soft vocal mask (same shape/length: 2 * 512 * 1024 floats). Returns 0 on success.
int prism_spleeter_run(PrismSpleeter *spleeter, const float *input, float *mask_output, char **error_message);

void prism_spleeter_free_error(char *message);

#ifdef __cplusplus
}
#endif

#endif
