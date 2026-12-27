#!/bin/sh
# Fetches the speech model for automatic captions (OpenAI Whisper "base", MIT licence, 60 MB). It becomes part of the APK, so the app
# works without internet and without a server. Use it as: tools/get_speech_model.sh [target file]
set -e
to=${1:-mobile/android/app/src/main/assets/speech/model.bin}
mkdir -p "$(dirname "$to")"
# The voice detector (Silero v6.2, MIT licence, from the files of whisper.cpp) lies in the repository.
cp "$(dirname "$0")/../speech/vad.bin" "$(dirname "$to")/vad.bin"
test -s "$to" || curl -fL --retry 5 --retry-all-errors -o "$to" https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin
sha256sum "$to"
SUM=422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898
test -z "$SUM" || echo "$SUM  $to" | sha256sum -c -
