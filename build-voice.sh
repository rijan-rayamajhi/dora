#!/bin/sh
# Prepares Dora's built-in voice. Needed once; install.sh calls it only when something is missing.
set -e; cd "$(dirname "$0")"
if [ ! -x Dora/speech/DoraVoice ]; then
  echo "Building the voice engine (once, about 15 minutes)…"
  B="${DORA_VOICE_BUILD:-${TMPDIR:-/tmp}/dora-voice-build}"
  (cd voice-src && xcodebuild -scheme DoraVoice -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath "$B" -skipMacroValidation build -quiet)
  R="$B/Build/Products/Release"
  cp "$R/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib" Dora/speech/mlx.metallib
  cp "$R/DoraVoice" Dora/speech/DoraVoice
fi
# A Mac with her earlier version already has the voice.
H="$HOME/Library/Application Support"
if [ -d "$H/Edith/voice-model" ] && [ ! -d "$H/Dora/voice-model" ]; then mkdir -p "$H/Dora"; cp -cR "$H/Edith/voice-model" "$H/Dora/voice-model"; fi
D="$HOME/Library/Application Support/Dora/voice-model/hub/mlx-audio/mlx-community_OmniVoice-bf16"
if [ ! -f "$D/.mlx-audio-snapshot.json" ]; then
  echo "Downloading the voice (1.6 GB, once)…"; mkdir -p "$D/audio_tokenizer"
  V=8fb0b754cad788aaefec690cd55c207e8a628f85
  for f in config.json tokenizer.json tokenizer_config.json chat_template.jinja model.safetensors audio_tokenizer/config.json audio_tokenizer/preprocessor_config.json audio_tokenizer/model.safetensors; do
    curl -fL --progress-bar "https://huggingface.co/mlx-community/OmniVoice-bf16/resolve/$V/$f" -o "$D/$f"
  done
  # Size and checksum of every file, as published; a damaged or different file is thrown away.
  (cd "$D" && shasum -a 256 -c - >/dev/null) <<'SUMS' || { echo "The voice arrived damaged. Run this again."; rm -f "$D/model.safetensors" "$D/audio_tokenizer/model.safetensors"; exit 1; }
e2e13755cca29061b09d0c0c4b945e1a65179de8ec522de18e86794425f86c9f  config.json
408f669b7e2b045fdf54201d815bd364e6667dbd845115da81239c40bc6dcfd1  tokenizer.json
49f78845596a82bf15c83673794bdf9f76f812b11f60ab6a2239d9be65b00676  tokenizer_config.json
a55ee1b1660128b7098723e0abcd92caa0788061051c62d51cbe87d9cf1974d8  chat_template.jinja
eefb20806f7104e77c9a5277c9df0f9bb8826b08eb1d4e8ab2b9829b6ef9fac1  audio_tokenizer/config.json
ae61eea88558608ee2fa86d2aec9fce8d99a5ff75d09cb7651ccce21ae1d9084  audio_tokenizer/preprocessor_config.json
8ef745bfbabeb3bd9ebbdc69e7b6a05e43e191d0208dabfcf7adc42ca89c6580  audio_tokenizer/model.safetensors
5768f3f1d11ee8b3ec31fe906e5d6f5934fdc397e3e5b818de85b70b0e1a2e7e  model.safetensors
SUMS
  { printf '{"revision":"%s","files":[' "$V"; s=""; (cd "$D"; for f in *.json *.jinja *.safetensors audio_tokenizer/*; do printf '%s{"rfilename":"%s","size":%s}' "$s" "$f" "$(stat -f %z "$f")"; s=","; done); printf ']}'; } > "$D/.tmp-snapshot"
  mv "$D/.tmp-snapshot" "$D/.mlx-audio-snapshot.json"
fi

# Her ear for Nepali mixed with English (SraVaani, 0.9 GB, once).
E="$HOME/Library/Application Support/Dora/voice-model/ear"; mkdir -p "$E"
if [ ! -f "$E/model.safetensors" ]; then
  for f in config.json model.safetensors; do curl -fL --progress-bar "https://huggingface.co/officialuser/sravaani-nepali-english-codemix-asr-MLX/resolve/eb11dc96170d9bc122bc5f45785dc13dac0e3edf/$f" -o "$E/$f.part"; done
  (cd "$E" && shasum -a 256 -c - >/dev/null) <<'SUMS' || { echo "The ear arrived damaged. Run this again."; rm -f "$E/config.json.part" "$E/model.safetensors.part"; exit 1; }
93799876085b3ecb9b20f0e2de53d759f3b17d7472b9d4895e568469c8c6d0e8  config.json.part
72f40413c9585eead412b7f3b675b64f94d3b86c4b40b88e21357c7fcc265846  model.safetensors.part
SUMS
  mv "$E/config.json.part" "$E/config.json"; mv "$E/model.safetensors.part" "$E/model.safetensors"
fi

# Smart Turn: hears whether a sentence is finished (32 MB, part of the app).
U=Dora/speech/turn; mkdir -p "$U"
if [ ! -f "$U/model.safetensors" ]; then
  for f in config.json model.safetensors; do curl -fL --progress-bar "https://huggingface.co/mlx-community/smart-turn-v3/resolve/74af1538ebace37b0fcc667a6a8a3d902d73eee0/$f" -o "$U/$f.part"; done
  (cd "$U" && shasum -a 256 -c - >/dev/null) <<'SUMS' || { echo "Smart Turn arrived damaged. Run this again."; rm -f "$U"/*.part; exit 1; }
44492cae08ddac368d225a153db31e570af46e0d62b7aff459ae2b19b01caed7  config.json.part
12d072e170f17145340ffcc4318530249faca9704748d16130a325ddb7ac2cd6  model.safetensors.part
SUMS
  mv "$U/config.json.part" "$U/config.json"; mv "$U/model.safetensors.part" "$U/model.safetensors"
fi
