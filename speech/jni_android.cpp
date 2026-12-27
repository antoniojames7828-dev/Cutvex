#include <android/asset_manager_jni.h>
#include <jni.h>
#include "speech.h"

namespace {
std::string escaped(const std::string& s) {
  std::string o;
  for (char c : s) { if (c == '"' || c == '\\') o += '\\'; if (static_cast<unsigned char>(c) >= 32) o += c; }
  return o;
}
} // namespace

namespace {
struct Watch {   // asks the app whether to go on, and tells it how far things are, from whichever thread works
  JavaVM* vm; jobject self; jmethodID progress, stopped;
  Watch(JNIEnv* env, jobject s) {
    env->GetJavaVM(&vm); self = env->NewGlobalRef(s);
    jclass k = env->GetObjectClass(s);
    progress = env->GetMethodID(k, "onProgress", "(D)V"); stopped = env->GetMethodID(k, "isStopped", "()Z");
  }
  JNIEnv* env() const { JNIEnv* e = nullptr; return vm->GetEnv(reinterpret_cast<void**>(&e), JNI_VERSION_1_6) == JNI_OK ? e : nullptr; }
  cutvex::Watcher watcher() {
    return {this, [](void* u, double p) { auto w = static_cast<Watch*>(u); if (auto e = w->env()) e->CallVoidMethod(w->self, w->progress, p); },
            [](void* u) { auto w = static_cast<Watch*>(u); auto e = w->env(); return e && e->CallBooleanMethod(w->self, w->stopped); }};
  }
};
cutvex::ModelSource source(AAsset* file) {
  return {file, [](void* c, void* o, size_t size) { const int g = AAsset_read(static_cast<AAsset*>(c), o, size); return size_t(g < 0 ? 0 : g); },
          [](void* c) { return AAsset_getRemainingLength64(static_cast<AAsset*>(c)) <= 0; }};
}
AAsset* open(JNIEnv* env, jobject assets, const char* name) { return AAssetManager_open(AAssetManager_fromJava(env, assets), name, AASSET_MODE_STREAMING); }
std::vector<float> floats(JNIEnv* env, jfloatArray a) { std::vector<float> v(size_t(env->GetArrayLength(a))); env->GetFloatArrayRegion(a, 0, jsize(v.size()), v.data()); return v; }
std::vector<double> doubles(JNIEnv* env, jdoubleArray a) { std::vector<double> v(size_t(env->GetArrayLength(a))); env->GetDoubleArrayRegion(a, 0, jsize(v.size()), v.data()); return v; }
} // namespace

/// Where somebody speaks: start, end, start, end ... in seconds.
extern "C" JNIEXPORT jdoubleArray JNICALL
Java_com_example_kineo_1studio_SpeechText_voices(JNIEnv* env, jobject self, jobject assets, jfloatArray pcm, jint threads) {
  Watch w(env, self);
  const auto samples = floats(env, pcm);
  std::vector<double> flat;
  if (AAsset* file = open(env, assets, "speech/vad.bin")) {
    for (auto [a, b] : cutvex::voices(source(file), samples.data(), samples.size(), threads, w.watcher())) { flat.push_back(a); flat.push_back(b); }
    AAsset_close(file);
  } else flat = {0, double(samples.size()) / 16000};
  env->DeleteGlobalRef(w.self);
  jdoubleArray r = env->NewDoubleArray(jsize(flat.size()));
  env->SetDoubleArrayRegion(r, 0, jsize(flat.size()), flat.data());
  return r;
}

/// Returns UTF-8 bytes of {"language", "error", "words": [[text, start, end], ...]}.
extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_example_kineo_1studio_SpeechText_listen(JNIEnv* env, jobject self, jobject assets, jstring name, jfloatArray pcm, jstring language, jdoubleArray cuts, jdoubleArray spoken, jint threads) {
  const char* n = env->GetStringUTFChars(name, nullptr);
  AAsset* file = AAssetManager_open(AAssetManager_fromJava(env, assets), n, AASSET_MODE_STREAMING);
  env->ReleaseStringUTFChars(name, n);
  std::string out;
  if (!file) out = R"({"error":"the speech model is missing from this build","words":[]})";
  else {
    const char* l = env->GetStringUTFChars(language, nullptr);
    const std::string lang = l;
    env->ReleaseStringUTFChars(language, l);
    const auto samples = floats(env, pcm);
    const auto flat = doubles(env, spoken);
    std::vector<std::pair<double, double>> voices;
    for (size_t i = 0; i + 1 < flat.size(); i += 2) voices.push_back({flat[i], flat[i + 1]});
    Watch w(env, self);
    auto r = cutvex::listen(source(file), samples.data(), samples.size(), lang, threads, w.watcher(), doubles(env, cuts), false, &voices);
    AAsset_close(file);
    env->DeleteGlobalRef(w.self);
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
