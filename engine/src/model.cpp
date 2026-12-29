#include "cutvex/model.hpp"
#include <algorithm>
#include <cmath>
#include <set>

namespace cutvex {
namespace {
double ease(const std::string& e, double p) {
  if (e == "hold") return 0;
  if (e == "easeIn") return p * p * p;
  if (e == "easeOut") return 1 - std::pow(1 - p, 3);
  if (e == "easeInOut") return p < .5 ? 4 * p * p * p : 1 - std::pow(-2 * p + 2, 3) / 2;
  if (e == "bounce") {
    const double n = 7.5625, d = 2.75;
    if (p < 1 / d) return n * p * p;
    if (p < 2 / d) { p -= 1.5 / d; return n * p * p + .75; }
    if (p < 2.5 / d) { p -= 2.25 / d; return n * p * p + .9375; }
    p -= 2.625 / d; return n * p * p + .984375;
  }
  return p;
}
double defaultProp(const std::string& p) {
  return p == "scale" || p == "maskSize" || p == "opacity" || p == "volume" ? 1.0 : 0.0;
}
} // namespace

double ratioValue(const std::string& r) {
  static const std::map<std::string, double> m{
      {"9:16", 9. / 16}, {"16:9", 16. / 9}, {"1:1", 1}, {"4:5", .8}, {"2.35:1", 2.35}};
  auto it = m.find(r);
  if (it == m.end()) throw Error{"INVALID_PROJECT", "unknown canvas ratio " + r};
  return it->second;
}

// With a speed curve, the time one source microsecond takes (1 / speed) runs in straight lines
// between the points. That keeps sums and inverses exact, so splitting never shifts a frame.
double Clip::playTime(double from, double to) const {
  if (curve.empty()) return (to - from) / speed;
  auto slow = [&](size_t i) { return 1 / curve[i].second; };
  double sum = 0;
  if (from < curve.front().first) { double e = std::min<double>(to, curve.front().first); sum += (e - from) * slow(0); from = e; }
  for (size_t i = 0; i + 1 < curve.size() && from < to; ++i) {
    const double a = curve[i].first, b = curve[i + 1].first;
    if (from >= b) continue;
    const double e = std::min(to, b), k = (slow(i + 1) - slow(i)) / (b - a);
    sum += (e - from) * (slow(i) + k * ((from + e) / 2 - a));
    from = e;
  }
  if (from < to) sum += (to - from) * slow(curve.size() - 1);
  return sum;
}

Us Clip::durationUs() const { return std::llround(playTime(sourceInUs, sourceOutUs)); }

Us Clip::sourceOffset(Us local) const {
  if (curve.empty()) return std::llround(local * speed);
  double lo = 0, hi = sourceOutUs - sourceInUs;
  for (int i = 0; i < 48 && hi - lo > .25; ++i) {
    const double m = (lo + hi) / 2;
    const double t = reversed ? playTime(sourceOutUs - m, sourceOutUs) : playTime(sourceInUs, sourceInUs + m);
    (t < local ? lo : hi) = m;
  }
  return std::llround((lo + hi) / 2);
}

Us Clip::localOffset(Us source) const {
  return std::llround(reversed ? playTime(sourceOutUs - source, sourceOutUs) : playTime(sourceInUs, sourceInUs + source));
}

Us Clip::sourceTimeAt(Us local) const {
  if (freezeAtUs >= 0) return freezeAtUs;
  Us d = sourceOffset(local);
  return std::clamp(reversed ? sourceOutUs - d : sourceInUs + d, sourceInUs, sourceOutUs);
}

double Clip::valueAt(const std::string& prop, Us local) const {
  auto k = keyframes.find(prop);
  if (k == keyframes.end() || k->second.empty()) {
    auto p = props.find(prop);
    return p == props.end() ? defaultProp(prop) : p->second;
  }
  const auto& v = k->second;
  auto hi = std::upper_bound(v.begin(), v.end(), local,
                             [](Us t, const Keyframe& f) { return t < f.t; });
  if (hi == v.begin()) return v.front().v;
  if (hi == v.end()) return v.back().v;
  const auto& a = *(hi - 1);
  double p = double(local - a.t) / double(hi->t - a.t);
  return a.v + (hi->v - a.v) * ease(a.ease, p);
}

Clip Clip::slice(Us from, Us to) const {
  Clip c = *this;
  const Us dur = durationUs();
  // Clip edges use the exact stored source edge, so repeated edits never drift.
  auto offset = [&](Us l) { return l <= 0 ? Us(0) : l >= dur ? sourceOutUs - sourceInUs : sourceOffset(l); };
  Us a = offset(from), b = offset(to);
  if (reversed) { c.sourceInUs = sourceOutUs - b; c.sourceOutUs = sourceOutUs - a; }
  else { c.sourceInUs = sourceInUs + a; c.sourceOutUs = sourceInUs + b; }
  // Keep every keyframe and only move the origin: eased curves stay exactly the same.
  for (auto& [_, ks] : c.keyframes) for (auto& k : ks) k.t -= from;
  if (from > 0) c.fadeInUs = 0;
  if (to < dur) { c.fadeOutUs = 0; c.transition = {}; }
  c.startUs = startUs + from;
  return c;
}

Us Project::durationUs() const {
  Us d = 0;
  for (auto& t : tracks) for (auto& c : t.clips) d = std::max(d, c.endUs());
  return d;
}

Us Project::snap(Us t) const {
  return std::llround(double(std::llround(double(t) * fps / 1e6)) * 1e6 / fps);
}

void Project::relayout() {
  auto& m = tracks[0].clips;
  Us cursor = 0;
  for (size_t i = 0; i < m.size(); ++i) {
    m[i].startUs = cursor;
    auto& tr = m[i].transition;
    if (!tr.type.empty()) {
      if (i + 1 == m.size() || m[i + 1].id != tr.nextId) tr = {};
      else {
        // At most half of either neighbour, so two seams can never overlap.
        tr.durationUs = std::min({tr.durationUs, m[i].durationUs() / 2, m[i + 1].durationUs() / 2});
        if (tr.durationUs < kMinTransitionUs) tr = {};
      }
    }
    cursor += m[i].durationUs() - tr.durationUs;
  }
  for (size_t i = 1; i < tracks.size(); ++i)
    std::stable_sort(tracks[i].clips.begin(), tracks[i].clips.end(),
                     [](const Clip& a, const Clip& b) { return a.startUs < b.startUs; });
}

void Project::validate() const {
  auto need = [](bool ok, const std::string& m) { if (!ok) throw Error{"INVALID_PROJECT", m}; };
  need(!tracks.empty() && tracks[0].kind == "main", "track 0 must be the main track");
  need(fps == 24 || fps == 30 || fps == 60, "fps must be 24, 30 or 60");
  ratioValue(ratio);
  std::set<std::string> ids;
  for (size_t i = 0; i < tracks.size(); ++i) {
    auto& t = tracks[i];
    need(i == 0 || t.kind == "overlay" || t.kind == "text" || t.kind == "audio", "bad track kind");
    Us prevEnd = 0;
    for (size_t j = 0; j < t.clips.size(); ++j) {
      auto& c = t.clips[j];
      need(ids.insert(c.id).second, "duplicate clip id " + c.id);
      need(std::isfinite(c.speed) && c.speed >= .1 && c.speed <= 100, "speed out of range");
      need(c.sourceInUs >= 0 && c.durationUs() >= kMinClipUs, "clip " + c.id + " is too short");
      need(!c.sourceDurationUs || c.freezeAtUs >= 0 || c.sourceOutUs <= c.sourceDurationUs,
           "clip " + c.id + " runs past its source");
      need(c.startUs >= 0, "negative clip start");
      for (size_t k = 0; k < c.curve.size(); ++k)
        need(c.curve[k].second >= .1 && c.curve[k].second <= 100 && (!k || c.curve[k].first > c.curve[k - 1].first), "bad speed curve");
      if (i == 0) {
        need(c.startUs == prevEnd, "main track has a gap");
        need(c.transition.type.empty() ||
             (j + 1 < t.clips.size() && t.clips[j + 1].id == c.transition.nextId &&
              c.transition.durationUs >= kMinTransitionUs && c.transition.durationUs <= kMaxTransitionUs),
             "transition without a seam");
        prevEnd = c.endUs() - c.transition.durationUs;
      } else {
        need(c.startUs >= prevEnd, "clips overlap on track " + std::to_string(i));
        need(c.transition.type.empty(), "transition off the main track");
        prevEnd = c.endUs();
      }
      for (auto& [_, ks] : c.keyframes)
        for (size_t k = 1; k < ks.size(); ++k) need(ks[k - 1].t < ks[k].t, "keyframes out of order");
    }
  }
}

json clipToJson(const Clip& c) {
  json kf = json::object();
  for (auto& [p, ks] : c.keyframes) {
    json a = json::array();
    for (auto& k : ks) a.push_back({{"tUs", k.t}, {"v", k.v}, {"ease", k.ease}});
    kf[p] = a;
  }
  json j{{"id", c.id}, {"type", c.type}, {"source", c.source}, {"text", c.text},
         {"width", c.width}, {"height", c.height}, {"hasAudio", c.hasAudio},
         {"sourceDurationUs", c.sourceDurationUs}, {"sourceInUs", c.sourceInUs},
         {"sourceOutUs", c.sourceOutUs}, {"startUs", c.startUs}, {"durationUs", c.durationUs()},
         {"freezeAtUs", c.freezeAtUs}, {"speed", c.speed}, {"reversed", c.reversed},
         {"muted", c.muted}, {"props", c.props}, {"keyframes", kf},
         {"adjustments", c.adjustments}, {"filter", c.filter},
         {"filterIntensity", c.filterIntensity}, {"blendMode", c.blendMode},
         {"fadeInUs", c.fadeInUs}, {"fadeOutUs", c.fadeOutUs}, {"style", c.style}, {"sound", c.sound},
         {"markers", c.markers}, {"look", c.look}, {"curve", c.curve}};
  if (!c.transition.type.empty())
    j["transition"] = {{"type", c.transition.type}, {"durationUs", c.transition.durationUs},
                       {"nextId", c.transition.nextId}, {"strength", c.transition.strength}};
  return j;
}

json toJson(const Project& p) {
  json tracks = json::array();
  for (auto& t : p.tracks) {
    json cs = json::array();
    for (auto& c : t.clips) cs.push_back(clipToJson(c));
    tracks.push_back({{"kind", t.kind}, {"muted", t.muted}, {"hidden", t.hidden}, {"clips", cs}});
  }
  return {{"schemaVersion", 1}, {"name", p.name}, {"ratio", p.ratio}, {"fps", p.fps},
          {"background", p.background}, {"playheadUs", p.playheadUs}, {"nextId", p.nextId},
          {"durationUs", p.durationUs()}, {"tracks", tracks}};
}

Clip clipFromJson(const json& x) {
  Clip c;
  c.id = x.at("id"); c.type = x.at("type"); c.source = x.at("source"); c.text = x.at("text");
  c.width = x.at("width"); c.height = x.at("height"); c.hasAudio = x.at("hasAudio");
  c.sourceDurationUs = x.at("sourceDurationUs"); c.sourceInUs = x.at("sourceInUs");
  c.sourceOutUs = x.at("sourceOutUs"); c.startUs = x.at("startUs"); c.freezeAtUs = x.at("freezeAtUs");
  c.speed = x.at("speed"); c.reversed = x.at("reversed"); c.muted = x.at("muted");
  c.props = x.at("props").get<std::map<std::string, double>>();
  c.adjustments = x.at("adjustments").get<std::map<std::string, double>>();
  for (auto& [prop, ks] : x.at("keyframes").items())
    for (auto& k : ks) c.keyframes[prop].push_back({k.at("tUs"), k.at("v"), k.at("ease")});
  c.filter = x.at("filter"); c.filterIntensity = x.at("filterIntensity");
  c.blendMode = x.at("blendMode"); c.fadeInUs = x.at("fadeInUs"); c.fadeOutUs = x.at("fadeOutUs");
  c.style = x.at("style");
  c.sound = x.value("sound", json::object());
  c.look = x.value("look", json::object());
  c.curve = x.value("curve", std::vector<std::pair<Us, double>>{});
  c.markers = x.value("markers", std::vector<Us>{});
  if (x.contains("transition")) {
    auto& tr = x["transition"];
    c.transition = {tr.at("type"), tr.at("durationUs"), tr.at("nextId"), tr.value("strength", 1.0)};
  }
  // Older projects could change the volume along a clip. Now a clip has one volume: the average it had over its length.
  if (auto it = c.keyframes.find("volume"); it != c.keyframes.end()) {
    double sum = 0;
    for (int i = 0; i < 200; ++i) sum += c.valueAt("volume", Us((i + .5) / 200 * c.durationUs()));
    c.keyframes.erase(it);
    c.props["volume"] = std::clamp(std::round(sum / 2) / 100, 0., 10.);
  }
  return c;
}

Project projectFromJson(const json& j) {
  try {
    if (j.at("schemaVersion").get<int>() != 1) throw Error{"UNSUPPORTED_VERSION", "project was saved by a newer version"};
    Project p;
    p.name = j.at("name"); p.ratio = j.at("ratio"); p.fps = j.at("fps");
    p.background = j.at("background"); p.playheadUs = j.at("playheadUs"); p.nextId = j.at("nextId");
    p.tracks.clear();
    for (auto& jt : j.at("tracks")) {
      Track t; t.kind = jt.at("kind"); t.muted = jt.at("muted"); t.hidden = jt.at("hidden");
      for (auto& x : jt.at("clips")) {
        t.clips.push_back(clipFromJson(x));
      }
      // One caption stays until the next one comes: a tiny hole between two of them would make the words blink.
      auto spoken = [](const Clip& c) { return c.type == "text" && c.style.is_object() && c.style.value("caption", false); };
      for (auto& c : t.clips) {
        if (!spoken(c)) continue;
        Us hole = 300001;
        for (auto& n : t.clips) if (n.startUs >= c.endUs()) hole = std::min(hole, spoken(n) ? n.startUs - c.endUs() : n.startUs == c.endUs() ? 0 : hole);
        if (hole > 0 && hole <= 300000) c.sourceOutUs += hole;
      }
      p.tracks.push_back(std::move(t));
    }
    p.validate();
    return p;
  } catch (const json::exception& e) { throw Error{"INVALID_PROJECT", e.what()}; }
}
} // namespace cutvex
