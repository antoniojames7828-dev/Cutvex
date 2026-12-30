#include <chrono>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <random>
#include <set>
#include "cutvex/c_api.h"
#include "cutvex/engine.hpp"
using namespace cutvex;
namespace fs = std::filesystem;

static int checks = 0, failures = 0;
#define CHECK(x) do { ++checks; if (!(x)) { ++failures; std::printf("FAIL line %d: %s\n", __LINE__, #x); } } while (0)

static json call(CutvexEngine& e, const std::string& c, json p = json::object()) { return e.executeCommand(json{{"command", c}, {"params", p}}); }
static json ok(CutvexEngine& e, const std::string& c, json p = json::object()) {
  json r = call(e, c, p);
  if (!r["ok"]) { ++failures; std::printf("FAIL %s: %s\n", c.c_str(), r.dump().c_str()); return json::object(); }
  return r["result"];
}
static std::string err(CutvexEngine& e, const std::string& c, json p = json::object()) {
  json r = call(e, c, p); return r["ok"] ? "none" : r["error"]["code"].get<std::string>();
}
static std::string video(CutvexEngine& e, double sec, json extra = json::object()) {
  json p{{"type", "video"}, {"source", "a.mp4"}, {"width", 1920}, {"height", 1080}, {"sourceDurationSec", sec}};
  p.update(extra); return ok(e, "addClip", p)["clipId"];
}
static bool near(double a, double b, double eps = 1e-6) { return std::fabs(a - b) < eps; }
static Clip clip(CutvexEngine& e, const std::string& id) {
  auto p = e.snapshot(); for (auto& t : p.tracks) for (auto& c : t.clips) if (c.id == id) return c; return {};
}

