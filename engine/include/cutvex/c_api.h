/* Plain C interface for dart:ffi, JNI and Swift. Free every returned string with cutvex_free. */
#pragma once
#if defined(_WIN32)
#define CUTVEX_API
#else
#define CUTVEX_API __attribute__((visibility("default")))
#endif
#ifdef __cplusplus
extern "C" {
#endif
typedef struct cutvex_engine cutvex_engine;
CUTVEX_API cutvex_engine* cutvex_create(void);
CUTVEX_API void cutvex_destroy(cutvex_engine*);
CUTVEX_API char* cutvex_open(cutvex_engine*, const char* draft_path);
CUTVEX_API char* cutvex_execute(cutvex_engine*, const char* command_json);
/* Call from onPause / applicationDidEnterBackground. Returns 1 when safely on disk. */
CUTVEX_API int cutvex_flush(cutvex_engine*);
CUTVEX_API char* cutvex_tool_schema(void);
CUTVEX_API void cutvex_free(char*);
#ifdef __cplusplus
}
#endif
