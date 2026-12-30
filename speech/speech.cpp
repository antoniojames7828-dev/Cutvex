#include "speech.h"
#include "whisper.h"
#include <algorithm>
#include <cmath>
#include <cstdint>

namespace { thread_local bool (*onStep)(void*) = nullptr; thread_local void* stepper = nullptr; }
/// Called by the calculator for every small step; true stops it.
extern "C" bool cutvex_step(void*) { return onStep && onStep(stepper); }

namespace cutvex {
namespace {
constexpr int kRate = 16000;
constexpr double kHear = 190;   // steps in which the model takes in one piece

double loudness(const float* p, size_t n) {
  double s = 0;
  for (size_t i = 0; i < n; ++i) s += double(p[i]) * p[i];
  return n ? std::sqrt(s / double(n)) : 0;
}

/// Pieces of at most 28 seconds, cut in pauses, so that no word is cut in two and every piece has one speaker's language.
std::vector<std::pair<size_t, size_t>> pieces(const float* pcm, size_t n, const std::vector<double>& cuts) {
  std::vector<std::pair<size_t, size_t>> out;
  const size_t longest = 28 * kRate, enough = 5 * kRate, step = kRate / 20, look = kRate / 5, pause = kRate * 6 / 10;
  double peak = 0;
  for (size_t i = 0; i < n; i += kRate / 10) peak = std::max(peak, loudness(pcm + i, std::min<size_t>(kRate / 10, n - i)));
  const double quiet = std::max(.0015, peak * .05);
  for (size_t at = 0; at < n;) {
    size_t end = n;
    // Another video begins: another person may speak, in another language.
    size_t seam = 0;
    for (double t : cuts) {
      const size_t c = size_t(std::max(0.0, t) * kRate);
      if (c < at + 3 * kRate || c + kRate > n || c > at + longest) continue;
      double best = 1e9;
      for (size_t k = c - kRate * 3 / 10; k + look < c + kRate * 3 / 10; k += step) { const double l = loudness(pcm + k, look); if (l < best) { best = l; seam = k + look / 2; } }
      break;
    }
    // The first real pause after five seconds.
    size_t still = 0;
    for (size_t c = at + enough; c + step < std::min(n, at + longest); c += step) {
      still = loudness(pcm + c, step) < quiet ? still + step : 0;
      if (still >= pause && n - c > kRate) { end = c + step - still / 2; break; }
    }
    if (seam && seam < end) end = seam;
    // Speech without a pause is cut where it is quietest.
    if (end == n && n - at > longest) {
      double best = 1e9;
      for (size_t c = at + 16 * kRate; c + look < at + longest; c += step) {
        const double l = loudness(pcm + c, look);
        if (l < best) { best = l; end = c + look / 2; }
      }
    }
    out.push_back({at, end});
    at = end;
  }
  return out;
}

/// Sounds the model writes down in brackets or with notes are not speech.
bool isNoise(const std::string& s) {
  static const char* marks[] = {"[", "(", "*", "\u266a", "\u266b", "\u266c", "\u3010", "\uff08"};
  for (auto m : marks) if (s.find(m) != std::string::npos) return true;
  return false;
}
size_t letters(const std::string& s) {
  return size_t(std::count_if(s.begin(), s.end(), [](char c) { return (c & 0xc0) != 0x80; }));
}
} // namespace

std::vector<std::pair<double, double>> voices(ModelSource detector, const float* pcm, size_t samples, int threads, Watcher watch) {
  std::vector<std::pair<double, double>> out;
  whisper_log_set([](ggml_log_level, const char*, void*) {}, nullptr);
  whisper_model_loader loader{&detector,
    [](void* c, void* o, size_t n) { auto m = static_cast<ModelSource*>(c); return m->read(m->context, o, n); },
    [](void* c) { auto m = static_cast<ModelSource*>(c); return m->eof(m->context); }, [](void*) {}};
  auto cp = whisper_vad_default_context_params();
  cp.n_threads = threads; cp.use_gpu = false;
  auto ctx = whisper_vad_init_with_params(&loader, cp);
  if (!ctx) { out.push_back({0, double(samples) / kRate}); return out; }   // without the detector everything is listened to
  constexpr size_t window = 512, step = window * 320;                      // some ten seconds at once
  std::vector<float> chance;
  whisper_vad_reset_state(ctx);
  for (size_t at = 0; at < samples && !watch.stopped(watch.context); at += step) {
    const size_t n = std::min(step, samples - at);
    if (!whisper_vad_detect_speech_no_reset(ctx, pcm + at, int(n))) break;
    const float* p = whisper_vad_probs(ctx);
    chance.insert(chance.end(), p, p + whisper_vad_n_probs(ctx));
    watch.progress(watch.context, double(at + n) / double(samples));
  }
  whisper_vad_free(ctx);
  // Speech begins when it is likely and ends after a third of a second in which it is not.
  long from = -1, last = -1;
  auto close = [&] {
    const double a = double(from) * window / kRate, b = double(last + 1) * window / kRate;
    if (b - a >= .2) out.push_back({a, b});
    from = -1;
  };
  for (long i = 0; i < long(chance.size()); ++i) {
    if (chance[size_t(i)] >= (from < 0 ? .5f : .35f)) { if (from < 0) from = i; last = i; }
    else if (from >= 0 && i - last > 10) close();
  }
  if (from >= 0) close();
  return out;
}

Heard listen(ModelSource model, const float* pcm, size_t samples, const std::string& language, int threads, Watcher watch, const std::vector<double>& cuts, bool tiny,
             const std::vector<std::pair<double, double>>* spoken) {
  Heard out;
  whisper_log_set([](ggml_log_level, const char*, void*) {}, nullptr);
  whisper_model_loader loader{&model,
    [](void* c, void* o, size_t n) { auto m = static_cast<ModelSource*>(c); return m->read(m->context, o, n); },
    [](void* c) { auto m = static_cast<ModelSource*>(c); return m->eof(m->context); }, [](void*) {}};
  auto cp = whisper_context_default_params();
  cp.use_gpu = false; cp.flash_attn = false;
  cp.dtw_token_timestamps = true;                    // exact word times
  cp.dtw_aheads_preset = WHISPER_AHEADS_BASE;
  if (tiny) cp.dtw_aheads_preset = WHISPER_AHEADS_TINY;
  whisper_context* ctx = whisper_init_with_params(&loader, cp);
  if (!ctx) { out.error = "the speech model could not be opened"; return out; }
  const std::string lang = language;

  // Progress goes by the pieces with speech, and within one by the steps of the model: first it hears the whole piece, then it writes word by word.
  struct Now { Watcher w; double from, share; int steps, words; bool twice; } now{watch, 0, 0, 0, 0, false};
  auto parts = pieces(pcm, samples, cuts);
  std::vector<size_t> seam;
  for (double t : cuts) seam.push_back(size_t(std::max(0.0, t) * kRate));
  if (spoken) {
    std::vector<std::pair<size_t, size_t>> kept;
    for (auto [a, b] : parts) {
      size_t first = b, end = a;
      double sum = 0;
      for (auto [s, e] : *spoken) {
        const size_t x = std::max(a, size_t(s * kRate)), y = std::min(b, size_t(e * kRate));
        if (x >= y) continue;
        first = std::min(first, x); end = std::max(end, y); sum += double(y - x) / kRate;
      }
      if (sum < .15) continue;
      // A breath of air on both sides; the shorter the piece, the quicker it is read.
      kept.push_back({std::max(a, first > size_t(kRate) * 4 / 10 ? first - size_t(kRate) * 4 / 10 : 0), std::min(b, end + size_t(kRate) * 4 / 10)});
    }
    parts = kept;
  }
  double all = 0, before = 0;
  for (auto [a, b] : parts) all += double(b - a) + 4 * kRate;
  std::string tongue; size_t since = 0;   // the language of the piece before: finding it out takes as long as reading
  for (auto [a, b] : parts) {
    now.from = before / all; now.share = (double(b - a) + 4 * kRate) / all; now.steps = 0; before += double(b - a) + 4 * kRate;
    for (size_t s : seam) if (s > since && s <= a + kRate) tongue.clear();
    since = a + kRate;
    if (watch.stopped(watch.context)) break;
    double peak = 0;
    for (size_t i = a; i < b; i += kRate / 10) peak = std::max(peak, loudness(pcm + i, std::min<size_t>(kRate / 10, b - i)));
    if (peak < .0015) { watch.progress(watch.context, now.from + now.share); continue; }   // silence

    auto p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    p.n_threads = threads; p.no_context = true; p.suppress_blank = true; p.suppress_nst = true;
    p.print_progress = p.print_realtime = p.print_timestamps = p.print_special = false;
    p.token_timestamps = true; p.greedy.best_of = 2; p.language = tongue.empty() ? lang.c_str() : tongue.c_str();
    now.twice = tongue.empty() && lang == "auto";
    // A short piece needs only a part of the 30 seconds the model can look at.
    const double sec = double(b - a) / kRate;
    p.audio_ctx = std::min(whisper_n_audio_ctx(ctx), std::max(512, (int(sec * 50) / 64 + 3) * 64));
    onStep = [](void* u) {
      auto n = static_cast<Now*>(u);
      if (++n->steps % 16 == 0) {
        const double hear = n->twice ? 640.0 : kHear, s = n->steps;
        const double part = s < hear ? .75 * s / hear : .75 + .24 * (1 - std::exp(-(s - hear) / 6000));
        n->w.progress(n->w.context, n->from + n->share * part);
      }
      return n->w.stopped(n->w.context);
    };
    stepper = &now;
    // The model wants at least one second.
    std::vector<float> piece(pcm + a, pcm + b);
    if (piece.size() < size_t(kRate) * 5 / 4) piece.resize(size_t(kRate) * 5 / 4);
    const int failed = whisper_full(ctx, p, piece.data(), int(piece.size()));
    onStep = nullptr;
    if (failed) {
      if (!watch.stopped(watch.context)) out.error = "the speech could not be read";
      break;
    }
    const int id = whisper_full_lang_id(ctx);
    const std::string heard = !tongue.empty() ? tongue : lang != "auto" ? lang : id >= 0 ? whisper_lang_str(id) : "";

    // Music and noise make the model guess a rare language. What it then writes is invented.
    static const std::string known = " en it es fr de pt nl pl ro tr ru uk ar hi id vi cs sv el hu da no fi bg hr sk ca ";
    if (known.find(" " + heard + " ") == std::string::npos) { watch.progress(watch.context, now.from + now.share); continue; }

    const double offset = double(a) / kRate, last = double(b) / kRate;
    std::vector<Word> words;
    for (int s = 0; s < whisper_full_n_segments(ctx); ++s) {
      const std::string text = whisper_full_get_segment_text(ctx, s);
      if (isNoise(text)) continue;
      if (whisper_full_get_segment_no_speech_prob(ctx, s) > .8f) continue;
      // Guessed text over music has unlikely words.
      double sure = 0; int n = 0;
      for (int t = 0; t < whisper_full_n_tokens(ctx, s); ++t)
        if (const auto d = whisper_full_get_token_data(ctx, s, t); d.id < whisper_token_eot(ctx)) { sure += d.p; ++n; }
      if (!n || sure / n < .45) continue;
      bool first = true;
      for (int t = 0; t < whisper_full_n_tokens(ctx, s); ++t) {
        const auto d = whisper_full_get_token_data(ctx, s, t);
        if (d.id >= whisper_token_eot(ctx)) continue;
        std::string w = whisper_full_get_token_text(ctx, s, t);
        if (w.empty()) continue;
        const double at = std::min(last, offset + double(d.t_dtw >= 0 ? d.t_dtw : d.t0) / 100.0);
        // A new word starts with a space; what follows without one belongs to it.
        if (w[0] == ' ' || first || words.empty()) {
          w.erase(0, w.find_first_not_of(' ') == std::string::npos ? w.size() : w.find_first_not_of(' '));
          words.push_back({w, at, at});
        } else words.back().text += w;
        first = false;
      }
    }
    words.erase(std::remove_if(words.begin(), words.end(), [](const Word& w) { return w.text.empty(); }), words.end());
    // A full stop on its own belongs to the word before it.
    for (size_t i = words.size(); i-- > 1;)
      if (words[i].text.find_first_not_of(".,!?;:") == std::string::npos) { if (words[i - 1].text.find_last_of(".,!?;:") != words[i - 1].text.size() - 1) words[i - 1].text += words[i].text; words.erase(words.begin() + long(i)); }
    // The model reports when a word is over. It began after the word before it, and after any pause between them.
    std::vector<float> level;
    for (size_t i = a; i < b; i += kRate / 50) level.push_back(float(loudness(pcm + i, std::min<size_t>(kRate / 50, b - i))));
    const double quiet = peak * .1;
    double over = offset;
    for (size_t i = 0; i < words.size(); ++i) {
      auto& w = words[i];
      // Measured against speech with known word times (tools/known_speech.py), the model is late by about this much.
      const double until = std::max(over, w.start - .04);
      double from = std::max(over, until - .1 - .05 * double(letters(w.text)));
      int still = 0;
      for (long k = long((over - offset) * 50); k < long((until - offset) * 50) - 1 && k < long(level.size()); ++k) {
        if (level[size_t(k)] < quiet) ++still;
        else { if (still >= 4) from = offset + double(k) / 50; still = 0; }
      }
      over = until;
      w.start = i ? std::max(from, words[i - 1].start + .04) : from;
    }
    for (size_t i = 0; i < words.size(); ++i) {
      auto& w = words[i];
      const double spoken = w.start + .2 + .08 * double(letters(w.text));
      w.end = std::max(w.start + .04, std::min(spoken, i + 1 < words.size() ? words[i + 1].start : last));
    }
    // The same few words over and over are a well-known mistake of the model on music and noise.
    size_t same = 0;
    for (size_t i = 0; i < words.size(); ++i) {
      same = i >= 1 && words[i].text == words[i - 1].text ? same + 1 : 0;
      if (same >= 4) { words.clear(); break; }
    }
    if (words.size() > 2 && lang == "auto") tongue = heard;
    if (!words.empty() && out.language.empty()) out.language = heard;
    out.words.insert(out.words.end(), words.begin(), words.end());
    watch.progress(watch.context, now.from + now.share);
  }
  whisper_free(ctx);
  return out;
}
} // namespace cutvex
