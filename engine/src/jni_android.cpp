// Lets the Kotlin renderer ask the engine what is visible and audible at any instant.
#include <jni.h>
#include "cutvex/engine.hpp"
using namespace cutvex;

extern "C" {
JNIEXPORT jlong JNICALL Java_com_example_kineo_1studio_NativeTimeline_load(JNIEnv* env, jobject, jstring text) {
  const char* s = env->GetStringUTFChars(text, nullptr);
  Project* p = nullptr;
  try { p = new Project(projectFromJson(json::parse(s))); } catch (const Error&) {} catch (const std::exception&) {}
  env->ReleaseStringUTFChars(text, s);
  return reinterpret_cast<jlong>(p);
}
JNIEXPORT void JNICALL Java_com_example_kineo_1studio_NativeTimeline_free(JNIEnv*, jobject, jlong h) {
  delete reinterpret_cast<Project*>(h);
}
JNIEXPORT jstring JNICALL Java_com_example_kineo_1studio_NativeTimeline_frame(JNIEnv* env, jobject, jlong h, jlong us) {
  // ASCII output: JNI strings are not plain UTF-8, so emoji must be escaped.
  try { return env->NewStringUTF(evaluateFrame(*reinterpret_cast<Project*>(h), us).dump(-1, ' ', true).c_str()); }
  catch (...) { return env->NewStringUTF("{\"layers\":[],\"audio\":[]}"); }
}
}
