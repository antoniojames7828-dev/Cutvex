// speech_test model.bin sound.wav language [tiny|base] [second where another video begins]: prints every word with its time. The sound must be 16 kHz mono, 16 bit.
#include "speech.h"
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
int main(int n, char** a) {
  // With VAD=vad.bin only what the voice detector finds is listened to.
  if (n < 4) return 2;
  std::ifstream m(a[1], std::ios::binary), s(a[2], std::ios::binary);
  std::vector<char> w((std::istreambuf_iterator<char>(s)), {});
  size_t at = 12;
  while (at + 8 < w.size() && std::memcmp(&w[at], "data", 4)) { uint32_t k; std::memcpy(&k, &w[at + 4], 4); at += 8 + k; }
  at += 8;
  std::vector<float> pcm;
  for (; at + 1 < w.size(); at += 2) { int16_t v; std::memcpy(&v, &w[at], 2); pcm.push_back(v / 32768.f); }
  auto t = std::chrono::steady_clock::now();
  auto since = [&] { return std::chrono::duration<double>(std::chrono::steady_clock::now() - t).count(); };
  auto read = [](void* c, void* o, size_t k) { auto f = static_cast<std::ifstream*>(c); f->read(static_cast<char*>(o), long(k)); return size_t(f->gcount()); };
  auto eof = [](void* c) { return static_cast<std::ifstream*>(c)->eof(); };
  std::vector<std::pair<double, double>> spoken;
  const char* vad = std::getenv("VAD");
  if (vad) {
    std::ifstream v(vad, std::ios::binary);
    spoken = cutvex::voices({&v, read, eof}, pcm.data(), pcm.size(), 2, {nullptr, [](void*, double) {}, [](void*) { return false; }});
    double sum = 0;
    for (auto [x, y] : spoken) { sum += y - x; std::printf("voice %.2f to %.2f\n", x, y); }
    std::printf("voices: %.1f of %.1f s, found in %.2f s\n", sum, double(pcm.size()) / 16000, since());
    if (!std::strcmp(a[1], "none")) return spoken.empty() ? 0 : 1;
  }
  double last = 0, jump = 0, at_ = 0, quiet = 0;   // progress must go up, and in small steps
  struct Look { double &last, &jump, &at, &quiet; decltype(since)& now; } look{last, jump, at_, quiet, since};
  at_ = since();
  auto r = cutvex::listen({&m, read, eof}, pcm.data(), pcm.size(), a[3], 2,
                          {&look, [](void* c, double p) { auto l = static_cast<Look*>(c); if (p < l->last - .001) std::printf("progress went back from %.3f to %.3f\n", l->last, p);
                                    if (int(p * 100) != int(l->last * 100)) { l->quiet = std::max(l->quiet, l->now() - l->at); l->at = l->now(); }
                                    l->jump = std::max(l->jump, p - l->last); l->last = p; },
                           [](void*) { return false; }},
                          n > 5 ? std::vector<double>{std::atof(a[5])} : std::vector<double>{}, n > 4 && !std::strcmp(a[4], "tiny"), vad ? &spoken : nullptr);
  std::printf("progress ends at %.2f, largest step %.2f, longest without a change %.2f s\n", last, jump, quiet);
  for (auto& x : r.words) std::printf("%6.2f %6.2f %s\n", x.start, x.end, x.text.c_str());
  std::printf("%s: %zu words from %.1f s in %.1f s %s\n", r.language.c_str(), r.words.size(), double(pcm.size()) / 16000,
              std::chrono::duration<double>(std::chrono::steady_clock::now() - t).count(), r.error.c_str());
  return r.words.empty();
}
