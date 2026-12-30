#include "styles.g.hpp"
#include "cutvex/engine.hpp"
#include <algorithm>
#include <cmath>
#include <fstream>
#include <functional>
#include <sstream>

namespace cutvex {
namespace {
constexpr size_t kUndoDepth = 100;
constexpr double kMaxSeconds = 86400;

[[noreturn]] void fail(const char* code, const std::string& m) { throw Error{code, m}; }
Us toUs(double s) { return std::llround(s * 1e6); }

// ---- Command table: one definition drives validation, dispatch and the AI tool schema ----
struct Param {
  std::string name, type, desc;   // string | number | integer | boolean | object | array
  bool required = false;
  double min = -1e9, max = 1e9;
  std::vector<std::string> options{};
};
enum class Kind { Edit, View, Query };
struct Ctx { Project& p; const json& a; };
struct Command {
  std::string name, desc;
  Kind kind;
  std::vector<Param> params;
  std::function<json(Ctx&)> fn;
};

const std::vector<std::string> kProps{"x", "y", "scale", "rotation", "opacity", "volume", "maskX", "maskY", "maskSize", "maskRotation"};
const std::vector<std::string> kEases{"linear", "easeIn", "easeOut", "easeInOut", "bounce", "hold"};
const std::vector<std::string> kBlends{"normal", "overlay", "screen", "multiply", "lighten", "darken", "softLight"};
const std::vector<std::string> kAdjust{
    "brightness", "contrast", "saturation", "vibrance", "highlights", "shadows", "temperature",
    "tint", "sharpen", "clarity", "texture", "vignette", "grain"};

void checkRange(const std::string& prop, double v) {
  if ((prop == "opacity" && (v < 0 || v > 1)) || (prop == "volume" && (v < 0 || v > 10)) ||
      ((prop == "scale" || prop == "maskSize") && (v < 0.01 || v > 100)) || std::fabs(v) > 1e5)
    fail("BAD_PARAM", prop + " is out of range");
}

struct Ref { size_t track, index; Clip& clip; };
Ref find(Project& p, const std::string& id) {
  for (size_t t = 0; t < p.tracks.size(); ++t)
    for (size_t i = 0; i < p.tracks[t].clips.size(); ++i)
      if (p.tracks[t].clips[i].id == id) return {t, i, p.tracks[t].clips[i]};
  fail("CLIP_NOT_FOUND", "no clip with id " + id);
}
Ref clipArg(Ctx& c) { return find(c.p, c.a.at("clipId")); }

bool isFree(const Track& t, Us start, Us end, const std::string& except = "") {
  return std::none_of(t.clips.begin(), t.clips.end(), [&](const Clip& c) {
    return c.id != except && start < c.endUs() && c.startUs < end;
  });
}
std::string kindFor(const std::string& type) {
  return type == "audio" ? "audio" : type == "text" ? "text" : "overlay";
}
void checkKind(const Project& p, size_t track, const std::string& type) {
  const auto& k = p.tracks[track].kind;
  bool ok = k == "main" ? (type == "video" || type == "image") : k == kindFor(type);
  if (!ok) fail("WRONG_TRACK", "a " + type + " clip cannot go on the " + k + " track");
}
void requireLength(const Clip& c) {
  if (c.durationUs() < kMinClipUs) fail("TOO_SHORT", "the clip would be shorter than one frame");
}
json placed(Project& p, const std::string& id) {
  p.relayout();
  auto r = find(p, id);
  return {{"clipId", id}, {"trackIndex", r.track}, {"index", r.index},
          {"startUs", r.clip.startUs}, {"endUs", r.clip.endUs()}};
}
std::string newId(Project& p) { return "c" + std::to_string(p.nextId++); }
template <class V> void eraseAt(V& v, size_t i) { v.erase(v.begin() + long(i)); }
template <class V, class T> void insertAt(V& v, size_t i, T x) { v.insert(v.begin() + long(i), std::move(x)); }

size_t mainIndexAt(const Project& p, Us t) {
  auto& m = p.tracks[0].clips;
  for (size_t i = m.size(); i-- > 0;) if (m[i].startUs <= t && t < m[i].endUs()) return i;
  fail("CLIP_NOT_FOUND", "no main-track clip at this time");
}

json addClip(Ctx& c) {
  auto& p = c.p; auto& a = c.a;
  Clip k;
  k.type = a.at("type");
  k.source = a.value("source", ""); k.text = a.value("text", "");
  k.width = a.value("width", 0); k.height = a.value("height", 0);
  k.style = a.value("style", json::object());
  k.sourceDurationUs = toUs(a.value("sourceDurationSec", 0.0));
  const bool timed = k.type == "video" || k.type == "audio";
  if (timed && k.sourceDurationUs <= 0) fail("BAD_PARAM", "video and audio need sourceDurationSec");
  if (!timed) k.sourceDurationUs = 0;
  if ((k.type == "video" || k.type == "image") && (k.width <= 0 || k.height <= 0))
    fail("BAD_PARAM", "video and image need width and height so the ratio can be locked");
  if (k.type != "adjust" && (k.type == "text" ? k.text.empty() : k.source.empty()))
    fail("BAD_PARAM", k.type == "text" ? "text clips need text" : "source is required");
  k.hasAudio = k.type == "audio" || (k.type == "video" && a.value("hasAudio", true));
  k.sourceOutUs = a.contains("durationSec") ? toUs(a["durationSec"]) : timed ? k.sourceDurationUs : 3000000;
  if (timed && k.sourceOutUs > k.sourceDurationUs) fail("BAD_PARAM", "durationSec is longer than the source");
  requireLength(k);

  const bool onMain = k.type == "video" || k.type == "image";
  std::optional<Us> start;
  if (a.contains("startSec")) start = p.snap(toUs(a["startSec"]));
  else if (k.type == "text" || k.type == "sticker" || k.type == "adjust") start = p.playheadUs;

  size_t ti = 0;
  if (a.value("underTexts", false) && start && kindFor(k.type) == "overlay") {
    // Right above the main track: captions, stickers and pictures stay on top of it.
    if (p.tracks.size() < 2 || p.tracks[1].kind != "overlay" || !isFree(p.tracks[1], *start, *start + k.durationUs()))
      insertAt(p.tracks, 1, Track{"overlay", false, false, {}});
    ti = 1;
  } else if (a.contains("trackIndex")) {
    ti = a["trackIndex"].get<size_t>();
    if (ti > p.tracks.size()) fail("TRACK_NOT_FOUND", "no such track");
    if (ti == p.tracks.size()) p.tracks.push_back({kindFor(k.type), false, false, {}});
  } else if (!onMain) {
    for (ti = 1; ti < p.tracks.size(); ++ti)
      if (p.tracks[ti].kind == kindFor(k.type) &&
          (!start || isFree(p.tracks[ti], *start, *start + k.durationUs()))) break;
    if (ti == p.tracks.size()) p.tracks.push_back({kindFor(k.type), false, false, {}});
  }
  checkKind(p, ti, k.type);
  auto& clips = p.tracks[ti].clips;
  k.id = newId(p);
  const std::string id = k.id;
  if (ti == 0) {
    if (a.contains("startSec")) fail("BAD_PARAM", "the main track has no free positions; use index or a trackIndex above 0");
    size_t i = a.value("index", clips.size());
    if (i > clips.size()) fail("BAD_PARAM", "index is past the end of the track");
    insertAt(clips, i, k);
  } else {
    k.startUs = start.value_or(clips.empty() ? 0 : clips.back().endUs());
    if (!isFree(p.tracks[ti], k.startUs, k.startUs + k.durationUs()))
      fail("COLLISION", "another clip is already there on this track");
    clips.push_back(k);
  }
  json r = placed(p, id);
  // Auto-tail rule: the UI animates its scroll to this point.
  if (onMain) p.playheadUs = r["endUs"];
  r["scrollToUs"] = r["endUs"];
  return r;
}

json splitClip(Ctx& c) {
  auto& p = c.p;
  const Us t = p.snap(c.a.contains("timeSec") ? toUs(c.a["timeSec"]) : p.playheadUs);
  auto r = c.a.contains("clipId") ? clipArg(c) : find(p, p.tracks[0].clips[mainIndexAt(p, t)].id);
  const Us local = t - r.clip.startUs, dur = r.clip.durationUs();
  if (local <= 0 || local >= dur) fail("OUT_OF_RANGE", "the split point is not inside the clip");
  Clip left = r.clip.slice(0, local), right = r.clip.slice(local, dur);
  requireLength(left); requireLength(right);
  right.id = newId(p);
  right.startUs = left.endUs();
  const auto lid = left.id, rid = right.id;
  auto& v = p.tracks[r.track].clips;
  const size_t i = r.index;
  v[i] = left;
  insertAt(v, i + 1, right);
  p.relayout();
  return {{"leftId", lid}, {"rightId", rid}, {"timeUs", find(p, rid).clip.startUs}};
}

json trimClip(Ctx& c) {
  auto r = clipArg(c);
  auto& k = r.clip;
  if (k.freezeAtUs >= 0 && c.a.contains("sourceInSec")) fail("BAD_PARAM", "a freeze frame only has an end");
  const Us in = c.a.contains("sourceInSec") ? toUs(c.a["sourceInSec"]) : k.sourceInUs;
  const Us out = c.a.contains("sourceOutSec") ? toUs(c.a["sourceOutSec"]) : k.sourceOutUs;
  if (in >= out) fail("BAD_PARAM", "sourceInSec must be before sourceOutSec");
  if (k.sourceDurationUs && k.freezeAtUs < 0 && out > k.sourceDurationUs) fail("OUT_OF_RANGE", "past the end of the source");
  // How far the visible left edge moves; keyframes stay on the same picture.
  const Us shift = std::llround(k.reversed ? k.playTime(out, k.sourceOutUs) : k.playTime(k.sourceInUs, in));
  for (auto& [_, ks] : k.keyframes) for (auto& f : ks) f.t -= shift;
  k.sourceInUs = in; k.sourceOutUs = out;
  requireLength(k);
  if (r.track) {
    k.startUs += shift;
    if (k.startUs < 0) fail("OUT_OF_RANGE", "the clip would start before zero");
    if (!isFree(c.p.tracks[r.track], k.startUs, k.endUs(), k.id)) fail("COLLISION", "the clip would overlap its neighbour");
  }
  return placed(c.p, c.a["clipId"]);
}

json moveClip(Ctx& c) {
  auto& p = c.p;
  auto r = clipArg(c);
  size_t to = c.a.value("trackIndex", r.track);
  Clip k = r.clip;
  if (to > p.tracks.size()) fail("TRACK_NOT_FOUND", "no such track");
  if (to == p.tracks.size()) p.tracks.push_back({kindFor(k.type), false, false, {}});
  checkKind(p, to, k.type);
  eraseAt(p.tracks[r.track].clips, r.index);
  k.transition = {};
  auto& dst = p.tracks[to].clips;
  if (to == 0) {
    if (c.a.contains("startSec")) fail("BAD_PARAM", "use index on the main track");
    size_t i = c.a.value("index", dst.size());
    if (i > dst.size()) fail("BAD_PARAM", "index is past the end of the track");
    insertAt(dst, i, k);
  } else {
    if (c.a.contains("index")) fail("BAD_PARAM", "use startSec on overlay, text and audio tracks");
    if (c.a.contains("startSec")) k.startUs = p.snap(toUs(c.a["startSec"]));
    if (!isFree(p.tracks[to], k.startUs, k.endUs())) fail("COLLISION", "another clip is already there on this track");
    dst.push_back(k);
  }
  return placed(p, k.id);
}

json cutRanges(Ctx& c) {
  auto& p = c.p;
  auto r = clipArg(c);
  if (r.track) fail("WRONG_TRACK", "cutRanges works on main-track clips");
  const Clip k = r.clip;
  if (k.freezeAtUs >= 0) fail("BAD_PARAM", "a freeze frame has nothing to cut");
  std::vector<std::pair<Us, Us>> cuts;  // clip-local
  for (auto& x : c.a.at("ranges")) {
    if (!x.is_object() || !x.contains("startSec") || !x.contains("endSec") || !x["startSec"].is_number() || !x["endSec"].is_number())
      fail("BAD_PARAM", "each range needs numeric startSec and endSec");
    const double from = x["startSec"], till = x["endSec"];
    if (from < 0 || till > kMaxSeconds || till <= from) fail("BAD_PARAM", "bad range");
    Us s = std::max(toUs(from), k.sourceInUs), e = std::min(toUs(till), k.sourceOutUs);
    if (s >= e) continue;
    Us a = k.localOffset(k.reversed ? k.sourceOutUs - e : s - k.sourceInUs);
    Us b = k.localOffset(k.reversed ? k.sourceOutUs - s : e - k.sourceInUs);
    cuts.push_back({a, b});
  }
  std::sort(cuts.begin(), cuts.end());
  std::vector<std::pair<Us, Us>> keep, gone;
  Us at = 0;
  const Us dur = k.durationUs();
  for (auto [a, b] : cuts) { if (a - at >= kMinClipUs) keep.push_back({at, a}); at = std::max(at, b); }
  if (dur - at >= kMinClipUs) keep.push_back({at, dur});
  if (keep.empty()) fail("OUT_OF_RANGE", "this would remove the whole clip; use deleteClip");
  at = 0;
  for (auto [a, b] : keep) { if (a > at) gone.push_back({at, a}); at = b; }
  if (at < dur) gone.push_back({at, dur});

  auto& m = p.tracks[0].clips;
  eraseAt(m, r.index);
  json ids = json::array();
  for (size_t i = 0; i < keep.size(); ++i) {
    Clip part = k.slice(keep[i].first, keep[i].second);
    if (i) part.id = newId(p);
    if (i + 1 == keep.size()) part.transition = k.transition;
    requireLength(part);
    ids.push_back(part.id);
    insertAt(m, r.index + i, part);
  }
  // Captions and overlays follow the picture. Audio tracks (music) are left alone.
  Us removed = 0;
  for (auto [a, b] : gone) removed += b - a;
  for (auto& t : p.tracks) {
    if (t.kind != "overlay" && t.kind != "text") continue;
    for (auto& x : t.clips) {
      Us before = 0;
      for (auto [a, b] : gone) before += std::clamp(x.startUs - (k.startUs + a), Us(0), b - a);
      x.startUs -= before;
    }
    std::vector<Clip> fit;
    for (size_t i = 0; i < t.clips.size(); ++i) {
      Clip x = t.clips[i];
      if (i + 1 < t.clips.size() && x.endUs() > t.clips[i + 1].startUs)
        x = x.slice(0, t.clips[i + 1].startUs - x.startUs);
      if (x.durationUs() >= kMinClipUs) fit.push_back(x);
    }
    t.clips = fit;
  }
  p.relayout();
  return {{"clipIds", ids}, {"removedUs", removed}};
}

json freezeFrame(Ctx& c) {
  auto& p = c.p;
  const Us t = p.snap(c.a.contains("timeSec") ? toUs(c.a["timeSec"]) : p.playheadUs);
  const size_t i = mainIndexAt(p, t);
  auto& m = p.tracks[0].clips;
  const Clip k = m[i];
  const Us local = t - k.startUs, dur = k.durationUs();
  Clip f = k;
  f.id = newId(p);
  f.freezeAtUs = k.sourceTimeAt(local);
  f.sourceInUs = 0; f.sourceOutUs = toUs(c.a.value("durationSec", 3.0));
  f.speed = 1; f.reversed = false; f.muted = true; f.fadeInUs = f.fadeOutUs = 0; f.transition = {};
  for (auto& prop : kProps) if (k.keyframes.count(prop)) f.props[prop] = k.valueAt(prop, local);
  f.keyframes.clear();
  requireLength(f);
  const std::string id = f.id;
  if (local < kMinClipUs) insertAt(m, i, f);
  else if (dur - local < kMinClipUs) insertAt(m, i + 1, f);
  else {
    Clip left = k.slice(0, local), right = k.slice(local, dur);
    requireLength(left); requireLength(right);
    right.id = newId(p);
    m[i] = left; insertAt(m, i + 1, f); insertAt(m, i + 2, right);
  }
  return placed(p, id);
}

// Puts copies of clips at a time. Copies for the main track go in between: a clip under that time is cut there, and texts
// and overlays that come later move along. Copies for other tracks look for free room, so nothing is ever covered on its track.
json place(Project& p, std::vector<std::pair<size_t, Clip>> items, Us at) {
  if (items.empty()) fail("BAD_PARAM", "nothing to paste");
  at = p.snap(at);
  std::stable_sort(items.begin(), items.end(), [](auto& a, auto& b) { return a.second.startUs < b.second.startUs; });
  const Us base = items.front().second.startUs;
  auto& m = p.tracks[0].clips;
  json ids = json::array();
  std::vector<Clip> main;                       // the copies, in order
  std::vector<std::pair<Us, Us>> was;           // where their originals were
  std::map<std::string, std::string> renamed;
  for (auto& [t, k] : items) {
    const auto old = k.id; k.id = newId(p); renamed[old] = k.id;
    if (t == 0) { main.push_back(k); was.push_back({k.startUs, k.endUs()}); }
  }
  size_t first = 0;
  if (!main.empty()) {
    for (size_t i = 0; i < main.size(); ++i) {   // a transition stays when both of its clips were copied
      auto& tr = main[i].transition; auto it = renamed.find(tr.nextId);
      if (tr.type.empty() || it == renamed.end() || i + 1 == main.size() || main[i + 1].id != it->second) tr = {};
      else tr.nextId = it->second;
    }
    const Us before = p.tracks[0].clips.empty() ? 0 : m.back().endUs();
    first = m.size();
    for (size_t i = m.size(); i-- > 0;) {
      const Us local = at - m[i].startUs, dur = m[i].durationUs();
      if (local < 0 || local >= dur) continue;
      if (local < kMinClipUs) first = i;
      else if (dur - local < kMinClipUs) first = i + 1;
      else {
        Clip left = m[i].slice(0, local), right = m[i].slice(local, dur);
        right.id = newId(p); m[i] = left; insertAt(m, i + 1, right); first = i + 1;
      }
      break;
    }
    for (size_t i = 0; i < main.size(); ++i) insertAt(m, first + i, main[i]);
    p.relayout();
    const Us grew = m.back().endUs() - before;
    for (auto& t : p.tracks) if (t.kind == "overlay" || t.kind == "text")
      for (auto& x : t.clips) if (x.startUs >= at) x.startUs += grew;
  }
  for (auto& [t, k] : items) {
    ids.push_back(k.id);
    if (t == 0) continue;
    // A layer keeps its distance to the copied clip it lay on, or else to the first copy.
    Us start = at + k.startUs - base;
    for (size_t i = 0; i < was.size(); ++i)
      if (k.startUs >= was[i].first && k.startUs < was[i].second) { start = m[first + i].startUs + k.startUs - was[i].first; break; }
    k.startUs = p.snap(start); k.transition = {};
    const auto kind = kindFor(k.type);
    size_t to = t < p.tracks.size() && p.tracks[t].kind == kind && isFree(p.tracks[t], k.startUs, k.endUs()) ? t : 1;
    while (to < p.tracks.size() && !(p.tracks[to].kind == kind && isFree(p.tracks[to], k.startUs, k.endUs()))) ++to;
    if (to == p.tracks.size()) p.tracks.push_back({kind, false, false, {}});
    p.tracks[to].clips.push_back(k);
  }
  p.relayout();
  const auto r = find(p, ids[0].get<std::string>());
  return {{"clipIds", ids}, {"clipId", ids[0]}, {"startUs", r.clip.startUs}};
}

json pasteClips(Ctx& c) {
  std::vector<std::pair<size_t, Clip>> items;
  try { for (auto& x : c.a["clips"]) items.push_back({x.at("trackIndex").get<size_t>(), clipFromJson(x)}); }
  catch (const json::exception& e) { fail("BAD_PARAM", std::string("a clip cannot be read: ") + e.what()); }
  for (auto& [t, k] : items) if (t == 0 && k.type != "video" && k.type != "image") fail("BAD_PARAM", "only videos and photos go on the main track");
  return place(c.p, items, c.a.contains("timeSec") ? toUs(c.a["timeSec"]) : c.p.playheadUs);
}

json copyClips(Ctx& c) {
  std::vector<std::pair<size_t, Clip>> items; Us last = 0;
  for (auto& x : c.a["clipIds"]) {
    if (!x.is_string()) fail("BAD_PARAM", "clipIds must be a list of ids");
    auto r = find(c.p, x); items.push_back({r.track, r.clip}); last = std::max(last, r.clip.endUs());
  }
  return place(c.p, items, c.a.contains("timeSec") ? toUs(c.a["timeSec"]) : last);
}

json setTransition(Ctx& c) {
  auto& p = c.p;
  auto r = clipArg(c);
  auto& m = p.tracks[0].clips;
  if (r.track || r.index + 1 >= m.size()) fail("NO_SEAM", "there is no seam after this clip");
  const Us want = toUs(c.a.value("durationSec", 0.5));
  const Us room = std::min(m[r.index].durationUs(), m[r.index + 1].durationUs()) / 2;
  if (room < kMinTransitionUs) fail("TOO_SHORT", "the clips at this seam are too short for a transition");
  r.clip.transition = {c.a.at("type"), std::min(want, room), m[r.index + 1].id, c.a.value("strength", 1.0)};
  p.relayout();
  return {{"clipId", c.a["clipId"]}, {"appliedDurationUs", r.clip.transition.durationUs}};
}

json setTransitionAll(Ctx& c) {
  auto& m = c.p.tracks[0].clips;
  if (m.size() < 2) fail("NO_SEAM", "there are no seams yet");
  int applied = 0, skipped = 0;
  for (size_t i = 0; i + 1 < m.size(); ++i) {
    const Us room = std::min(m[i].durationUs(), m[i + 1].durationUs()) / 2;
    if (room < kMinTransitionUs) { ++skipped; continue; }
    m[i].transition = {c.a.at("type"), std::min(toUs(c.a.value("durationSec", 0.5)), room), m[i + 1].id, c.a.value("strength", 1.0)};
    ++applied;
  }
  c.p.relayout();
  return {{"applied", applied}, {"skipped", skipped}};
}

json setKeyframe(Ctx& c) {
  auto r = clipArg(c);
  const std::string prop = c.a.at("property");
  if (prop == "volume") fail("BAD_PARAM", "a clip has one volume; use setClipProperties");
  const double v = c.a.at("value");
  checkRange(prop, v);
  const Us t = c.a.contains("clipTimeSec") ? toUs(c.a["clipTimeSec"]) : c.p.playheadUs - r.clip.startUs;
  if (t < 0 || t > r.clip.durationUs()) fail("OUT_OF_RANGE", "the keyframe is outside the clip");
  auto& ks = r.clip.keyframes[prop];
  Keyframe k{t, v, c.a.value("ease", "linear")};
  auto it = std::lower_bound(ks.begin(), ks.end(), t, [](const Keyframe& f, Us x) { return f.t < x; });
  if (it != ks.end() && it->t == t) *it = k; else ks.insert(it, k);
  return {{"clipId", c.a["clipId"]}, {"count", ks.size()}};
}

json setClipProperties(Ctx& c) {
  auto r = clipArg(c);
  auto& k = r.clip; auto& a = c.a;
  for (auto& prop : kProps) if (a.contains(prop)) {
    checkRange(prop, a[prop]);
    k.props[prop] = a[prop];
    k.keyframes.erase(prop);  // a fixed value replaces the animation
  }
  if (a.contains("muted")) k.muted = a["muted"];
  if (a.contains("blendMode")) k.blendMode = a["blendMode"];
  if (a.contains("filter")) k.filter = a["filter"];
  if (a.contains("filterIntensity")) k.filterIntensity = a["filterIntensity"];
  if (a.contains("fadeInSec")) k.fadeInUs = toUs(a["fadeInSec"]);
  if (a.contains("fadeOutSec")) k.fadeOutUs = toUs(a["fadeOutSec"]);
  if (a.contains("text")) { if (k.type != "text") fail("BAD_PARAM", "not a text clip"); k.text = a["text"]; }
  if (a.contains("style")) k.style.merge_patch(a["style"]);
  if (!k.style.is_object()) k.style = json::object();
  return {{"clip", clipToJson(k)}};
}

json setSpeed(Ctx& c) {
  auto r = clipArg(c);
  auto& k = r.clip;
  if (k.type != "video" && k.type != "audio") fail("BAD_PARAM", "only video and audio have a speed");
  if (k.freezeAtUs >= 0) fail("BAD_PARAM", "a freeze frame has no speed");
  const double s = c.a.at("speed");
  const Us was = k.durationUs();
  { Clip next = k; next.speed = s; next.curve.clear(); if (next.durationUs() < kMinClipUs) fail("TOO_SHORT", "the clip would be shorter than one frame"); }
  const double f = (k.sourceOutUs - k.sourceInUs) / s / was;
  for (auto& [_, ks] : k.keyframes) {
    for (auto& x : ks) x.t = std::llround(x.t * f);
    // Extreme speed-ups can land two keyframes on one microsecond.
    ks.erase(std::unique(ks.begin(), ks.end(), [](auto& a, auto& b) { return a.t == b.t; }), ks.end());
  }
  k.speed = s; k.curve.clear();
  requireLength(k);
  if (r.track && !isFree(c.p.tracks[r.track], k.startUs, k.endUs(), k.id)) fail("COLLISION", "the slower clip would overlap the next one");
  return placed(c.p, c.a["clipId"]);
}

json setSpeedCurve(Ctx& c) {
  auto r = clipArg(c);
  auto& k = r.clip;
  if ((k.type != "video" && k.type != "audio") || k.freezeAtUs >= 0) fail("BAD_PARAM", "only moving video and audio have a speed");
  std::vector<std::pair<Us, double>> v;
  const double len = k.sourceOutUs - k.sourceInUs;
  for (auto& x : c.a["points"]) {
    if (!x.is_object() || !x.contains("at") || !x.contains("speed") || !x["at"].is_number() || !x["speed"].is_number()) fail("BAD_PARAM", "each point needs numeric at and speed");
    const double at = x["at"], sp = x["speed"];
    if (at < 0 || at > 1 || sp < .1 || sp > 100) fail("BAD_PARAM", "at is 0 to 1, speed is 0.1 to 100");
    // "at" counts from the start as seen by the viewer.
    v.push_back({k.sourceInUs + std::llround((k.reversed ? 1 - at : at) * len), sp});
  }
  std::sort(v.begin(), v.end());
  v.erase(std::unique(v.begin(), v.end(), [](auto& a, auto& b) { return a.first == b.first; }), v.end());
  if (v.size() < 2) fail("BAD_PARAM", "a curve needs at least two points");
  const Us was = k.durationUs();
  k.curve = v;
  requireLength(k);
  const double f = double(k.durationUs()) / was;
  for (auto& [_, ks] : k.keyframes) {
    for (auto& x : ks) x.t = std::llround(x.t * f);
    ks.erase(std::unique(ks.begin(), ks.end(), [](auto& a, auto& b) { return a.t == b.t; }), ks.end());
  }
  if (r.track && !isFree(c.p.tracks[r.track], k.startUs, k.endUs(), k.id)) fail("COLLISION", "the clip would overlap the next one");
  return placed(c.p, c.a["clipId"]);
}

json exportPlan(Ctx& c) {
  auto& a = c.a;
  const std::string res = a.value("resolution", "1080p"), codec = a.value("codec", "h264");
  const int s = res == "720p" ? 720 : res == "750p" ? 750 : res == "2K" ? 1440 : res == "4K" ? 2160 : 1080;
  const double r = ratioValue(c.p.ratio);
  auto even = [](double x) { return int(std::llround(x / 2)) * 2; };  // encoders need even sizes
  const int w = r >= 1 ? even(s * r) : s, h = r >= 1 ? s : even(s / r);
  const int fps = a.value("fps", c.p.fps);
  if (fps != 24 && fps != 30 && fps != 60) fail("BAD_PARAM", "fps must be 24, 30 or 60");
  const double kbps = a.contains("videoKbps") ? a["videoKbps"].get<double>()
                                              : std::round(w * double(h) * fps * (codec == "hevc" ? .11 : .18) / 1000);
  const double sec = c.p.durationUs() / 1e6;
  return {{"width", w}, {"height", h}, {"fps", fps}, {"codec", codec}, {"videoKbps", kbps}, {"audioKbps", 192},
          {"frames", std::llround(sec * fps)}, {"estimatedBytes", std::llround((kbps + 192) * 1000 / 8 * sec)}};
}

json extractAudio(Ctx& c) {
  auto& p = c.p;
  auto r = clipArg(c);
  if (r.clip.type != "video" || !r.clip.hasAudio || r.clip.freezeAtUs >= 0) fail("BAD_PARAM", "this clip has no sound to take out");
  Clip k = r.clip;
  k.id = newId(p); k.type = "audio"; k.width = k.height = 0; k.transition = {}; k.muted = false;
  k.adjustments.clear(); k.filter.clear(); k.style = {{"from", "video"}}; k.blendMode = "normal";
  k.keyframes.clear();
  r.clip.muted = true;
  size_t ti = 1;
  while (ti < p.tracks.size() && !(p.tracks[ti].kind == "audio" && isFree(p.tracks[ti], k.startUs, k.endUs()))) ++ti;
  if (ti == p.tracks.size()) p.tracks.push_back({"audio", false, false, {}});
  p.tracks[ti].clips.push_back(k);
  return placed(p, k.id);
}

json setSound(Ctx& c) {
  auto r = clipArg(c);
  if (!r.clip.hasAudio) fail("BAD_PARAM", "this clip has no sound");
  auto& s = r.clip.sound;
  if (c.a.contains("eq")) {
    auto& e = c.a["eq"];
    if (e.size() != 5) fail("BAD_PARAM", "eq needs 5 values");
    for (auto& v : e) if (!v.is_number() || std::fabs(v.get<double>()) > 15) fail("BAD_PARAM", "eq values are -15 to 15 dB");
    s["eq"] = e;
  }
  if (c.a.contains("voice")) s["voice"] = c.a["voice"];
  if (c.a.contains("duck")) s["duck"] = c.a["duck"];
  if (c.a.contains("file")) { if (c.a["file"] == "") s.erase("file"); else s["file"] = c.a["file"]; }
  if (c.a.contains("keepPitch")) s["keepPitch"] = c.a["keepPitch"];
  return {{"sound", s}};
}

const std::vector<Command>& commands() {
  const Param id{"clipId", "string", "Id of the clip", true};
  const Param time{"timeSec", "number", "Timeline time in seconds. Default: the playhead", false, 0, kMaxSeconds};
  const Param track{"trackIndex", "integer", "0 is the main track. Use the current track count to create a new track", false, 0, 1000};
  const Param trType{"type", "string", "Transition style", true, 0, 0, kTransitions};
  const Param trDur{"durationSec", "number", "Length, 0.1 to 4 seconds. Shortened automatically for short clips", false, .1, 4};
  const Param trPow{"strength", "number", "0 is a soft mix, 1 the full style", false, 0, 1};
  static const std::vector<Command> table{
    {"addClip", "Add media or text. Video and image go to the end of the main track unless index or trackIndex is given; text and stickers go to the playhead.", Kind::Edit,
     {{"type", "string", "Kind of clip", true, 0, 0, {"video", "image", "audio", "text", "sticker", "adjust"}},
      {"source", "string", "File path or URI of the media"}, {"text", "string", "Content of a text clip"},
      {"width", "integer", "Intrinsic pixel width", false, 1, 32768}, {"height", "integer", "Intrinsic pixel height", false, 1, 32768},
      {"sourceDurationSec", "number", "Full length of the video or audio file", false, 0, kMaxSeconds},
      {"durationSec", "number", "Length to use", false, 0.016, kMaxSeconds}, {"hasAudio", "boolean", "Whether a video has sound"},
      track, {"index", "integer", "Position on the main track", false, 0, 100000},
      {"startSec", "number", "Start time on any track above 0", false, 0, kMaxSeconds},
      {"underTexts", "boolean", "With startSec: lay it right above the main track, below texts and other layers"},
      {"style", "object", "Text style, passed to the text renderer"}}, addClip},
    {"deleteClip", "Remove a clip. The main track closes the gap by itself.", Kind::Edit, {id}, [](Ctx& c) -> json {
       auto r = clipArg(c); eraseAt(c.p.tracks[r.track].clips, r.index); c.p.relayout(); return json::object(); }},
    {"splitClip", "Cut a clip in two at a time.", Kind::Edit, {{"clipId", "string", "Default: the main-track clip at that time"}, time}, splitClip},
    {"trimClip", "Set which part of the source file is used. Can also extend a clip again.", Kind::Edit,
     {id, {"sourceInSec", "number", "First used second of the source", false, 0, kMaxSeconds},
      {"sourceOutSec", "number", "Last used second of the source", false, 0, kMaxSeconds}}, trimClip},
    {"moveClip", "Reorder a clip or move it to another track.", Kind::Edit,
     {id, track, {"index", "integer", "New position, main track only", false, 0, 100000},
      {"startSec", "number", "New start, other tracks only", false, 0, kMaxSeconds}}, moveClip},
    {"closeGaps", "Move the clips of an overlay, text or audio track together so no empty space is left between them. The main track never has gaps.", Kind::Edit,
     {{"trackIndex", "integer", "Track above 0", true, 1, 1000}}, [](Ctx& c) -> json {
       size_t i = c.a["trackIndex"]; if (i >= c.p.tracks.size()) fail("TRACK_NOT_FOUND", "no such track");
       auto& v = c.p.tracks[i].clips; Us closed = 0;
       for (size_t k = 1; k < v.size(); ++k) { closed += v[k].startUs - v[k - 1].endUs(); v[k].startUs = v[k - 1].endUs(); }
       return {{"closedUs", closed}}; }},
    {"duplicateClip", "Copy a clip with its effects and keyframes and place the copy after it.", Kind::Edit, {id}, [](Ctx& c) -> json {
       auto r = clipArg(c); Clip k = r.clip; k.id = newId(c.p); k.transition = {}; k.startUs = r.clip.endUs();
       const auto nid = k.id; const auto kind = c.p.tracks[r.track].kind;
       if (r.track && !isFree(c.p.tracks[r.track], k.startUs, k.endUs())) {
         // Always right after the clip: when something is there already, on another row.
         size_t i = 1;
         while (i < c.p.tracks.size() && !(c.p.tracks[i].kind == kind && isFree(c.p.tracks[i], k.startUs, k.endUs()))) ++i;
         if (i == c.p.tracks.size()) c.p.tracks.push_back({kind, false, false, {}});
         auto& v = c.p.tracks[i].clips;
         v.insert(std::find_if(v.begin(), v.end(), [&](const Clip& x) { return x.startUs > k.startUs; }), k);
         return placed(c.p, nid);
       }
       insertAt(c.p.tracks[r.track].clips, r.index + 1, k); return placed(c.p, nid); }},
    {"copyClips", "Copy clips with everything on them and paste the copies at a time, keeping their spacing. Nothing is overwritten: on the main track what follows moves back.", Kind::Edit,
     {{"clipIds", "array", "Ids of the clips to copy", true}, {"timeSec", "number", "Where the first copy starts. Default: right after the last of them", false, 0, kMaxSeconds}}, copyClips},
    {"pasteClips", "For the app's own clipboard: paste clips that were read earlier with getProject.", Kind::Edit,
     {{"clips", "array", "Whole clips, each with its trackIndex", true}, time}, pasteClips},
    {"cutRanges", "Remove several parts of one main-track clip at once, such as silences or bad takes. Captions and overlays shift with the picture; music does not.", Kind::Edit,
     {id, {"ranges", "array", "List of {startSec, endSec} in SOURCE file time", true}}, cutRanges},
    {"freezeFrame", "Hold the frame at a time on the main track.", Kind::Edit, {time, {"durationSec", "number", "Length of the hold", false, .1, 60}}, freezeFrame},
    {"setSpeed", "Change constant playback speed.", Kind::Edit, {id, {"speed", "number", "1 is normal", true, .1, 100}}, setSpeed},
    {"setSpeedCurve", "Let the speed change during the clip, for example slow in the middle.", Kind::Edit,
     {id, {"points", "array", "List of {at, speed}; at runs from 0 (start) to 1 (end)", true}}, setSpeedCurve},
    {"setLook", "Change crop, flip, colour, green screen, mask or frame of a clip. Given fields are merged; null removes one.", Kind::Edit,
     {id, {"look", "object", "crop [left, top, right, bottom] as fractions; flipH, flipV; hsl; curves; wheels; lut; key; mask; frame", true}}, [](Ctx& c) -> json {
       auto r = clipArg(c); r.clip.look.merge_patch(c.a["look"]); if (!r.clip.look.is_object()) r.clip.look = json::object();
       auto it = r.clip.look.find("crop");
       if (it != r.clip.look.end()) {
         if (!it->is_array() || it->size() != 4) fail("BAD_PARAM", "crop needs 4 numbers");
         for (auto& v : *it) if (!v.is_number() || v.get<double>() < 0 || v.get<double>() > .95) fail("BAD_PARAM", "crop values are 0 to 0.95");
         auto& q = *it; if (q[0].get<double>() + q[2].get<double>() > .95 || q[1].get<double>() + q[3].get<double>() > .95) fail("BAD_PARAM", "nothing would be left");
       }
       return {{"look", r.clip.look}}; }},
    {"setReversed", "Play a clip backwards or forwards.", Kind::Edit, {id, {"reversed", "boolean", "true for backwards", true}}, [](Ctx& c) -> json {
       auto r = clipArg(c); r.clip.reversed = c.a["reversed"]; return json::object(); }},
    {"setClipProperties", "Set position, look, sound or text. Position is a fraction of the canvas from its centre. A fixed value removes that property's keyframes.", Kind::Edit,
     {id, {"x", "number", "Horizontal offset"}, {"y", "number", "Vertical offset"}, {"scale", "number", "1 fits the canvas"},
      {"rotation", "number", "Degrees"}, {"opacity", "number", "0 to 1"}, {"volume", "number", "0 to 10, 1 is unchanged"},
      {"maskX", "number", "Mask centre, a fraction of the clip's width from its middle"}, {"maskY", "number", "The same downwards"},
      {"maskSize", "number", "Mask size, 1 is unchanged"}, {"maskRotation", "number", "Degrees"},
      {"muted", "boolean", "Silence the clip"}, {"blendMode", "string", "How it mixes with layers below", false, 0, 0, kBlends},
      {"filter", "string", "Filter id, empty for none"}, {"filterIntensity", "number", "0 to 1", false, 0, 1},
      {"fadeInSec", "number", "Fade in", false, 0, 60}, {"fadeOutSec", "number", "Fade out", false, 0, 60},
      {"text", "string", "New text"}, {"style", "object", "Style fields to change"}}, setClipProperties},
    {"setAdjustment", "Set one colour adjustment. 0 removes it.", Kind::Edit,
     {id, {"name", "string", "Which adjustment", true, 0, 0, kAdjust}, {"value", "number", "-1 to 1", true, -1, 1}}, [](Ctx& c) -> json {
       auto r = clipArg(c); const std::string n = c.a["name"]; const double v = c.a["value"];
       if (v == 0) r.clip.adjustments.erase(n); else r.clip.adjustments[n] = v; return json::object(); }},
    {"extractAudio", "Put a video's sound on its own audio track and mute the video.", Kind::Edit, {id}, extractAudio},
    {"setSound", "Change how a clip sounds.", Kind::Edit,
     {id, {"eq", "array", "5 gains in dB for 60, 230, 910, 3600 and 14000 Hz"},
      {"voice", "string", "Voice effect", false, 0, 0, {"none", "deep", "chipmunk", "robot", "echo", "hall", "phone", "radio", "monster"}},
      {"file", "string", "A processed copy of the same sound to play instead; empty for the original"},
      {"keepPitch", "boolean", "Keep the natural pitch when the speed changes"},
      {"duck", "boolean", "Lower this clip while speech from other clips is heard"}}, setSound},
    {"setMarkers", "Store beat markers of a clip, for snapping cuts to the music.", Kind::Edit,
     {id, {"timesSec", "array", "Times in SOURCE file seconds", true}}, [](Ctx& c) -> json {
       auto r = clipArg(c); std::vector<Us> m;
       for (auto& t : c.a["timesSec"]) { if (!t.is_number() || t.get<double>() < 0 || t.get<double>() > kMaxSeconds) fail("BAD_PARAM", "bad time"); m.push_back(toUs(t)); }
       std::sort(m.begin(), m.end()); r.clip.markers = m; return {{"count", m.size()}}; }},
    {"setKeyframe", "Add or replace a keyframe.", Kind::Edit,
     {id, {"property", "string", "What to animate", true, 0, 0, kProps}, {"value", "number", "Value at this time", true},
      {"clipTimeSec", "number", "Seconds from the clip start. Default: the playhead", false, 0, kMaxSeconds},
      {"ease", "string", "Curve to the next keyframe", false, 0, 0, kEases}}, setKeyframe},
    {"clearKeyframes", "Remove all keyframes of one property.", Kind::Edit, {id, {"property", "string", "Property", true, 0, 0, kProps}}, [](Ctx& c) -> json {
       auto r = clipArg(c); r.clip.keyframes.erase(c.a["property"].get<std::string>()); return json::object(); }},
    {"setEase", "Choose how a clip moves from the keyframe at one moment to the next one.", Kind::Edit,
     {id, {"clipTimeSec", "number", "Seconds from the clip start", true, 0, kMaxSeconds}, {"ease", "string", "Curve to the next keyframe", true, 0, 0, kEases}},
     [](Ctx& c) -> json {
       auto r = clipArg(c); const Us t = toUs(c.a["clipTimeSec"]), near = 1000000 / c.p.fps / 2 + 1; int n = 0;
       for (auto& [prop, ks] : r.clip.keyframes) for (auto& k : ks) if (std::llabs(k.t - t) <= near) { k.ease = c.a["ease"]; ++n; }
       if (!n) fail("NOT_FOUND", "there is no keyframe here");
       return {{"changed", n}}; }},
    {"removeKeyframe", "Remove the keyframes of position, size, rotation and opacity at one moment, or those of the mask.", Kind::Edit,
     {id, {"clipTimeSec", "number", "Seconds from the clip start", true, 0, kMaxSeconds}, {"mask", "boolean", "Those of the mask instead"}}, [](Ctx& c) -> json {
       auto r = clipArg(c); const Us t = toUs(c.a["clipTimeSec"]), near = 1000000 / c.p.fps / 2 + 1; int gone = 0;
       const std::vector<std::string> own{"x", "y", "scale", "rotation", "opacity"}, masks{"maskX", "maskY", "maskSize", "maskRotation"};
       for (const auto& prop : c.a.value("mask", false) ? masks : own) {
         auto it = r.clip.keyframes.find(prop);
         if (it == r.clip.keyframes.end()) continue;
         auto& ks = it->second;
         auto k = std::find_if(ks.begin(), ks.end(), [&](const Keyframe& f) { return std::llabs(f.t - t) <= near; });
         if (k == ks.end()) continue;
         if (ks.size() == 1) r.clip.props[prop] = k->v;   // the last one leaves the picture as it is
         ks.erase(k); ++gone;
         if (ks.empty()) r.clip.keyframes.erase(it);
       }
       if (!gone) fail("NOT_FOUND", "there is no keyframe here");
       return {{"removed", gone}}; }},
    {"setTransition", "Put a transition on the seam after a main-track clip. The two clips overlap for its length.", Kind::Edit, {id, trType, trDur, trPow}, setTransition},
    {"removeTransition", "Turn the seam after a clip back into a plain cut.", Kind::Edit, {id}, [](Ctx& c) -> json {
       auto r = clipArg(c); r.clip.transition = {}; c.p.relayout(); return json::object(); }},
    {"setTransitionAll", "Apply one transition to every seam.", Kind::Edit, {trType, trDur, trPow}, setTransitionAll},
    {"setCanvas", "Change canvas ratio, frame rate or background.", Kind::Edit,
     {{"ratio", "string", "Canvas ratio", false, 0, 0, {"9:16", "16:9", "1:1", "4:5", "2.35:1"}}, {"fps", "integer", "24, 30 or 60", false, 24, 60},
      {"background", "object", "{type: solid|blur|gradient|image, ...}"}}, [](Ctx& c) -> json {
       if (c.a.contains("ratio")) c.p.ratio = c.a["ratio"];
       if (c.a.contains("fps")) { int f = c.a["fps"]; if (f != 24 && f != 30 && f != 60) fail("BAD_PARAM", "fps must be 24, 30 or 60"); c.p.fps = f; }
       if (c.a.contains("background")) {
         auto& b = c.a["background"]; const auto t = b.contains("type") && b["type"].is_string() ? b["type"].get<std::string>() : "";
         if (t != "solid" && t != "blur" && t != "gradient" && t != "image") fail("BAD_PARAM", "background.type must be solid, blur, gradient or image");
         c.p.background = b; }
       return json::object(); }},
    {"setTrack", "Mute or hide a whole track.", Kind::Edit,
     {{"trackIndex", "integer", "Track", true, 0, 1000}, {"muted", "boolean", "Silence it"}, {"hidden", "boolean", "Hide it"}}, [](Ctx& c) -> json {
       size_t i = c.a["trackIndex"]; if (i >= c.p.tracks.size()) fail("TRACK_NOT_FOUND", "no such track");
       if (c.a.contains("muted")) c.p.tracks[i].muted = c.a["muted"];
       if (c.a.contains("hidden")) c.p.tracks[i].hidden = c.a["hidden"];
       return json::object(); }},
    {"renameProject", "Rename the project.", Kind::Edit, {{"name", "string", "New name", true}}, [](Ctx& c) -> json { c.p.name = c.a["name"]; return json::object(); }},
    {"setPlayhead", "Move the playhead. Saved, but not part of undo.", Kind::View, {{"timeSec", "number", "Time", true, 0, kMaxSeconds}}, [](Ctx& c) -> json {
       c.p.playheadUs = std::min(c.p.snap(toUs(c.a["timeSec"])), c.p.durationUs()); return {{"playheadUs", c.p.playheadUs}}; }},
    {"getProject", "Read the whole project.", Kind::Query, {}, [](Ctx& c) -> json { return toJson(c.p); }},
    {"getFrame", "Read every visible layer and sound at a time.", Kind::Query, {time}, [](Ctx& c) -> json {
       return evaluateFrame(c.p, c.a.contains("timeSec") ? toUs(c.a["timeSec"]) : c.p.playheadUs); }},
    {"getSeamPreview", "Read the loop to play when a seam is tapped: from half a second before the cut to half a second after it, or longer around a long transition.", Kind::Query, {id}, [](Ctx& c) -> json {
       auto r = clipArg(c); auto& m = c.p.tracks[0].clips;
       if (r.track || r.index + 1 >= m.size()) fail("NO_SEAM", "there is no seam after this clip");
       const Us seam = r.clip.endUs() - r.clip.transition.durationUs / 2;
       const Us side = std::max(Us(500000), r.clip.transition.durationUs / 2 + 250000);
       return {{"seamUs", seam}, {"playheadUs", std::max(Us(0), seam - side)},
               {"loopStartUs", std::max(Us(0), seam - side)}, {"loopEndUs", std::min(c.p.durationUs(), seam + side)}}; }},
    {"getExportPlan", "Work out export size, bitrate and estimated file size.", Kind::Query,
     {{"resolution", "string", "Short side", false, 0, 0, {"720p", "750p", "1080p", "2K", "4K"}}, {"fps", "integer", "24, 30 or 60", false, 24, 60},
      {"codec", "string", "Video codec", false, 0, 0, {"h264", "hevc"}}, {"videoKbps", "number", "Custom bitrate", false, 100, 400000}}, exportPlan},
  };
  return table;
}

void checkParams(const Command& cmd, const json& a) {
  if (!a.is_object()) fail("BAD_PARAM", "params must be an object");
  for (auto& [key, v] : a.items()) {
    auto it = std::find_if(cmd.params.begin(), cmd.params.end(), [&, k = key](auto& p) { return p.name == k; });
    if (it == cmd.params.end()) fail("BAD_PARAM", cmd.name + " has no parameter " + key);
    const bool ok = it->type == "string" ? v.is_string() : it->type == "number" ? v.is_number()
                  : it->type == "integer" ? v.is_number_integer() : it->type == "boolean" ? v.is_boolean()
                  : it->type == "object" ? v.is_object() : v.is_array();
    if (!ok) fail("BAD_PARAM", key + " must be of type " + it->type);
    if (v.is_number() && (v.get<double>() < it->min || v.get<double>() > it->max)) fail("BAD_PARAM", key + " is out of range");
    if (!it->options.empty() && std::find(it->options.begin(), it->options.end(), v.get<std::string>()) == it->options.end())
      fail("BAD_PARAM", key + " has an unknown value");
  }
  for (auto& p : cmd.params) if (p.required && !a.contains(p.name)) fail("BAD_PARAM", cmd.name + " needs " + p.name);
}

// Lets later batch steps use earlier results: "$0.clipId" is the clipId returned by step 0.
void resolveRefs(json& v, const json& results) {
  if (v.is_structured()) { for (auto& x : v) resolveRefs(x, results); return; }
  if (!v.is_string()) return;
  const std::string s = v;
  const auto dot = s.find('.');
  if (s.size() < 4 || s[0] != '$' || dot == std::string::npos || dot < 2 || dot > 6 ||
      !std::all_of(s.begin() + 1, s.begin() + long(dot), [](unsigned char c) { return std::isdigit(c); })) return;
  const size_t i = std::stoul(s.substr(1, dot - 1));
  const auto key = s.substr(dot + 1);
  if (i >= results.size() || !results[i].contains(key)) fail("BAD_PARAM", "nothing to fill in for " + s);
  v = json(results[i][key]);
}
} // namespace

json CutvexEngine::run(const std::string& name, const json& a) {
  if ((name == "undo" || name == "redo")) {
    auto &from = name == "undo" ? undo_ : redo_, &to = name == "undo" ? redo_ : undo_;
    if (from.empty()) fail(name == "undo" ? "NOTHING_TO_UNDO" : "NOTHING_TO_REDO", "history is empty");
    to.push_back(std::move(p_)); p_ = std::move(from.back()); from.pop_back();
    store();
    return {{"canUndo", !undo_.empty()}, {"canRedo", !redo_.empty()}};
  }
  // Joins the last edit to the one before it, so that dragging a slider is one step back.
  if (name == "joinEdits") {
    if (undo_.size() > 1) undo_.pop_back();
    return json::object();
  }
  auto commit = [&](Project next) {
    auto& t = next.tracks;  // an emptied layer disappears
    t.erase(std::remove_if(t.begin() + 1, t.end(), [](const Track& x) { return x.clips.empty(); }), t.end());
    next.validate();  // last line of defence: a broken state is never kept
    undo_.push_back(std::move(p_));
    if (undo_.size() > kUndoDepth) undo_.pop_front();
    redo_.clear();
    p_ = std::move(next);
    store();
  };
  if (name == "batch") {
    if (!a.is_object() || !a.contains("commands") || !a["commands"].is_array() || a["commands"].empty())
      fail("BAD_PARAM", "batch needs a non-empty commands list");
    Project next = p_;
    json results = json::array();
    bool edits = false;
    for (auto& s : a["commands"]) {
      const std::string at = "step " + std::to_string(results.size()) + ": ";
      try {
        if (!s.is_object() || !s.contains("command") || !s["command"].is_string()) fail("BAD_REQUEST", "missing command");
        const std::string n = s["command"];
        auto it = std::find_if(commands().begin(), commands().end(), [&](auto& c) { return c.name == n; });
        if (it == commands().end()) fail("UNKNOWN_COMMAND", "cannot use " + n + " in a batch");
        json params = s.value("params", json::object());
        resolveRefs(params, results);
        checkParams(*it, params);
        Ctx c{next, params};
        json r = it->fn(c);
        results.push_back(std::move(r));
        edits |= it->kind != Kind::Query;
      } catch (Error& e) { throw Error{e.code, at + e.message}; }
    }
    if (edits) commit(std::move(next));
    return {{"results", results}};
  }
  auto it = std::find_if(commands().begin(), commands().end(), [&](auto& c) { return c.name == name; });
  if (it == commands().end()) fail("UNKNOWN_COMMAND", "unknown command " + name);
  checkParams(*it, a);
  if (it->kind == Kind::Query) { Ctx c{p_, a}; return it->fn(c); }
  Project next = p_;
  Ctx c{next, a};
  json r = it->fn(c);
  if (it->kind == Kind::View) { p_ = std::move(next); store(); }
  else commit(std::move(next));
  return r;
}

void CutvexEngine::store() {
  ++revision_;
  p_.playheadUs = std::min(p_.playheadUs, p_.durationUs());
  if (saver_) saver_->submit(p_);
}

json CutvexEngine::executeCommand(const json& q) {
  std::lock_guard l(m_);
  auto error = [&](const std::string& c, const std::string& m) {
    return json{{"ok", false}, {"revision", revision_}, {"error", {{"code", c}, {"message", m}}}};
  };
  try {
    if (!q.is_object() || !q.contains("command") || !q["command"].is_string()) return error("BAD_REQUEST", "missing command");
    json r = run(q["command"], q.value("params", json::object()));
    return {{"ok", true}, {"revision", revision_}, {"result", std::move(r)}};
  } catch (const Error& e) { return error(e.code, e.message);
  } catch (const std::exception& e) { return error("INTERNAL", e.what()); }
}
std::string CutvexEngine::executeCommand(const std::string& s) {
  json q = json::parse(s, nullptr, false);
  if (q.is_discarded()) return R"({"ok":false,"error":{"code":"BAD_REQUEST","message":"not valid JSON"}})";
  return executeCommand(q).dump();
}

json CutvexEngine::open(const std::string& path) {
  std::lock_guard l(m_);
  saver_.reset();  // finishes writing the previous draft
  std::string source = "new";
  Project next;
  bool damaged = false;
  for (auto& [file, label] : {std::pair{path, "draft"}, std::pair{path + ".bak", "backup"}}) {
    std::ifstream f(file);
    if (!f) continue;
    std::stringstream ss; ss << f.rdbuf();
    try {
      json j = json::parse(ss.str());
      next = projectFromJson(j); source = label; break;
    } catch (const std::exception&) { damaged = true;
    } catch (const Error& e) {
      if (e.code == "UNSUPPORTED_VERSION") return {{"ok", false}, {"error", {{"code", e.code}, {"message", e.message}}}};
      damaged = true;
    }
  }
  // Never let a fresh project silently overwrite a draft we could not read.
  if (source == "new" && damaged) return {{"ok", false}, {"error", {{"code", "DAMAGED_DRAFT"}, {"message", "the draft and its backup cannot be read"}}}};
  p_ = std::move(next);
  undo_.clear(); redo_.clear(); ++revision_;
  saver_ = std::make_unique<AutoSaver>(path);
  return {{"ok", true}, {"revision", revision_}, {"result", {{"loadedFrom", source}, {"playheadUs", p_.playheadUs}}}};
}
bool CutvexEngine::flush() { std::lock_guard l(m_); return !saver_ || saver_->flush(); }
Project CutvexEngine::snapshot() const { std::lock_guard l(m_); return p_; }

json CutvexEngine::toolSchema() {
  json tools = json::array();
  for (auto& c : commands()) {
    json props = json::object(), req = json::array();
    for (auto& p : c.params) {
      json s{{"type", p.type}, {"description", p.desc}};
      if (!p.options.empty()) s["enum"] = p.options;
      else if (p.max < 1e9) { s["minimum"] = p.min; s["maximum"] = p.max; }
      if (p.name == "clipIds") s["items"] = {{"type", "string"}};
      if (p.name == "clips") s["items"] = {{"type", "object"}};
      if (p.name == "eq" || p.name == "timesSec") s["items"] = {{"type", "number"}};
      if (p.name == "points") s["items"] = {{"type", "object"}, {"required", {"at", "speed"}}, {"properties", {{"at", {{"type", "number"}}}, {"speed", {{"type", "number"}}}}}};
      if (p.name == "ranges") s["items"] = {{"type", "object"}, {"required", {"startSec", "endSec"}},
          {"properties", {{"startSec", {{"type", "number"}}}, {"endSec", {{"type", "number"}}}}}};
      props[p.name] = s;
      if (p.required) req.push_back(p.name);
    }
    tools.push_back({{"name", c.name}, {"description", c.desc},
                     {"input_schema", {{"type", "object"}, {"properties", props}, {"required", req}, {"additionalProperties", false}}}});
  }
  const json none{{"type", "object"}, {"properties", json::object()}};
  tools.push_back({{"name", "undo"}, {"description", "Undo the last edit or batch."}, {"input_schema", none}});
  tools.push_back({{"name", "redo"}, {"description", "Redo."}, {"input_schema", none}});
  tools.push_back({{"name", "batch"},
    {"description", "Run several commands as one all-or-nothing edit and one undo step. Use \"$0.clipId\" to refer to a value returned by step 0."},
    {"input_schema", {{"type", "object"}, {"required", {"commands"}}, {"properties", {{"commands", {{"type", "array"},
      {"items", {{"type", "object"}, {"required", {"command"}}, {"properties", {{"command", {{"type", "string"}}}, {"params", {{"type", "object"}}}}}}}}}}}}}});
  return tools;
}
} // namespace cutvex
