# Speech to text on the phone: whisper.cpp (MIT licence) with a small wrapper. No server is involved.
cmake_minimum_required(VERSION 3.22)
project(cutvex_speech LANGUAGES C CXX)
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
FetchContent_Declare(whisper
  URL https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v1.9.6.tar.gz
  URL_HASH SHA256=7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445
  SOURCE_SUBDIR only-the-files)   # built below, once for each kind of processor
FetchContent_MakeAvailable(whisper)
set(W ${whisper_SOURCE_DIR})
set(G ${W}/ggml/src)
set(GGML_VERSION 0)
set(GGML_BUILD_COMMIT none)
configure_file(${G}/ggml-version.h.in ${CMAKE_CURRENT_BINARY_DIR}/ggml-version.h @ONLY)
if(ANDROID)
  set(CPU ${ANDROID_ABI})
else()
  set(CPU ${CMAKE_SYSTEM_PROCESSOR})
endif()
if(CPU MATCHES "arm|aarch64")
  set(ARCH ${G}/ggml-cpu/arch/arm/quants.c ${G}/ggml-cpu/arch/arm/repack.cpp)
else()
  set(ARCH ${G}/ggml-cpu/arch/x86/quants.c ${G}/ggml-cpu/arch/x86/repack.cpp)
endif()

# The model asks after every small step whether it should go on. That makes "Cancel" immediate and gives real progress.
file(READ ${G}/ggml-cpu/ggml-cpu.cpp TEXT)
string(REPLACE "ctx->abort_callback      = NULL;" "ctx->abort_callback      = cutvex_step;" STEPS "${TEXT}")
if(STEPS STREQUAL TEXT)
  message(FATAL_ERROR "ggml-cpu.cpp has changed: the step callback must be set in another way")
endif()
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/ggml-cpu-steps.cpp "extern \"C\" bool cutvex_step(void*);\n${STEPS}")

function(speech_library name)
  add_library(${name} SHARED ${CMAKE_CURRENT_SOURCE_DIR}/speech.cpp ${W}/src/whisper.cpp ${W}/src/aneforge/whisper-aneforge.cpp ${ARCH}
    ${G}/ggml.c ${G}/ggml.cpp ${G}/ggml-alloc.c ${G}/ggml-backend.cpp ${G}/ggml-backend-meta.cpp ${G}/ggml-backend-reg.cpp
    ${G}/ggml-backend-dl.cpp ${G}/ggml-opt.cpp ${G}/ggml-threading.cpp ${G}/ggml-quants.c ${G}/gguf.cpp
    ${G}/ggml-cpu/ggml-cpu.c ${CMAKE_CURRENT_BINARY_DIR}/ggml-cpu-steps.cpp ${G}/ggml-cpu/repack.cpp ${G}/ggml-cpu/hbm.cpp ${G}/ggml-cpu/quants.c
    ${G}/ggml-cpu/traits.cpp ${G}/ggml-cpu/amx/amx.cpp ${G}/ggml-cpu/amx/mmq.cpp ${G}/ggml-cpu/tiled/tiled.cpp
    ${G}/ggml-cpu/tiled/tiled-kernel.cpp ${G}/ggml-cpu/binary-ops.cpp ${G}/ggml-cpu/unary-ops.cpp ${G}/ggml-cpu/vec.cpp ${G}/ggml-cpu/ops.cpp)
  target_compile_features(${name} PRIVATE cxx_std_17 c_std_11)
  target_include_directories(${name} PRIVATE ${CMAKE_CURRENT_BINARY_DIR} ${W}/include ${W}/src ${W}/ggml/include ${G} ${G}/ggml-cpu)
  target_compile_definitions(${name} PRIVATE GGML_USE_CPU GGML_USE_CPU_REPACK _GNU_SOURCE WHISPER_VERSION="1.9.6")
  # Always optimised: without it this would be thirty times slower.
  target_compile_options(${name} PRIVATE -O3 -w -fvisibility=hidden -ffunction-sections -fdata-sections ${ARGN})
  target_link_options(${name} PRIVATE -Wl,--gc-sections -Wl,--no-undefined)
  find_package(Threads REQUIRED)
  target_link_libraries(${name} PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
  if(ANDROID)
    target_sources(${name} PRIVATE ${CMAKE_CURRENT_FUNCTION_LIST_DIR}/jni_android.cpp)
    target_link_options(${name} PRIVATE -Wl,-z,max-page-size=16384 -Wl,--exclude-libs,ALL)
    target_link_libraries(${name} PRIVATE log android)
  endif()
endfunction()

if(CPU STREQUAL "arm64-v8a")
  speech_library(cutvex_speech)
  # Processors since about 2018 have instructions that make this twice as fast. The app checks before loading it.
  speech_library(cutvex_speech_fast -march=armv8.2-a+fp16+dotprod)
elseif(CPU STREQUAL "armeabi-v7a")
  speech_library(cutvex_speech -mfpu=neon-vfpv4)
elseif(CPU STREQUAL "x86_64" AND ANDROID)
  speech_library(cutvex_speech -msse4.2)   # emulators only
else()
  speech_library(cutvex_speech -march=native)
endif()
if(NOT ANDROID)
  add_executable(speech_test speech_test.cpp)
  target_link_libraries(speech_test PRIVATE cutvex_speech)
endif()
