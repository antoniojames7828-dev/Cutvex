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
JNIEXPORT jstring JNICALL Java_com_example_kineo_1studio_NativeTimeline_frame(JNIEnv* env, jobject, jlong h, jlong us, jint part) {
  // ASCII output: JNI strings are not plain UTF-8, so emoji must be escaped.
  try { return env->NewStringUTF(evaluateFrame(*reinterpret_cast<Project*>(h), us, static_cast<Part>(part)).dump(-1, ' ', true).c_str()); }
  catch (...) { return env->NewStringUTF("{\"layers\":[],\"audio\":[]}"); }
}
}

// ---- MP3 export ----
extern "C" {
#include "../third_party/shine/shine.h"

JNIEXPORT jlong JNICALL Java_com_example_kineo_1studio_Mp3_open(JNIEnv*, jobject, jint rate, jint kbps) {
  shine_config_t c{};
  shine_set_config_mpeg_defaults(&c.mpeg);
  c.wave.channels = 2; c.wave.samplerate = rate;
  c.mpeg.mode = SHINE_JOINT_STEREO; c.mpeg.bitrate = kbps;
  return reinterpret_cast<jlong>(shine_initialise(&c));
}
// `pcm` holds one pass of interleaved stereo; null ends the file.
JNIEXPORT jbyteArray JNICALL Java_com_example_kineo_1studio_Mp3_encode(JNIEnv* env, jobject, jlong h, jshortArray pcm) {
  auto s = reinterpret_cast<shine_t>(h);
  int n = 0;
  unsigned char* out;
  if (pcm) {
    jshort* p = env->GetShortArrayElements(pcm, nullptr);
    out = shine_encode_buffer_interleaved(s, p, &n);
    env->ReleaseShortArrayElements(pcm, p, JNI_ABORT);
  } else out = shine_flush(s, &n);
  jbyteArray r = env->NewByteArray(n);
  if (n > 0) env->SetByteArrayRegion(r, 0, n, reinterpret_cast<jbyte*>(out));
  return r;
}
JNIEXPORT void JNICALL Java_com_example_kineo_1studio_Mp3_close(JNIEnv*, jobject, jlong h) { shine_close(reinterpret_cast<shine_t>(h)); }
}
