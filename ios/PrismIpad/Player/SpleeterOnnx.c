#include "SpleeterOnnx.h"

#include <onnxruntime/onnxruntime_c_api.h>
#include <stdlib.h>
#include <string.h>

struct PrismSpleeter {
    const OrtApi *api;
    OrtEnv *env;
    OrtSessionOptions *options;
    OrtSession *vocals;
    OrtSession *accompaniment;
    OrtMemoryInfo *memory_info;
};

static void prism_set_error(char **out, const char *message) {
    if (!out) { return; }
    *out = message ? strdup(message) : NULL;
}

static int prism_check_status(PrismSpleeter *s, OrtStatus *status, char **error) {
    if (!status) { return 0; }
    const char *message = s->api->GetErrorMessage(status);
    prism_set_error(error, message ? message : "ONNX Runtime error");
    s->api->ReleaseStatus(status);
    return -1;
}

PrismSpleeter *prism_spleeter_create(const char *vocals_path, const char *accompaniment_path, char **error_message) {
    if (error_message) { *error_message = NULL; }
    const OrtApiBase *base = OrtGetApiBase();
    if (!base) {
        prism_set_error(error_message, "ONNX Runtime API is unavailable");
        return NULL;
    }
    const OrtApi *api = base->GetApi(ORT_API_VERSION);
    if (!api) {
        prism_set_error(error_message, "ONNX Runtime version mismatch");
        return NULL;
    }
    PrismSpleeter *s = (PrismSpleeter *)calloc(1, sizeof(PrismSpleeter));
    if (!s) {
        prism_set_error(error_message, "Out of memory");
        return NULL;
    }
    s->api = api;
    if (prism_check_status(s, api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "Prism", &s->env), error_message)) {
        prism_spleeter_destroy(s);
        return NULL;
    }
    if (prism_check_status(s, api->CreateSessionOptions(&s->options), error_message)) {
        prism_spleeter_destroy(s);
        return NULL;
    }
    api->SetIntraOpNumThreads(s->options, 2);
    api->SetSessionGraphOptimizationLevel(s->options, ORT_ENABLE_ALL);
    if (prism_check_status(s, api->CreateSession(s->env, vocals_path, s->options, &s->vocals), error_message)) {
        prism_spleeter_destroy(s);
        return NULL;
    }
    if (prism_check_status(s, api->CreateSession(s->env, accompaniment_path, s->options, &s->accompaniment), error_message)) {
        prism_spleeter_destroy(s);
        return NULL;
    }
    if (prism_check_status(s, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &s->memory_info), error_message)) {
        prism_spleeter_destroy(s);
        return NULL;
    }
    return s;
}

void prism_spleeter_destroy(PrismSpleeter *s) {
    if (!s) { return; }
    if (s->api) {
        if (s->vocals) { s->api->ReleaseSession(s->vocals); }
        if (s->accompaniment) { s->api->ReleaseSession(s->accompaniment); }
        if (s->memory_info) { s->api->ReleaseMemoryInfo(s->memory_info); }
        if (s->options) { s->api->ReleaseSessionOptions(s->options); }
        if (s->env) { s->api->ReleaseEnv(s->env); }
    }
    free(s);
}

static int prism_run_network(PrismSpleeter *s, OrtSession *session, const float *input, float *output, size_t count, char **error) {
    int64_t shape[4] = {2, 1, 512, 1024};
    const char *const input_names[1] = {"x"};
    const char *const output_names[1] = {"y"};
    OrtValue *input_tensor = NULL;
    if (prism_check_status(s, s->api->CreateTensorWithDataAsOrtValue(
            s->memory_info,
            (void *)input,
            count * sizeof(float),
            shape,
            4,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
            &input_tensor), error)) {
        return -1;
    }
    OrtValue *output_tensor = NULL;
    OrtStatus *status = s->api->Run(
        session,
        NULL,
        input_names,
        (const OrtValue *const *)&input_tensor,
        1,
        output_names,
        1,
        &output_tensor
    );
    s->api->ReleaseValue(input_tensor);
    if (prism_check_status(s, status, error)) {
        if (output_tensor) { s->api->ReleaseValue(output_tensor); }
        return -1;
    }
    if (!output_tensor) {
        prism_set_error(error, "ONNX Runtime returned no output tensor");
        return -1;
    }
    void *data = NULL;
    if (prism_check_status(s, s->api->GetTensorMutableData(output_tensor, &data), error)) {
        s->api->ReleaseValue(output_tensor);
        return -1;
    }
    memcpy(output, data, count * sizeof(float));
    s->api->ReleaseValue(output_tensor);
    return 0;
}

int prism_spleeter_run(PrismSpleeter *s, const float *input, float *mask_output, char **error_message) {
    if (error_message) { *error_message = NULL; }
    if (!s) {
        prism_set_error(error_message, "Spleeter engine is not loaded");
        return -1;
    }
    const size_t count = (size_t)2 * 512 * 1024;
    float *vocals = (float *)malloc(count * sizeof(float));
    float *accompaniment = (float *)malloc(count * sizeof(float));
    if (!vocals || !accompaniment) {
        free(vocals);
        free(accompaniment);
        prism_set_error(error_message, "Out of memory");
        return -1;
    }
    if (prism_run_network(s, s->vocals, input, vocals, count, error_message)) {
        free(vocals);
        free(accompaniment);
        return -1;
    }
    if (prism_run_network(s, s->accompaniment, input, accompaniment, count, error_message)) {
        free(vocals);
        free(accompaniment);
        return -1;
    }
    const float eps = 1e-10f;
    for (size_t i = 0; i < count; i++) {
        float v = vocals[i];
        float a = accompaniment[i];
        float v2 = v * v;
        float a2 = a * a;
        float mask = (v2 + eps * 0.5f) / (v2 + a2 + eps);
        if (mask < 0.0f) { mask = 0.0f; }
        if (mask > 1.0f) { mask = 1.0f; }
        mask_output[i] = mask;
    }
    free(vocals);
    free(accompaniment);
    return 0;
}

void prism_spleeter_free_error(char *message) {
    free(message);
}
