// speech_test model.bin sound.wav language [tiny|base] [second where another video begins]: prints every word with its time. The sound must be 16 kHz mono, 16 bit.
#include "speech.h"
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
int main(int n, char** a) {
  if (n < 4) return 2;
  std::ifstream m(a[1], std::ios::binary), s(a[2], std::ios::binary);
  std::vector<char> w((std::istreambuf_iterator<char>(s)), {});
  size_t at = 12;
  while (at + 8 < w.size() && std::memcmp(&w[at], "data", 4)) { uint32_t k; std::memcpy(&k, &w[at + 4], 4); at += 8 + k; }
  at += 8;
  std::vector<float> pcm;
  for (; at + 1 < w.size(); at += 2) { int16_t v; std::memcpy(&v, &w[at], 2); pcm.push_back(v / 32768.f); }
  auto t = std::chrono::steady_clock::now();
  auto r = cutvex::listen({&m, [](void* c, void* o, size_t k) { auto f = static_cast<std::ifstream*>(c); f->read(static_cast<char*>(o), long(k)); return size_t(f->gcount()); },
                           [](void* c) { return static_cast<std::ifstream*>(c)->eof(); }},
                          pcm.data(), pcm.size(), a[3], 2, {nullptr, [](void*, double) {}, [](void*) { return false; }}, n > 5 ? std::vector<double>{std::atof(a[5])} : std::vector<double>{}, n > 4 && !std::strcmp(a[4], "tiny"));
  for (auto& x : r.words) std::printf("%6.2f %6.2f %s\n", x.start, x.end, x.text.c_str());
  std::printf("%s: %zu words from %.1f s in %.1f s %s\n", r.language.c_str(), r.words.size(), double(pcm.size()) / 16000,
              std::chrono::duration<double>(std::chrono::steady_clock::now() - t).count(), r.error.c_str());
  return r.words.empty();
}