static void timeline() {
  CutvexEngine e;
  auto a = video(e, 4), b = video(e, 6);
  CHECK(clip(e, b).startUs == 4000000);                    // flush clip|clip join
  CHECK(e.snapshot().playheadUs == 10000000);              // auto-tail
  auto s = ok(e, "splitClip", {{"timeSec", 5}});
  CHECK(clip(e, s["leftId"]).durationUs() == 1000000 && clip(e, s["rightId"]).sourceInUs == 1000000);
  ok(e, "deleteClip", {{"clipId", a}});
  CHECK(clip(e, b).startUs == 0);                          // ripple
  ok(e, "undo"); ok(e, "undo");
  CHECK(e.snapshot().tracks[0].clips.size() == 2);
  ok(e, "redo"); CHECK(e.snapshot().tracks[0].clips.size() == 3);
  ok(e, "undo"); ok(e, "moveClip", {{"clipId", b}, {"index", 0}});
  CHECK(clip(e, a).startUs == 6000000);
  CHECK(err(e, "redo") == "NOTHING_TO_REDO");
  ok(e, "trimClip", {{"clipId", b}, {"sourceInSec", 1}, {"sourceOutSec", 3}});
  CHECK(clip(e, a).startUs == 2000000);
  ok(e, "trimClip", {{"clipId", b}, {"sourceOutSec", 6}});  // trimmed media comes back
  CHECK(clip(e, b).durationUs() == 5000000);
  CHECK(err(e, "trimClip", {{"clipId", b}, {"sourceOutSec", 7}}) == "OUT_OF_RANGE");
  auto f = ok(e, "freezeFrame", {{"timeSec", 1}, {"durationSec", 2}});
  Clip fc = clip(e, f["clipId"]);
  CHECK(fc.startUs == 1000000 && fc.sourceTimeAt(1500000) == 2000000 && fc.durationUs() == 2000000);
}
static void speedReverseKeyframes() {
  CutvexEngine e;
  auto a = video(e, 10);
  ok(e, "setSpeed", {{"clipId", a}, {"speed", 2}});
  ok(e, "setReversed", {{"clipId", a}, {"reversed", true}});
  CHECK(clip(e, a).durationUs() == 5000000 && clip(e, a).sourceTimeAt(1000000) == 8000000);
  ok(e, "setKeyframe", {{"clipId", a}, {"property", "scale"}, {"value", 1}, {"clipTimeSec", 0}, {"ease", "easeInOut"}});
  ok(e, "setKeyframe", {{"clipId", a}, {"property", "scale"}, {"value", 2}, {"clipTimeSec", 4}});
  Clip before = clip(e, a);
  CHECK(near(before.valueAt("scale", 2000000), 1.5));
  auto s = ok(e, "splitClip", {{"timeSec", 1}});
  Clip l = clip(e, s["leftId"]), r = clip(e, s["rightId"]);
  for (Us t = 0; t < 5000000; t += 33333) {                // a split must be invisible
    const Clip& c = t < 1000000 ? l : r; Us lt = t < 1000000 ? t : t - 1000000;
    CHECK(near(before.valueAt("scale", t), c.valueAt("scale", lt)) && before.sourceTimeAt(t) == c.sourceTimeAt(lt));
  }
}
static void transitions() {
  CutvexEngine e;
  auto a = video(e, 4), b = video(e, 4), c = video(e, 1);
  CHECK(ok(e, "setTransition", {{"clipId", a}, {"type", "glitch"}, {"durationSec", 1}})["appliedDurationUs"] == 1000000);
  CHECK(clip(e, b).startUs == 3000000);
  auto pv = ok(e, "getSeamPreview", {{"clipId", a}});
  CHECK(pv["seamUs"] == 3500000 && pv["loopStartUs"] == 2750000 && pv["loopEndUs"] == 4250000);
  auto f = ok(e, "getFrame", {{"timeSec", 3.25}});
  CHECK(f["layers"].size() == 2 && near(f["layers"][0]["transition"]["progress"], .25) && near(f["layers"][1]["transition"]["progress"], .25));
  double g0 = f["audio"][0]["gain"], g1 = f["audio"][1]["gain"];
  CHECK(near(g0 * g0 + g1 * g1, 1));
  auto all = ok(e, "setTransitionAll", {{"type", "blur"}, {"durationSec", 3}});
  CHECK(all["applied"] == 2 && clip(e, b).transition.durationUs == 500000 && clip(e, a).transition.durationUs == 2000000);
  { CutvexEngine v; auto x = video(v, 10); video(v, 10); ok(v, "setClipProperties", {{"clipId", x}, {"volume", 10}}); CHECK(!err(v, "setClipProperties", {{"clipId", x}, {"volume", 11}}).empty());
    CHECK(ok(v, "setTransition", {{"clipId", x}, {"type", "blur"}, {"durationSec", 4}})["appliedDurationUs"] == 4000000); CHECK(!err(v, "setTransition", {{"clipId", x}, {"type", "blur"}, {"durationSec", 4.5}}).empty());
    auto l = ok(v, "getSeamPreview", {{"clipId", x}}); CHECK(l["loopEndUs"].get<int64_t>() - l["loopStartUs"].get<int64_t>() == 4500000); }  // all of a long transition can be seen
  auto s = ok(e, "splitClip", {{"clipId", b}, {"timeSec", 4}});
  CHECK(!clip(e, a).transition.type.empty() && clip(e, b).transition.type.empty() && !clip(e, s["rightId"]).transition.type.empty());
  ok(e, "deleteClip", {{"clipId", b}});
  CHECK(clip(e, a).transition.type.empty());               // seam changed, transition removed
  CHECK(err(e, "setTransition", {{"clipId", c}, {"type", "blur"}}) == "NO_SEAM");
}
static void removingKeyframes() {
  CutvexEngine e;
  auto a = video(e, 4);
  for (double t : {0., 2.}) for (const char* prop : {"x", "y", "scale", "rotation", "opacity"})
    ok(e, "setKeyframe", {{"clipId", a}, {"property", prop}, {"value", .5 + t / 10}, {"clipTimeSec", t}});
  CHECK(err(e, "removeKeyframe", {{"clipId", a}, {"clipTimeSec", 1}}) == "NOT_FOUND");
  CHECK(ok(e, "removeKeyframe", {{"clipId", a}, {"clipTimeSec", 2.01}})["removed"] == 5);
  CHECK(clip(e, a).keyframes.at("x").size() == 1);
  ok(e, "removeKeyframe", {{"clipId", a}, {"clipTimeSec", 0}});
  CHECK(clip(e, a).keyframes.empty() && near(clip(e, a).props.at("scale"), .5));   // the picture stays where it was
  ok(e, "undo");
  CHECK(clip(e, a).keyframes.at("x").size() == 1);
}
static void overlaysAndCuts() {
  CutvexEngine e;
  auto a = video(e, 20);
  auto o = ok(e, "addClip", {{"type", "image"}, {"source", "p.png"}, {"width", 400}, {"height", 100}, {"trackIndex", 1}, {"startSec", 0}});
  auto f = ok(e, "getFrame", {{"timeSec", 0}});
  double w = f["layers"][1]["w"], h = f["layers"][1]["h"];
  CHECK(near(w * 9 / (h * 16), 4));                         // native ratio on a 9:16 canvas
  CHECK(err(e, "addClip", {{"type", "image"}, {"source", "p"}, {"width", 1}, {"height", 1}, {"trackIndex", 1}, {"startSec", 1}}) == "COLLISION");
  CHECK(err(e, "addClip", {{"type", "audio"}, {"source", "m"}, {"sourceDurationSec", 3}, {"trackIndex", 1}}) == "WRONG_TRACK");
  auto cap = ok(e, "addClip", {{"type", "text"}, {"text", "Hi"}, {"startSec", 10}, {"durationSec", 2}});
  auto mus = ok(e, "addClip", {{"type", "audio"}, {"source", "m.mp3"}, {"sourceDurationSec", 30}});
  auto r = ok(e, "cutRanges", {{"clipId", a}, {"ranges", {{{"startSec", 6}, {"endSec", 7}}, {{"startSec", 2}, {"endSec", 4}}, {{"startSec", 3}, {"endSec", 5}}}}});
  CHECK(r["clipIds"].size() == 3 && r["removedUs"] == 4000000 && r["clipIds"][0] == a);
  CHECK(clip(e, cap["clipId"]).startUs == 6000000);         // caption followed the picture
  CHECK(clip(e, mus["clipId"]).startUs == 0 && clip(e, mus["clipId"]).durationUs() == 30000000);
  CHECK(err(e, "cutRanges", {{"clipId", a}, {"ranges", {{{"startSec", 0}, {"endSec", 99}}}}}) == "OUT_OF_RANGE");
  auto dup = ok(e, "duplicateClip", {{"clipId", o["clipId"]}});
  ok(e, "moveClip", {{"clipId", dup["clipId"]}, {"startSec", 9}});
  CHECK(ok(e, "closeGaps", {{"trackIndex", 1}})["closedUs"] == 6000000 && clip(e, dup["clipId"]).startUs == 3000000);
  auto n = e.snapshot().tracks.size();
  ok(e, "deleteClip", {{"clipId", mus["clipId"]}});
  CHECK(e.snapshot().tracks.size() == n - 1);               // empty layers disappear
  CHECK(ok(e, "getExportPlan", {{"resolution", "4K"}, {"codec", "hevc"}, {"fps", 60}})["height"] == 3840);
  ok(e, "setCanvas", {{"ratio", "2.35:1"}});
  CHECK(ok(e, "getExportPlan")["width"].get<int>() % 2 == 0);
}
static void sound() {
  CutvexEngine e;
  auto a = video(e, 4);
  auto x = ok(e, "extractAudio", {{"clipId", a}});
  CHECK(clip(e, a).muted && clip(e, x["clipId"]).type == "audio" && clip(e, x["clipId"]).durationUs() == 4000000);
  CHECK(ok(e, "getFrame", {{"timeSec", 1}})["audio"].size() == 1);
  // One volume for a sound.
  { CutvexEngine v; auto film = video(v, 4); auto s = ok(v, "addClip", {{"type", "audio"}, {"source", "m.mp3"}, {"sourceDurationSec", 60}, {"startSec", 0}});
    CHECK(v.snapshot().durationUs() == 60000000);            // music longer than the video keeps its length
    CHECK(ok(v, "getFrame", {{"timeSec", 30}})["layers"].empty() && ok(v, "getFrame", {{"timeSec", 30}})["audio"].size() == 1);
    CHECK(film.size() && !err(v, "setKeyframe", {{"clipId", s["clipId"]}, {"property", "volume"}, {"value", 1}}).empty());
    // A project from before with volume points opens with one volume, the average over the clip.
    auto old = toJson(v.snapshot());
    for (auto& t : old["tracks"]) for (auto& c : t["clips"]) if (c["type"] == "audio") c["keyframes"]["volume"] = {{{"tUs", 0}, {"v", 1.}, {"ease", "linear"}}, {{"tUs", 30000000}, {"v", 1.}, {"ease", "linear"}}, {{"tUs", 60000000}, {"v", 0.}, {"ease", "linear"}}};
    const auto now = projectFromJson(old);
    for (auto& t : now.tracks) for (auto& c : t.clips) if (c.type == "audio") { CHECK(!c.keyframes.count("volume")); CHECK(near(c.props.at("volume"), .75)); } }
  ok(e, "setSound", {{"clipId", x["clipId"]}, {"eq", {3, 0, 0, 0, -3}}, {"voice", "robot"}, {"duck", true}});
  CHECK(ok(e, "getFrame", {{"timeSec", 1}})["audio"][0]["sound"]["voice"] == "robot");
  CHECK(err(e, "setSound", {{"clipId", x["clipId"]}, {"eq", {1, 2}}}) == "BAD_PARAM");
  ok(e, "setClipProperties", {{"clipId", x["clipId"]}, {"fadeInSec", 2}});
  double half = ok(e, "getFrame", {{"timeSec", 1}})["audio"][0]["gain"];
  CHECK(near(half, 1 / 11.));                               // halfway a logarithmic fade is about -21 dB
  ok(e, "setMarkers", {{"clipId", x["clipId"]}, {"timesSec", {1.5, .5}}});
  CHECK(clip(e, x["clipId"]).markers == (std::vector<Us>{500000, 1500000}));
  ok(e, "addClip", {{"type", "sticker"}, {"source", "emoji:\xF0\x9F\x98\x80"}, {"width", 512}, {"height", 512}, {"startSec", 0}, {"style", {{"loop", "pulse"}}}});
  auto f = ok(e, "getFrame", {{"timeSec", 1}});
  CHECK(f["layers"][1]["style"]["loop"] == "pulse" && f["layers"][1]["localUs"] == 1000000);
}
static void captionHoles() {
  CutvexEngine e; video(e, 8);
  auto cap = [&](double at, double len) { return ok(e, "addClip", {{"type", "text"}, {"text", "hi"}, {"trackIndex", 1}, {"startSec", at}, {"durationSec", len}, {"style", {{"caption", true}}}})["clipId"].get<std::string>(); };
  ok(e, "addClip", {{"type", "text"}, {"text", "x"}, {"startSec", 0}, {"durationSec", .5}});
  cap(1, .966667); cap(2, .8); cap(3.5, 1);
  auto p = projectFromJson(toJson(e.snapshot())); auto& c = p.tracks[1].clips;
  CHECK(c.size() == 4 && c[0].endUs() == 500000);          // no caption
  CHECK(c[1].endUs() == c[2].startUs);                     // one frame was missing
  CHECK(c[2].endUs() == 2800000);                          // a pause stays a pause
}
static void looks() {
  CutvexEngine e;
  auto a = video(e, 8);
  ok(e, "setSpeedCurve", {{"clipId", a}, {"points", {{{"at", 0}, {"speed", 1}}, {{"at", .5}, {"speed", 4}}, {{"at", 1}, {"speed", 1}}}}});
  CHECK(clip(e, a).durationUs() == 5000000);               // 1/speed averages 0.625
  CHECK(clip(e, a).sourceTimeAt(2500000) == 4000000);
  for (bool back : {false, true}) {
    ok(e, "setReversed", {{"clipId", a}, {"reversed", back}});
    Clip w = clip(e, a);
    auto s = ok(e, "splitClip", {{"timeSec", 1.7}});
    Clip l = clip(e, s["leftId"]), r = clip(e, s["rightId"]);
    CHECK(l.durationUs() + r.durationUs() == 5000000 || std::abs(l.durationUs() + r.durationUs() - 5000000) <= 2);
    for (Us t = 0; t < 4990000; t += 33333)                  // a split inside a curve is invisible
      CHECK(std::abs(w.sourceTimeAt(t) - (t < l.durationUs() ? l.sourceTimeAt(t) : r.sourceTimeAt(t - l.durationUs()))) <= 8);
    ok(e, "undo");
  }
  ok(e, "setSpeed", {{"clipId", a}, {"speed", 2}});
  CHECK(clip(e, a).curve.empty() && clip(e, a).durationUs() == 4000000);
  ok(e, "setLook", {{"clipId", a}, {"look", {{"crop", {.25, 0, .25, 0}}, {"flipH", true}}}});
  auto f = ok(e, "getFrame", {{"timeSec", 0}})["layers"][0];
  CHECK(near(double(f["w"]) * 9 / (double(f["h"]) * 16), 1920 * .5 / 1080));
  CHECK(err(e, "setLook", {{"clipId", a}, {"look", {{"crop", {.5, 0, .5, 0}}}}}) == "BAD_PARAM");
  ok(e, "setLook", {{"clipId", a}, {"look", {{"crop", nullptr}, {"mask", {{"type", "circle"}}}}}});
  ok(e, "setKeyframe", {{"clipId", a}, {"property", "maskX"}, {"value", 0}, {"clipTimeSec", 0}});
  ok(e, "setKeyframe", {{"clipId", a}, {"property", "maskX"}, {"value", .4}, {"clipTimeSec", 2}});
  CHECK(near(ok(e, "getFrame", {{"timeSec", 1}})["layers"][0]["maskPose"][0], .2));
  ok(e, "addClip", {{"type", "adjust"}, {"startSec", 0}, {"durationSec", 2}});
  CHECK(ok(e, "getFrame", {{"timeSec", 1}})["layers"][1]["type"] == "adjust");
}
static void agent() {
  CutvexEngine e;
  json q = json::parse(R"({"commands":[
    {"command":"addClip","params":{"type":"video","source":"a","width":9,"height":16,"sourceDurationSec":5}},
    {"command":"addClip","params":{"type":"video","source":"b","width":9,"height":16,"sourceDurationSec":5}},
    {"command":"setTransition","params":{"clipId":"$0.clipId","type":"zoom"}}]})");
  CHECK(ok(e, "batch", q)["results"].size() == 3);
  auto before = e.snapshot();
  q["commands"].push_back({{"command", "deleteClip"}, {"params", {{"clipId", "nope"}}}});
  CHECK(err(e, "batch", q) == "CLIP_NOT_FOUND" && e.snapshot() == before);   // all or nothing
  ok(e, "undo"); CHECK(e.snapshot().tracks[0].clips.empty());                 // one undo step
  CHECK(err(e, "splitClip", {{"time", 3}}) == "BAD_PARAM" && err(e, "rm") == "UNKNOWN_COMMAND");
  CHECK(err(e, "setSpeed", {{"clipId", 5}, {"speed", 1}}) == "BAD_PARAM");
  CHECK(json::parse(e.executeCommand(std::string("{oops")))["ok"] == false);
  std::set<std::string> names;
  for (auto& t : CutvexEngine::toolSchema()) CHECK(names.insert(t["name"]).second && t["input_schema"]["type"] == "object");
}
static void persistence(const fs::path& dir) {
  const auto path = (dir / "draft.json").string();
  Project saved;
  { CutvexEngine e; CHECK(e.open(path)["result"]["loadedFrom"] == "new");
    auto a = video(e, 5); video(e, 5); ok(e, "setTransition", {{"clipId", a}, {"type", "blur"}});
    ok(e, "setKeyframe", {{"clipId", a}, {"property", "x"}, {"value", .123456789}, {"clipTimeSec", 1}});
    ok(e, "setPlayhead", {{"timeSec", 2}}); CHECK(e.flush()); saved = e.snapshot();
    ok(e, "renameProject", {{"name", "later"}}); }          // destructor must drain this
  { CutvexEngine e; CHECK(e.open(path)["result"]["playheadUs"] == 2000000);
    CHECK(e.snapshot().name == "later" && e.snapshot().tracks == saved.tracks); }
  { std::ofstream(path) << "{\"schemaVersion\":1,"; }       // simulated half-written file
  { CutvexEngine e; CHECK(e.open(path)["result"]["loadedFrom"] == "backup"); CHECK(e.snapshot().tracks == saved.tracks); }
  { std::ofstream(path) << "x"; std::ofstream(path + ".bak") << "x"; }
  { CutvexEngine e; CHECK(e.open(path)["error"]["code"] == "DAMAGED_DRAFT"); }
  cutvex_engine* c = cutvex_create();
  char* r = cutvex_execute(c, R"({"command":"getProject"})"); CHECK(json::parse(r)["ok"] == true);
  cutvex_free(r); r = cutvex_execute(c, nullptr); CHECK(json::parse(r)["ok"] == false); cutvex_free(r); cutvex_destroy(c);
}
// Thousands of random edits: every state must be valid, save cleanly and undo exactly.
static void random(unsigned seeds) {
  long accepted = 0, total = 0; std::map<std::string, int> hit;
  for (unsigned seed = 0; seed < seeds; ++seed) {
    std::mt19937 g(seed); auto R = [&](double a, double b) { return std::uniform_real_distribution<>(a, b)(g); };
    CutvexEngine e; std::vector<Project> states{e.snapshot()};
    for (int n = 0; n < 90; ++n) {
      std::vector<std::string> ids{"none"};
      auto cur = e.snapshot(); for (auto& t : cur.tracks) for (auto& c : t.clips) ids.push_back(c.id);
      const json id = ids[g() % ids.size()]; const double T = cur.durationUs() / 1e6 + .1;
      const char* types[]{"video", "image", "audio", "text", "sticker"}; const char* tr[]{"blur", "zoom"};
      std::string c; json p;
      switch (g() % 15) {
        case 0: case 1: case 2: { c = "addClip"; double d = R(.05, 9);
          p = {{"type", types[g() % 5]}, {"source", "s"}, {"text", "t"}, {"width", 16}, {"height", 9}, {"sourceDurationSec", d}};
          if (g() % 2) p["trackIndex"] = g() % 5; if (g() % 3 == 0) p["startSec"] = R(0, T); break; }
        case 3: c = "splitClip"; p = {{"timeSec", R(0, T)}}; if (g() % 2) p["clipId"] = id; break;
        case 4: c = "deleteClip"; p = {{"clipId", id}}; break;
        case 5: c = "trimClip"; p = {{"clipId", id}, {"sourceInSec", R(0, 3)}, {"sourceOutSec", R(0, 9)}}; break;
        case 6: c = "moveClip"; p = {{"clipId", id}}; if (g() % 2) p["index"] = g() % 6; else { p["startSec"] = R(0, T); p["trackIndex"] = g() % 5; } break;
        case 7: c = "setSpeed"; p = {{"clipId", id}, {"speed", std::exp(R(-2.3, 4.6))}}; break;
        case 8: c = "setReversed"; p = {{"clipId", id}, {"reversed", g() % 2 == 0}}; break;
        case 9: c = "setTransition"; p = {{"clipId", id}, {"type", tr[g() % 2]}, {"durationSec", R(.1, 4)}}; break;
        case 10: { c = "cutRanges"; double x = R(0, 5), y = R(0, 5); p = {{"clipId", id}, {"ranges", {{{"startSec", x}, {"endSec", x + R(.01, 2)}}, {{"startSec", y}, {"endSec", y + 1}}}}}; break; }
        case 11: c = "freezeFrame"; p = {{"timeSec", R(0, T)}, {"durationSec", R(.1, 3)}}; break;
        case 12: c = "duplicateClip"; p = {{"clipId", id}}; break;
        case 14: c = "setSpeedCurve"; p = {{"clipId", id}, {"points", {{{"at", 0}, {"speed", R(.2, 9)}}, {{"at", R(.2, .8)}, {"speed", R(.2, 9)}}, {{"at", 1}, {"speed", R(.2, 9)}}}}}; break;
        case 13: c = "setKeyframe"; p = {{"clipId", id}, {"property", "x"}, {"value", R(-1, 1)}, {"clipTimeSec", R(0, 3)}, {"ease", "bounce"}}; break;
      }
      json r = call(e, c, p); ++total;
      auto now = e.snapshot();
      if (r["ok"]) { ++accepted; ++hit[c]; states.push_back(now); ok(e, "getFrame", {{"timeSec", R(0, T)}});
        try { CHECK(projectFromJson(json::parse(toJson(now).dump())) == now); } catch (Error& x) { ++failures; std::printf("FAIL seed %u %s: %s\n", seed, c.c_str(), x.message.c_str()); } }
      else { const std::string code = r["error"]["code"]; CHECK(now == cur);
        if (code == "INTERNAL" || code == "INVALID_PROJECT") { ++failures; std::printf("FAIL seed %u %s %s -> %s\n", seed, c.c_str(), p.dump().c_str(), r.dump().c_str()); } }
    }
    for (size_t i = states.size() - 1; i-- > 0;) { ok(e, "undo"); CHECK(e.snapshot().tracks == states[i].tracks); }
    for (size_t i = 1; i < states.size(); ++i) { ok(e, "redo"); CHECK(e.snapshot().tracks == states[i].tracks); }
  }
  std::printf("random edits: %ld tried, %ld accepted, %zu command types\n", total, accepted, hit.size());
}
static void panels() {
  CutvexEngine e;
  for (int i = 0; i < 3; ++i) ok(e, "addClip", {{"type", "video"}, {"source", "v"}, {"width", 1080}, {"height", 1920}, {"sourceDurationSec", 5}});
  const std::string a = e.snapshot().tracks[0].clips[0].id;
  // Strength of a transition reaches the renderer and the saved file.
  ok(e, "setTransitionAll", {{"type", "spin"}, {"durationSec", 1}, {"strength", .4}});
  auto l = ok(e, "getFrame", {{"timeSec", 4.5}})["layers"][0];
  CHECK(std::abs(l["transition"]["strength"].get<double>() - .4) < 1e-9);
  CHECK(projectFromJson(json::parse(toJson(e.snapshot()).dump())) == e.snapshot());
  // Joined edits are one step back.
  const auto before = e.snapshot();
  for (int i = 1; i < 6; ++i) { ok(e, "setClipProperties", {{"clipId", a}, {"scale", 1 + i * .1}}); if (i > 1) ok(e, "joinEdits"); }
  CHECK(std::abs(e.snapshot().tracks[0].clips[0].props.at("scale") - 1.5) < 1e-9);
  ok(e, "undo"); CHECK(e.snapshot() == before); ok(e, "redo");
  // Easing of an existing keyframe, and removing one of the mask only.
  for (const char* p : {"x", "y", "maskX", "maskY"}) for (double t : {0., 2.}) ok(e, "setKeyframe", {{"clipId", a}, {"property", p}, {"value", t}, {"clipTimeSec", t}, {"ease", "linear"}});
  ok(e, "setEase", {{"clipId", a}, {"clipTimeSec", 0}, {"ease", "hold"}});
  const auto k = e.snapshot().tracks[0].clips[0].keyframes; CHECK(k.at("x")[0].ease == "hold" && k.at("x")[1].ease == "linear");
  ok(e, "removeKeyframe", {{"clipId", a}, {"clipTimeSec", 2}, {"mask", true}});
  auto s = e.snapshot().tracks[0].clips[0]; CHECK(s.keyframes.at("maskX").size() == 1 && s.keyframes.at("x").size() == 2);
  ok(e, "setClipProperties", {{"clipId", a}, {"maskX", .2}, {"maskSize", 1.5}});
  CHECK(std::abs(ok(e, "getFrame", {{"timeSec", 1}})["layers"][0].value("maskPose", json::array({.2}))[0].get<double>() - .2) < 1e-9);
  CHECK(std::abs(e.snapshot().tracks[0].clips[0].props.at("maskX") - .2) < 1e-9);
  CHECK(call(e, "setEase", {{"clipId", a}, {"clipTimeSec", 1}, {"ease", "hold"}})["ok"] == false);
}
static void pasting() {
  CutvexEngine e;
  const auto a = video(e, 4), b = video(e, 4), d = video(e, 4);   // 0-4, 4-8, 8-12
  const auto t = ok(e, "addClip", {{"type", "text"}, {"text", "hi"}, {"startSec", 5}, {"durationSec", 2}})["clipId"].get<std::string>();
  const auto s = ok(e, "addClip", {{"type", "audio"}, {"source", "m"}, {"sourceDurationSec", 30}, {"startSec", 0}, {"durationSec", 12}})["clipId"].get<std::string>();
  ok(e, "setSpeed", {{"clipId", b}, {"speed", 2}});
  ok(e, "setSpeed", {{"clipId", b}, {"speed", 1}});
  ok(e, "trimClip", {{"clipId", b}, {"sourceInSec", 1}});          // b is 3 s long: 4-7, d 7-10
  ok(e, "setClipProperties", {{"clipId", b}, {"volume", .3}, {"filter", "noir"}, {"rotation", 12}});
  ok(e, "setLook", {{"clipId", b}, {"look", {{"effect", {{"id", "vhs"}}}}}});
  ok(e, "setKeyframe", {{"clipId", b}, {"property", "x"}, {"value", .2}, {"clipTimeSec", 1}});
  auto grab = [&](std::vector<std::string> ids) { json l = json::array(); const auto p = e.snapshot();
    for (size_t i = 0; i < p.tracks.size(); ++i) for (auto& c : p.tracks[i].clips)
      if (std::count(ids.begin(), ids.end(), c.id)) { json j = clipToJson(c); j["trackIndex"] = i; l.push_back(j); } return l; };
  const auto before = e.snapshot();
  // In the middle of the first clip: it is cut there, the text later on moves along, the music stays.
  auto r = ok(e, "pasteClips", {{"clips", grab({b})}, {"timeSec", 2}});
  auto p = e.snapshot();
  CHECK(p.tracks[0].clips.size() == 5 && p.tracks[0].clips[1].id == r["clipId"].get<std::string>() && p.tracks[0].clips[1].startUs == 2000000);
  { Clip x = p.tracks[0].clips[1], y = clip(e, b); x.id = y.id; x.startUs = y.startUs; CHECK(x == y); }   // the same in every way
  CHECK(p.durationUs() == 14000000);
  CHECK(clip(e, t).startUs == 8000000 && clip(e, s).startUs == 0);
  ok(e, "undo"); CHECK(e.snapshot() == before);
  // Two layers together keep their distance, find free room and cover nothing.
  const auto t2 = ok(e, "addClip", {{"type", "sticker"}, {"source", "emoji:x"}, {"startSec", 6}, {"durationSec", 1}})["clipId"].get<std::string>();
  r = ok(e, "pasteClips", {{"clips", grab({t, t2, s})}, {"timeSec", 1}});
  p = e.snapshot(); CHECK(r["clipIds"].size() == 3);
  std::vector<Us> at; for (auto& id : r["clipIds"]) at.push_back(clip(e, id).startUs);
  CHECK((at == std::vector<Us>{1000000, 6000000, 7000000}));        // music 0, text 5, sticker 6
  size_t audio = 0; for (auto& x : p.tracks) audio += x.kind == "audio"; CHECK(audio == 2);
  // Main clips with a transition and the text over one of them, copied as a group to the end.
  ok(e, "setTransition", {{"clipId", a}, {"type", "zoom"}, {"durationSec", 1}});
  r = ok(e, "copyClips", {{"clipIds", {a, b, t}}, {"timeSec", 10}});
  p = e.snapshot(); CHECK(p.tracks[0].clips.back().transition.type.empty() && p.tracks[0].clips[p.tracks[0].clips.size() - 2].transition.type == "zoom");
  CHECK(clip(e, r["clipIds"][2]).startUs - clip(e, r["clipIds"][1]).startUs == clip(e, t).startUs - clip(e, b).startUs);
  CHECK(err(e, "pasteClips", {{"clips", {{{"id", "x"}}}}}) == "BAD_PARAM" && err(e, "copyClips", {{"clipIds", json::array()}}) == "BAD_PARAM");
  (void)d;
}
static void underTexts() {
  CutvexEngine e; const json film{{"type", "video"}, {"source", "b.mp4"}, {"width", 9}, {"height", 16}, {"sourceDurationSec", 5}, {"durationSec", 2}, {"underTexts", true}};
  ok(e, "addClip", {{"type", "video"}, {"source", "a.mp4"}, {"width", 9}, {"height", 16}, {"sourceDurationSec", 20}});
  ok(e, "addClip", {{"type", "text"}, {"text", "Hi"}, {"startSec", 1}, {"durationSec", 8}});
  auto at = [&](double s) { json f = film; f["startSec"] = s; return ok(e, "addClip", f)["trackIndex"]; };
  CHECK(at(1) == 1 && at(4) == 1); auto p = e.snapshot(); CHECK(p.tracks.size() == 3 && p.tracks[1].kind == "overlay" && p.tracks[1].clips.size() == 2 && p.tracks[2].kind == "text");
  CHECK(at(2) == 1); p = e.snapshot(); CHECK(p.tracks.size() == 4 && p.tracks[1].clips.size() == 1 && p.tracks[3].kind == "text");
}
static void timing(const fs::path& dir) {
  using C = std::chrono::steady_clock;
  CutvexEngine e; e.open((dir / "big.json").string());
  json cmds = json::array();
  for (int i = 0; i < 500; ++i) cmds.push_back({{"command", "addClip"}, {"params", {{"type", "video"}, {"source", "clip.mp4"}, {"width", 3840}, {"height", 2160}, {"sourceDurationSec", 5}}}});
  ok(e, "batch", {{"commands", cmds}}); e.flush();
  std::vector<double> edit, save, frame;
  for (int i = 0; i < 100; ++i) {
    auto a = C::now(); ok(e, "setAdjustment", {{"clipId", "c1"}, {"name", "contrast"}, {"value", i / 100. + .001}});
    auto b = C::now(); CHECK(e.flush()); auto c = C::now(); ok(e, "getFrame", {{"timeSec", i * 20}}); auto d = C::now();
    auto ms = [](auto x) { return std::chrono::duration<double, std::milli>(x).count(); };
    edit.push_back(ms(b - a)); save.push_back(ms(c - b)); frame.push_back(ms(d - c));
  }
  for (auto [n, v] : {std::pair{"edit command", &edit}, {"save to disk (background)", &save}, {"evaluate frame", &frame}}) {
    std::sort(v->begin(), v->end()); std::printf("500 clips, %s: median %.2f ms, p95 %.2f ms\n", n, (*v)[50], (*v)[95]); }
}
int main(int argc, char** argv) {
  char t[] = "/tmp/cutvexXXXXXX"; fs::path dir = mkdtemp(t);
  timeline(); speedReverseKeyframes(); transitions(); removingKeyframes(); panels(); pasting(); overlaysAndCuts(); sound(); captionHoles(); underTexts(); looks(); agent(); persistence(dir);
  random(argc > 1 ? unsigned(std::atoi(argv[1])) : 200); timing(dir);
  fs::remove_all(dir);
  std::printf("%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}
