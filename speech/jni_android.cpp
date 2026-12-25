#include <android/asset_manager_jni.h>
#include <jni.h>
#include "speech.h"

namespace {
struct Call { JNIEnv* env; jobject watcher; jmethodID progress, stopped; };
std::string escaped(const std::string& s) {
  std::string o;
  for (char c : s) { if (c == '"' || c == '\\') o += '\\'; if (static_cast<unsigned char>(c) >= 32) o += c; }
  return o;
}
} // namespace

/// Returns UTF-8 bytes of {"language", "error", "words": [[text, start, end], ...]}.
extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_example_kineo_1studio_SpeechText_listen(JNIEnv* env, jobject self, jobject assets, jstring name, jfloatArray pcm, jstring language, jdoubleArray cuts, jint threads) {
  const char* n = env->GetStringUTFChars(name, nullptr);
  AAsset* file = AAssetManager_open(AAssetManager_fromJava(env, assets), n, AASSET_MODE_STREAMING);
  env->ReleaseStringUTFChars(name, n);
  std::string out;
  if (!file) out = R"({"error":"the speech model is missing from this build","words":[]})";
  else {
    const char* l = env->GetStringUTFChars(language, nullptr);
    const std::string lang = l;
    env->ReleaseStringUTFChars(language, l);
    std::vector<float> samples(size_t(env->GetArrayLength(pcm)));
    env->GetFloatArrayRegion(pcm, 0, jsize(samples.size()), samples.data());
    std::vector<double> seams(size_t(env->GetArrayLength(cuts)));
    env->GetDoubleArrayRegion(cuts, 0, jsize(seams.size()), seams.data());
    jclass k = env->GetObjectClass(self);
    // The model asks for progress on this thread only.
    Call call{env, self, env->GetMethodID(k, "onProgress", "(D)V"), nullptr};
    struct Stop { JavaVM* vm; jobject self; jmethodID stopped; } stop{};
    env->GetJavaVM(&stop.vm); stop.self = env->NewGlobalRef(self); stop.stopped = env->GetMethodID(k, "isStopped", "()Z");
    struct Both { Call* c; Stop* s; } both{&call, &stop};
    auto r = cutvex::listen(
        {file, [](void* c, void* o, size_t size) { const int g = AAsset_read(static_cast<AAsset*>(c), o, size); return size_t(g < 0 ? 0 : g); },
         [](void* c) { return AAsset_getRemainingLength64(static_cast<AAsset*>(c)) <= 0; }},
        samples.data(), samples.size(), lang, threads,
        {&both, [](void* u, double p) { auto c = static_cast<Both*>(u)->c; c->env->CallVoidMethod(c->watcher, c->progress, p); },
         [](void* u) {   // may be asked from a worker thread
           auto s = static_cast<Both*>(u)->s; JNIEnv* e = nullptr;
           if (s->vm->GetEnv(reinterpret_cast<void**>(&e), JNI_VERSION_1_6) != JNI_OK) return false;
           return bool(e->CallBooleanMethod(s->self, s->stopped)); }}, seams);
    AAsset_close(file);
    env->DeleteGlobalRef(stop.self);
    out = "{\"language\":\"" + escaped(r.language) + "\",\"error\":\"" + escaped(r.error) + "\",\"words\":[";
    for (size_t i = 0; i < r.words.size(); ++i) {
      const auto& w = r.words[i];
      out += (i ? ",[\"" : "[\"") + escaped(w.text) + "\"," + std::to_string(w.start) + "," + std::to_string(w.end) + "]";
    }
    out += "]}";
  }
  jbyteArray b = env->NewByteArray(jsize(out.size()));
  env->SetByteArrayRegion(b, 0, jsize(out.size()), reinterpret_cast<const jbyte*>(out.data()));
  return b;
}
