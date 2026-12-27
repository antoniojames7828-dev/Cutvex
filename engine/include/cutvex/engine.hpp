// CutvexEngine: the one door through which both the UI and the AI agent edit a project.
#pragma once
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <optional>
#include <thread>
#include "model.hpp"

namespace cutvex {

// Writes the newest snapshot on its own thread: temp file, fsync, atomic rename.
class AutoSaver {
 public:
  explicit AutoSaver(std::string path);
  ~AutoSaver();
  void submit(Project p);  // cheap: hands over a copy and returns
  bool flush();            // blocks until everything submitted is on disk
 private:
  void run();
  std::string path_;
  std::mutex m_;
  std::condition_variable cv_;
  std::optional<Project> pending_;
  bool busy_ = false, stop_ = false, ok_ = true;
  std::thread thread_;
};

class CutvexEngine {
 public:
  // {"command": "splitClip", "params": {...}} -> {"ok": true, "revision": n, "result": {...}}
  //                                           or {"ok": false, "error": {"code", "message"}}
  // Thread-safe. A failed command never changes the project.
  json executeCommand(const json& request);
  std::string executeCommand(const std::string& request);

  // Attach a draft file. Loads it when present (falling back to the .bak copy).
  json open(const std::string& path);
  bool flush();

  // Tool definitions for an LLM, generated from the same table that validates commands.
  static json toolSchema();
  Project snapshot() const;

 private:
  json run(const std::string& name, const json& params);
  void store();
  mutable std::mutex m_;
  Project p_;
  std::deque<Project> undo_, redo_;
  int64_t revision_ = 0;
  std::unique_ptr<AutoSaver> saver_;
};

// Everything the GPU compositor and audio mixer need for one instant.
enum class Part { All, Picture, Sound };
json evaluateFrame(const Project&, Us t, Part part = Part::All);
} // namespace cutvex
