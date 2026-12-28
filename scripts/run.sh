#!/usr/bin/env bash
# 中継プログラムを起動する。止める時は Control + C。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh
place_words
exec .build/release/haas-bridge serve --model "$HAAS_MODEL_ROOT/Haas-ja-v1.5-fp16" "$@"
