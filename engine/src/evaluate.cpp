#include <algorithm>
#include <cmath>
#include "cutvex/engine.hpp"

namespace cutvex {
// Ears hear loudness in steps of ratio, so an even-sounding fade follows a logarithmic curve.
static double loud(double fade) { return (std::pow(100., fade) - 1) / 99; }

json evaluateFrame(const Project& p, Us t, Part part) {
  json layers = json::array(), audio = json::array();
  const double canvas = ratioValue(p.ratio);
  for (size_t ti = 0; ti < p.tracks.size(); ++ti) {
    auto& tr = p.tracks[ti];
    for (size_t i = 0; i < tr.clips.size(); ++i) {
      auto& c = tr.clips[i];
      if (t < c.startUs || t >= c.endUs()) continue;
      const Us local = t - c.startUs, left = c.endUs() - t;
      double fade = 1;
      if (c.fadeInUs > 0) fade = std::min(fade, double(local) / c.fadeInUs);
      if (c.fadeOutUs > 0) fade = std::min(fade, double(left) / c.fadeOutUs);

      json seam; double xfade = 1;
      if (!c.transition.type.empty() && left <= c.transition.durationUs) {
        double pr = 1 - double(left) / c.transition.durationUs;
        seam = {{"type", c.transition.type}, {"role", "out"}, {"progress", pr}, {"strength", c.transition.strength}};
        xfade = std::cos(pr * M_PI_2);  // equal-power audio crossfade
      } else if (i && !tr.clips[i - 1].transition.type.empty() && local < tr.clips[i - 1].transition.durationUs) {
        double pr = double(local) / tr.clips[i - 1].transition.durationUs;
        seam = {{"type", tr.clips[i - 1].transition.type}, {"role", "in"}, {"progress", pr}, {"strength", tr.clips[i - 1].transition.strength}};
        xfade = std::sin(pr * M_PI_2);
      }

      if (part != Part::Sound && !tr.hidden && c.type != "audio") {
        json l{{"clipId", c.id}, {"trackIndex", ti}, {"type", c.type}, {"source", c.source},
               {"sourceTimeUs", c.sourceTimeAt(local)}, {"reversed", c.reversed && c.freezeAtUs < 0}, {"blendMode", c.blendMode},
               {"opacity", std::clamp(c.valueAt("opacity", local) * fade, 0., 1.)},
               {"x", c.valueAt("x", local)}, {"y", c.valueAt("y", local)},
               {"rotation", c.valueAt("rotation", local)}, {"adjustments", c.adjustments}};
        const double scale = c.valueAt("scale", local);
        if (c.width > 0 && c.height > 0) {
          // Contain-fit, as fractions of the canvas: the source ratio is never altered.
          double r = double(c.width) / c.height;
          if (auto q = c.look.find("crop"); q != c.look.end())
            r *= (1 - (*q)[0].get<double>() - (*q)[2].get<double>()) / (1 - (*q)[1].get<double>() - (*q)[3].get<double>());
          if (c.look.value("turn", 0) % 2) r = 1 / r;
          l["w"] = (r >= canvas ? 1.0 : r / canvas) * scale;
          l["h"] = (r >= canvas ? canvas / r : 1.0) * scale;
        } else l["scale"] = scale;
        if (!c.filter.empty()) l["filter"] = {{"id", c.filter}, {"intensity", c.filterIntensity}};
        if (c.type == "text") l["text"] = c.text;
        if (!c.style.empty()) l["style"] = c.style;
        if (!c.look.empty()) l["look"] = c.look;
        if (c.look.contains("mask"))
          l["maskPose"] = {c.valueAt("maskX", local), c.valueAt("maskY", local), c.valueAt("maskSize", local), c.valueAt("maskRotation", local)};
        l["localUs"] = local; l["durationUs"] = c.durationUs();
        if (!seam.is_null()) l["transition"] = seam;
        layers.push_back(l);
      }
      if (part != Part::Picture && c.hasAudio && !c.muted && !tr.muted && c.freezeAtUs < 0)
        audio.push_back({{"clipId", c.id}, {"source", c.source}, {"sourceTimeUs", c.sourceTimeAt(local)},
                         {"speed", c.speed}, {"reversed", c.reversed},
                         {"sound", c.sound}, {"curved", !c.curve.empty()},
                         {"gain", std::max(0., c.valueAt("volume", local) * loud(fade) * xfade)}});
    }
  }
  return {{"timeUs", t}, {"canvas", {{"ratio", canvas}, {"background", p.background}}},
          {"layers", layers}, {"audio", audio}};
}
} // namespace cutvex
