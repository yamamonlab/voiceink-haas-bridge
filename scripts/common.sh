# 取得する版。変える時は scripts/model.sha256 も作り直し、公式コードの差分を読む。
HAAS_CODE_COMMIT=e8764a8b01a3db66b1260eb43b424c3a3536828a
HAAS_MODEL_REVISION=d94a9ea278fe0b23d2e4fcc3c4d5e11d547ee061
HAAS_MODEL_ROOT="$PWD/.deps/models/$HAAS_MODEL_REVISION"
DATA_DIR="$HOME/Library/Application Support/voiceink-haas-bridge"
APP_DIR="$DATA_DIR/app"
APP_MODEL="$APP_DIR/models/$HAAS_MODEL_REVISION/Haas-ja-v1.5-fp16"

# 起動に使うモデルを専用フォルダへ写す。macOS は置き場所ごとに変換済みデータ(約1.2GB)を作るので、
# お試しと自動起動で同じ場所を使う。
place_model() {
  local target="$APP_DIR/models/$HAAS_MODEL_REVISION" config="$APP_MODEL/config.json" partial sums="$PWD/scripts/model.sha256"
  mkdir -p "$APP_DIR/models"
  chmod 700 "$DATA_DIR" "$APP_DIR"
  if [[ ! -d "$target" ]]; then
    [[ -d "$HAAS_MODEL_ROOT/Haas-ja-v1.5-fp16" ]] || { echo "先に scripts/setup.sh を実行してください" >&2; return 1; }
    # 途中で止まっても、中途半端なモデルを使わない。APFS では容量をほとんど増やさずに写せる。
    partial="$(mktemp -d "$APP_DIR/models/partial.XXXXXX")"
    cp -cR "$HAAS_MODEL_ROOT/Haas-ja-v1.5-fp16" "$partial/"
    (cd "$partial" && shasum -a 256 -c "$sums" >/dev/null)
    mv "$partial" "$target"
  fi
  # モデルは録音の長さ別に4つの入口(約5・10・20・30秒)を持ち、macOS は入口ごとに変換済みデータを作る。
  # 短い録音は余白で埋めて読むので、30秒の入口だけでも結果は変わらない。
  if [[ "$(plutil -extract windows json -o - "$config")" != "[3008]" ]]; then
    plutil -replace windows -json '[3008]' -o "$config.new" "$config"
    mv -f "$config.new" "$config"
  fi
}

# 辞書がなければ、同梱の辞書を置く。書き換えた辞書は上書きしない。
place_words() {
  [[ -e "$DATA_DIR/words.txt" ]] && return 0
  mkdir -p "$DATA_DIR"
  chmod 700 "$DATA_DIR"
  cp words/dev-ai.txt "$DATA_DIR/words.txt"
}
