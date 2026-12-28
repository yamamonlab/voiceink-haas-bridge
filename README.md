# voiceink-haas-bridge

macOS の音声入力アプリ [VoiceInk](https://github.com/Beingpax/VoiceInk) から、日本語専用の音声認識モデル [Haas-ja-v1.5](https://huggingface.co/third-intelligence/Haas-ja-v1.5) を使うための小さな中継プログラム。音声も文字も Mac の外へ送らない。

A small local bridge that lets VoiceInk, a macOS dictation app, use Haas-ja-v1.5, a Japanese speech recognition model. Everything runs on your Mac. Includes a tested dictionary of about 100 AI and developer terms. Documentation is in Japanese.

> 個人の試作です。VoiceInk と Third Intelligence の公式のものではありません。動作の保証や、問い合わせへの対応は約束できません。

```text
VoiceInk ──録音──▶ haas-bridge (127.0.0.1:8765) ──▶ Haas-ja-v1.5 (Core ML)
         ◀──文字──                               ◀── 辞書 words.txt
```

- 話し終えてから文字になるまでが速い。M2 Pro で、7秒の録音が約0.1秒、6分22秒の録音が4.2秒
- 「えー」「あのー」や言い直しを除ける
- 「クロードコード」を `Claude Code`、「ネクストジェーエス」を `Next.js` と書く辞書が付いている
- Mac にログインすると自動で起動する

## なぜ作ったか

愛用している VoiceInk は、日本語の AI・開発用語をよく書き間違えた。Haas-ja-v1.5 を使いたかったが、VoiceInk が読み込める手元のモデルは Whisper 形式だけだった。

選択肢は、Haas を使う別のアプリに乗り換える、アプリを自作する、今のアプリにつなぐ、の3つ。調べると Haas を使う音声入力アプリは既にあり、同じものを作る意味は薄い。VoiceInk には任意の接続先を登録する機能があるので、**足りない部分だけを作ってつなぐ**ことにした。

## 使い方

Apple シリコン、macOS 15 以降、Xcode Command Line Tools(Swift 6 以降)が必要。ディスクは約10GB空けておく(`run.sh` と自動起動の両方を使うなら約15GB)。

```bash
git clone https://github.com/yamamonlab/voiceink-haas-bridge.git
cd voiceink-haas-bridge
scripts/setup.sh                    # 初回だけ。公式コードとモデル約1.3GBを取得してビルドする
scripts/autostart.sh on             # 自動起動を付けて、今すぐ起動もする
.build/release/haas-bridge token    # API Key をクリップボードに入れる
```

自動起動を使わず試すだけなら、`scripts/run.sh` で起動し、Control + C で止める。

次に VoiceInk で登録する(2.21 で確認)。

1. **AI Models** → **Custom** → **Custom Transcription Models** の ＋ を押し、下の値を入れる
2. **Test** を押し、成功したら **Add Model** を押す
3. **Modes** で使うモードを開き、**Transcription** の **Model** に選んで保存する

| 欄 | 値 |
|---|---|
| Display Name | Haas 日本語 |
| API Endpoint | `http://127.0.0.1:8765/v1/audio/transcriptions` |
| API Key | クリップボードから貼り付け |
| Model Name | `haas-ja-v1.5-clean`(「えー」や言い直しを除く)か `haas-ja-v1.5`(言ったとおり) |

## 辞書

`~/Library/Application Support/voiceink-haas-bridge/words.txt` に「表記=読み」を1行ずつ書く。保存すると次の録音から効く。初回は、同梱の [words/dev-ai.txt](words/dev-ai.txt) が入る。VoiceInk の Vocabulary は Haas に届かない。

```text
Next.js=ネクストジェーエス、ネクストjs
```

作って分かったこと:

- **読みには、実際に出た形も書く。** 「VS Code」は「vsコード」のように、英字とカナが混ざって出る。カナの読みだけでは直らない。
- **日常の言葉と同じ読みは入れない。** Cursor(カーソル)や Rust(ラスト)を入れると、ふつうの文まで変わる。RAG は「RAGシステム=ラグシステム」のように組み合わせで入れる。

効き目は macOS の合成音声で測った。下の数字は `scripts/measure-words.py` で確かめられる。

| 測ったもの | 辞書なし | 同梱の辞書 |
|---|---|---|
| 用語 101語 × 2文で、正しい表記になった数 | 2 / 202 | **179 / 202** |
| ふつうの文 28文のうち、意図せず変わった数 | (基準) | 2 |

変わった2文は「駅前のマック」が Mac に、人名の「ジェイソン」が JSON になったもの。Issue、Python、Grok、Ollama、Perplexity、Dify、Xcode、GitHub Copilot、単独の RAG は、合成音声の2文とも正しくならなかった。

合成音声での結果なので、実際の声での精度を示すものではない。同梱の辞書には、作者の声で出た形も含む。

## 自動起動

ログインすると起動し、約30秒で使えるようになる。落ちた時は自動で起動し直す。

```bash
scripts/autostart.sh status    # 今の状態
scripts/autostart.sh off       # 止めて、自動起動も外す
```

- 本体とモデルは `~/Library/Application Support/voiceink-haas-bridge/app` に写して使う。コードを直したら、`swift build -c release` の後にもう一度 `on` を実行する。
- 記録は `~/Library/Logs/voiceink-haas-bridge.log`。
- メモリは約0.5GB。ディスクは、モデルのほかに macOS が作るキャッシュを約5.6GB使う(`~/Library/Caches/haas-bridge` と `~/Library/Caches/HaasCoreML`)。

## できないこと

- 話している途中の表示。VoiceInk の Custom Transcription が対応していない。
- 日本語以外の認識。
- 約70分(128 MB)を超える録音。

## 安全のための決まり

- 127.0.0.1 だけで待ち受け、API Key のない接続と Web ページからの接続を断る。起動確認用の `/health` だけは API Key なしで `ok` を返す。API Key は初回に作り、本人だけが読めるファイルに置く。
- 話した内容は記録しない。VoiceInk からの録音について画面と記録に出すのは、大きさ、文字数、時間だけ。録音は変換中だけ一時ファイルに置き、すぐ消す。途中で止めた時の残りは、次の起動で消す。
- 公式コードは `scripts/common.sh` のコミットに固定し、モデルは `scripts/model.sha256` で照合する。

## テスト

```bash
swift test    # モデルは不要。実際に待ち受けて、VoiceInk と同じ形で送る。先に scripts/setup.sh が要る
```

## 作り方と役割

- **山門 樹(yamamonlab)**: 課題の設定、乗り換えも自作もせずつなぐという判断、実際の声での検証、辞書の方針
- **Claude Code**: 既存アプリの調査、設計、実装、テスト、測定

コミットの作者名が Claude なのは、実装を任せたことを正直に残すため。

## ライセンス

このリポジトリのコードと辞書は [MIT](LICENSE)。Haas-ja-v1.5 と [Haas-ASR](https://github.com/third-intelligence/Haas-ASR) は Apache License 2.0(Third Intelligence)で、ここには含めず、`scripts/setup.sh` が公式の配布元から取得する。VoiceInk のコードは使っていない。
