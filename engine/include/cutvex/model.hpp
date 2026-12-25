// Cutvex timeline model. All stored times are integer microseconds ("Us").
#pragma once
#include <cstdint>
#include <map>
#include <string>
#include <vector>
#include "../../third_party/nlohmann/json.hpp"

namespace cutvex {
using json = nlohmann::json;
using Us = int64_t;

constexpr Us kMinClipUs = 16000;         // about one frame at 60 fps
constexpr Us kMinTransitionUs = 100000;  // 0.1 s
constexpr Us kMaxTransitionUs = 3000000; // 3.0 s

struct Error { std::string code, message; };

struct Keyframe {
  Us t = 0;            // relative to clip start; may lie outside the clip after a split
  double v = 0;
  std::string ease = "linear"; // curve from this keyframe to the next one
  bool operator==(const Keyframe&) const = default;
};

struct Transition {
  std::string type;    // empty = plain cut
  Us durationUs = 0;
  std::string nextId;  // the seam this belongs to; dropped if that neighbour changes
  double strength = 1; // 0 is a soft mix, 1 the full style
  bool operator==(const Transition&) const = default;
};

struct Clip {
  std::string id, type, source, text;
  int width = 0, height = 0;   // intrinsic size, used to lock aspect ratio
  bool hasAudio = false;
  Us sourceDurationUs = 0;     // 0 = unbounded (images, text)
  Us sourceInUs = 0, sourceOutUs = 0;
  Us startUs = 0;              // derived on the main track, free on others
  Us freezeAtUs = -1;          // >= 0: hold this source frame
  double speed = 1;
  bool reversed = false, muted = false;
  std::map<std::string, double> props;       // x y scale rotation opacity volume
  std::map<std::string, std::vector<Keyframe>> keyframes;
  std::map<std::string, double> adjustments; // brightness, contrast, ...
  std::string filter, blendMode = "normal";
  double filterIntensity = 1;
  Us fadeInUs = 0, fadeOutUs = 0;
  json style = json::object();               // look and animation of text and stickers, passed to the renderer
  json sound = json::object();               // eq (5 bands in dB), voice, duck, passed to the mixer
  json look = json::object();                // crop, colour, key, mask and frame, passed to the renderer
  std::vector<std::pair<Us, double>> curve;  // changing speed: source time and speed, in source order
  std::vector<Us> markers;                   // beats, in source time
  Transition transition;                     // seam to the NEXT clip (main track only)

  Us durationUs() const;
  double playTime(double from, double to) const;   // timeline time needed for a stretch of source
  Us sourceOffset(Us local) const;                 // source time passed after `local` on the timeline
  Us localOffset(Us source) const;                 // the reverse
  Us endUs() const { return startUs + durationUs(); }
  Us sourceTimeAt(Us local) const;
  double valueAt(const std::string& prop, Us local) const;
  Clip slice(Us from, Us to) const;          // the part [from, to) in clip-local time
  bool operator==(const Clip&) const = default;
};

struct Track {
  std::string kind;            // main | overlay | text | audio
  bool muted = false, hidden = false;
  std::vector<Clip> clips;     // always sorted by startUs
  bool operator==(const Track&) const = default;
};

struct Project {
  std::string name = "Untitled", ratio = "9:16";
  int fps = 30;
  json background = {{"type", "solid"}, {"color", "#000000"}};
  Us playheadUs = 0;
  int64_t nextId = 1;
  std::vector<Track> tracks{Track{"main", false, false, {}}};

  Us durationUs() const;
  Us snap(Us t) const;         // nearest frame boundary
  void relayout();             // gapless main track, seam clean-up, sorting
  void validate() const;       // throws Error if any rule is broken
  bool operator==(const Project&) const = default;
};

double ratioValue(const std::string& ratio);
json toJson(const Project&);
Project projectFromJson(const json&);  // validates; throws Error
json clipToJson(const Clip&);
Clip clipFromJson(const json&);        // throws json::exception when a field is missing
} // namespace cutvex
