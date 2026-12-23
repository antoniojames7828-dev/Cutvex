#include "cutvex/c_api.h"
#include <cstdlib>
#include <cstring>
#include "cutvex/engine.hpp"

struct cutvex_engine { cutvex::CutvexEngine e; };
static char* dup(const std::string& s) {
  char* p = static_cast<char*>(std::malloc(s.size() + 1));
  if (p) std::memcpy(p, s.c_str(), s.size() + 1);
  return p;
}
static char* fail(const char* m) {
  return dup(std::string(R"({"ok":false,"error":{"code":"INTERNAL","message":")") + m + "\"}}");
}
extern "C" {
cutvex_engine* cutvex_create(void) { try { return new cutvex_engine; } catch (...) { return nullptr; } }
void cutvex_destroy(cutvex_engine* e) { delete e; }
char* cutvex_open(cutvex_engine* e, const char* path) {
  if (!e || !path) return fail("null argument");
  try { return dup(e->e.open(path).dump()); } catch (...) { return fail("open failed"); }
}
char* cutvex_execute(cutvex_engine* e, const char* cmd) {
  if (!e || !cmd) return fail("null argument");
  try { return dup(e->e.executeCommand(std::string(cmd))); } catch (...) { return fail("command failed"); }
}
int cutvex_flush(cutvex_engine* e) { try { return e && e->e.flush(); } catch (...) { return 0; } }
char* cutvex_tool_schema(void) { try { return dup(cutvex::CutvexEngine::toolSchema().dump()); } catch (...) { return fail("schema failed"); } }
void cutvex_free(char* s) { std::free(s); }
}
