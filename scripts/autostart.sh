#!/usr/bin/env bash
# ログイン時の自動起動を付ける(on)、外す(off)、今の状態を見る(status)。
# 自動起動のプログラムはデスクトップのファイルを読めないことがあるので、本体とモデルを専用フォルダへ写して使う。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh

label=io.yamamonlab.voiceink-haas-bridge
domain="gui/$(id -u)"
plist="$HOME/Library/LaunchAgents/$label.plist"
app="$DATA_DIR/app"
model="$app/models/$HAAS_MODEL_REVISION"
log="$HOME/Library/Logs/voiceink-haas-bridge.log"
port=8765

loaded() { launchctl print "$domain/$label" >/dev/null 2>&1; }
healthy() { curl -fsS -m 2 "http://127.0.0.1:$port/health" >/dev/null 2>&1; }

stop() {
  loaded || return 0
  launchctl bootout "$domain/$label" || true
  for _ in $(seq 1 50); do loaded || return 0; sleep 0.2; done
  echo "止められませんでした" >&2
  return 1
}

case "${1:-}" in
on)
  [[ -x .build/release/haas-bridge ]] || { echo "先に scripts/setup.sh を実行してください" >&2; exit 1; }
  stop
  if lsof -nP -iTCP:$port -sTCP:LISTEN >/dev/null 2>&1; then
    echo "ポート $port が使用中です。scripts/run.sh を動かしていれば Control + C で止めてください" >&2
    exit 1
  fi
  place_words
  mkdir -p "$app/models" "$HOME/Library/LaunchAgents"
  chmod 700 "$app"
  if [[ ! -d "$model" ]]; then
    # 途中で止まっても、中途半端なモデルを使わない。APFS では容量をほとんど増やさずに写せる。
    partial="$(mktemp -d "$app/models/partial.XXXXXX")"
    cp -cR "$HAAS_MODEL_ROOT/Haas-ja-v1.5-fp16" "$partial/"
    sums="$PWD/scripts/model.sha256"
    (cd "$partial" && shasum -a 256 -c "$sums" >/dev/null)
    mv "$partial" "$model"
  fi
  # 上書きすると macOS が署名の不一致で止めることがあるので、別名で置いてから差し替える。
  cp .build/release/haas-bridge "$app/haas-bridge.new"
  mv -f "$app/haas-bridge.new" "$app/haas-bridge"

  plutil -create xml1 "$plist"
  plutil -insert Label -string "$label" "$plist"
  plutil -insert ProgramArguments -array "$plist"
  i=0
  for argument in "$app/haas-bridge" serve --model "$model/Haas-ja-v1.5-fp16" --port "$port"; do
    plutil -insert "ProgramArguments.$i" -string "$argument" "$plist"
    i=$((i + 1))
  done
  plutil -insert RunAtLoad -bool true "$plist"
  # 落ちた時だけ起動し直す。続けて失敗する時は60秒おき。
  plutil -insert KeepAlive -dictionary "$plist"
  plutil -insert KeepAlive.SuccessfulExit -bool false "$plist"
  plutil -insert ThrottleInterval -integer 60 "$plist"
  plutil -insert ProcessType -string Interactive "$plist"
  plutil -insert StandardOutPath -string "$log" "$plist"
  plutil -insert StandardErrorPath -string "$log" "$plist"
  plutil -lint -s "$plist"

  launchctl enable "$domain/$label"
  launchctl bootstrap "$domain" "$plist"
  echo "起動しています(初回は1分ほど)"
  for _ in $(seq 1 180); do
    if healthy; then echo "自動起動を付けました。今も動いています。"; exit 0; fi
    sleep 1
  done
  echo "起動を確認できませんでした。$log を見てください" >&2
  exit 1
  ;;
off)
  stop
  rm -f "$plist"
  echo "自動起動を外しました。本体とモデルは $app に残っています。"
  ;;
status)
  if loaded; then echo "自動起動: 入"; else echo "自動起動: 切"; fi
  if healthy; then echo "受付: できます"; else echo "受付: 止まっているか、準備中です"; fi
  ;;
*)
  echo "使い方: scripts/autostart.sh on | off | status" >&2
  exit 1
  ;;
esac
