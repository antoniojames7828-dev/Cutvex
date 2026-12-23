#include <cerrno>
#include <cstdio>
#include <fcntl.h>
#include <unistd.h>
#include "cutvex/engine.hpp"

namespace cutvex {
static bool writeAll(const std::string& path, const std::string& s) {
  int fd = ::open(path.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0600);
  if (fd < 0) return false;
  size_t n = 0;
  while (n < s.size()) {
    ssize_t w = ::write(fd, s.data() + n, s.size() - n);
    if (w < 0) { if (errno == EINTR) continue; ::close(fd); return false; }
    n += size_t(w);
  }
  bool ok = ::fsync(fd) == 0;
  return ::close(fd) == 0 && ok;
}

AutoSaver::AutoSaver(std::string path) : path_(std::move(path)), thread_([this] { run(); }) {}
AutoSaver::~AutoSaver() {
  { std::lock_guard l(m_); stop_ = true; }
  cv_.notify_all();
  thread_.join();  // run() drains the last pending snapshot first
}
void AutoSaver::submit(Project p) {
  { std::lock_guard l(m_); pending_ = std::move(p); }
  cv_.notify_all();
}
bool AutoSaver::flush() {
  std::unique_lock l(m_);
  cv_.wait(l, [&] { return !pending_ && !busy_; });
  return ok_;
}
void AutoSaver::run() {
  std::unique_lock l(m_);
  for (;;) {
    cv_.wait(l, [&] { return pending_ || stop_; });
    if (!pending_) return;
    Project p = std::move(*pending_);
    pending_.reset(); busy_ = true;
    l.unlock();
    bool ok = false;
    try {
      const std::string tmp = path_ + ".tmp", bak = path_ + ".bak";
      ok = writeAll(tmp, toJson(p).dump());
      if (ok) {
        // Keep the previous good save as .bak without a moment where path_ is missing.
        std::remove(bak.c_str());
        // Android forbids hard links in app storage: rename instead, open() falls back to .bak.
        if (::link(path_.c_str(), bak.c_str()) != 0) (void)!std::rename(path_.c_str(), bak.c_str());
        ok = std::rename(tmp.c_str(), path_.c_str()) == 0;
      }
    } catch (...) { ok = false; }
    l.lock();
    busy_ = false; ok_ = ok;
    cv_.notify_all();
  }
}
} // namespace cutvex
