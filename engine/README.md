# Cutvex engine

The C++20 core of Cutvex Ai Pro Editor: the timeline, its editing rules, undo, auto-save and the JSON
command interface that both the app UI and the AI agent use. The Flutter app in `mobile/` calls it through
`dart:ffi`; decoding, preview and export live in `mobile/android`.

## Build and test

    cmake -S . -B build && cmake --build build && ctest --test-dir build

`.github/workflows/android-apk.yml` runs these tests and compiles the engine into the APK.

## Using it

    cutvex_engine* e = cutvex_create();
    cutvex_open(e, "/app/files/draft.json");        // loads the draft, turns auto-save on
    char* r = cutvex_execute(e, "{\"command\":\"splitClip\",\"params\":{\"timeSec\":2.5}}");
    cutvex_free(r);
    cutvex_flush(e);                                // onPause / applicationDidEnterBackground

- Commands take seconds. Results and saved projects use whole microseconds (`...Us`).
- `cutvex_tool_schema()` returns every command as an LLM tool definition (`name`, `description`, `input_schema`).
  OpenAI and Gemini use the same JSON Schema under a different field name.
- `batch` runs many commands as one undo step, all or nothing. The agent should use it for full edits.

## Rules I had to choose

| Topic | Behaviour |
|---|---|
| Transitions | The two clips overlap, so a 1 s transition shortens the video by 1 s. Limited to half of the shorter clip. |
| Reordering | A transition is removed when either clip at its seam changes neighbour. |
| Silence cutting | Captions and overlays move with the picture. Audio tracks do not. |
| Other main-track edits | Overlays, captions and audio keep their time. |
| Undo | 100 steps, for the current session only. |
| Unreadable draft | Opens the backup. If both are damaged it reports an error and overwrites nothing. |

Third-party code: nlohmann/json 3.11.3 (MIT, licence in `third_party/nlohmann`).
