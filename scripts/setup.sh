#!/usr/bin/env bash
# 公式コードとモデル(約1.3GB)を固定した版で取得し、照合してからビルドする。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh

if [[ "$(git -C .deps/Haas-ASR rev-parse HEAD 2>/dev/null || true)" != "$HAAS_CODE_COMMIT" ]]; then
  mkdir -p .deps/Haas-ASR
  git -C .deps/Haas-ASR init -q
  git -C .deps/Haas-ASR fetch -q --depth 1 https://github.com/third-intelligence/Haas-ASR.git "$HAAS_CODE_COMMIT"
  git -C .deps/Haas-ASR checkout -q --detach "$HAAS_CODE_COMMIT"
fi

mkdir -p "$HAAS_MODEL_ROOT"
sums="$PWD/scripts/model.sha256"
if ! (cd "$HAAS_MODEL_ROOT" && shasum -a 256 -c "$sums" >/dev/null 2>&1); then
  while read -r _ path; do
    mkdir -p "$HAAS_MODEL_ROOT/$(dirname "$path")"
    echo "取得中 $path"
    curl -fL --retry 3 --progress-bar -o "$HAAS_MODEL_ROOT/$path" \
      "https://huggingface.co/third-intelligence/Haas-ja-v1.5-CoreML/resolve/$HAAS_MODEL_REVISION/$path"
  done < "$sums"
  (cd "$HAAS_MODEL_ROOT" && shasum -a 256 -c "$sums")
fi

swift build -c release
echo "準備ができました。scripts/run.sh で試すか、scripts/autostart.sh on で自動起動を付けます。"
