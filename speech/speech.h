#pragma once
#include <cstddef>
#include <string>
#include <vector>

namespace cutvex {

struct Word { std::string text; double start, end; };   // seconds
struct Heard { std::string language, error; std::vector<Word> words; };

/// Reads the model file piece by piece.
struct ModelSource {
  void* context;
  size_t (*read)(void* context, void* out, size_t size);
  bool (*eof)(void* context);
};
struct Watcher {
  void* context;
  void (*progress)(void* context, double part);
  bool (*stopped)(void* context);
};

/// Speech in 16 kHz mono samples becomes words with times. [language] is a two-letter code or "auto".
__attribute__((visibility("default")))
Heard listen(ModelSource model, const float* pcm, size_t samples, const std::string& language, int threads, Watcher watch,
             const std::vector<double>& cuts = {},   // seconds where another video begins, maybe with another speaker
             bool tiny = false);                     // the small model used in tests

} // namespace cutvex
