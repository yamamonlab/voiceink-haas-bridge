# 取得する版。変える時は scripts/model.sha256 も作り直し、公式コードの差分を読む。
HAAS_CODE_COMMIT=e8764a8b01a3db66b1260eb43b424c3a3536828a
HAAS_MODEL_REVISION=d94a9ea278fe0b23d2e4fcc3c4d5e11d547ee061
HAAS_MODEL_ROOT="$PWD/.deps/models/$HAAS_MODEL_REVISION"
DATA_DIR="$HOME/Library/Application Support/voiceink-haas-bridge"

# 辞書がなければ、同梱の辞書を置く。書き換えた辞書は上書きしない。
place_words() {
  [[ -e "$DATA_DIR/words.txt" ]] && return 0
  mkdir -p "$DATA_DIR"
  chmod 700 "$DATA_DIR"
  cp words/dev-ai.txt "$DATA_DIR/words.txt"
}
