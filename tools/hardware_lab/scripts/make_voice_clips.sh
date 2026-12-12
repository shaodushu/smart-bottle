#!/usr/bin/env bash
# 生成预置提醒语音，供：sb-sim bridge --audio-clip-dir <dir>
# 要求 macOS 的 say / afconvert；输出 16 kHz 单声道 16-bit PCM WAV。
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
out="${1:-$root/tools/hardware_lab/audio}"
voice="${TTS_VOICE:-Tingting}"
drink_text="${DRINK_TEXT:-该喝水啦，起来喝口水吧。}"
posture_text="${POSTURE_TEXT:-坐直一点，别驼背。}"

mkdir -p "$out"
say -v "$voice" -o "$out/drink.aiff" "$drink_text"
say -v "$voice" -o "$out/posture.aiff" "$posture_text"
afconvert -f WAVE -d LEI16@16000 -c 1 "$out/drink.aiff" "$out/drink.wav"
afconvert -f WAVE -d LEI16@16000 -c 1 "$out/posture.aiff" "$out/posture.wav"
rm -f "$out/drink.aiff" "$out/posture.aiff"
ls -l "$out"/*.wav
