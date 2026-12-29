# voiceink-haas-bridge

[VoiceInk](https://github.com/Beingpax/VoiceInk) の音声認識に、日本語特化モデルの [Haas-ja-v1.5](https://huggingface.co/third-intelligence/Haas-ja-v1.5) を使えるようにするツールです。Mac の中で動く小さなサーバーが VoiceInk から録音を受け取り、文字にして返します。

*A local server that lets VoiceInk (macOS dictation app) use Haas-ja-v1.5, a speech recognition model built for Japanese. Runs entirely on your Mac. Docs are in Japanese.*

## 背景

VoiceInk をはじめ、オープンソースの音声入力アプリの多くは世界中のユーザーに向けて作られています。日本語で使うときの選択肢は、主に Whisper などの多言語モデルです。Whisper は精度の高いモデルですが、日本語の音声入力に使うと、変換の遅さと誤変換が気になっていました。

Haas-ja-v1.5 は日本語専用のモデルです。変換が速く、[開発元の評価](https://huggingface.co/third-intelligence/Haas-ja-v1.5)では、比較したオープンモデルの中で最も高い精度が出ています。ただ、日本語しか扱えないモデルが、世界向けのアプリに標準で入る見込みは高くないと思っています。

そこで、VoiceInk のカスタムモデル機能から Haas を呼び出せる仕組みを作り、日本語で VoiceInk を使う人が誰でも試せるように公開しました。

## できること

- Haas-ja-v1.5 での文字起こし（音声は Mac の外に送りません）
- 「えー」「あのー」や言い直しの除去
- 用語の登録（AI・開発用語を約100語、最初から登録済み）
- ログイン時の自動起動

M2 Pro の MacBook では、8秒の録音が約0.14秒、6分22秒の録音が約4秒で文字になりました。

話している途中の文字表示には対応していません。日本語以外の言語と、約70分を超える録音も扱えません。

## 必要なもの

- Apple シリコンの Mac（macOS 15 以降）
- Xcode Command Line Tools（Swift 6 以降）
- VoiceInk（2.21 で動作確認）
- 約5GBの空き容量

## インストール

```bash
git clone https://github.com/yamamonlab/voiceink-haas-bridge.git
cd voiceink-haas-bridge
scripts/setup.sh          # モデル（約1.3GB）の取得とビルド
scripts/autostart.sh on   # 起動と、自動起動の設定
```

自動起動を設定せずに試す場合は、`scripts/autostart.sh on` の代わりに `scripts/run.sh` を実行してください。Control + C で止まります。

## VoiceInk の設定

API Key をクリップボードにコピーします。

```bash
.build/release/haas-bridge token
```

VoiceInk の **AI Models** → **Custom** → **Custom Transcription Models** で ＋ を押し、次の内容を入力します。

| 項目 | 値 |
|---|---|
| Display Name | Haas 日本語（好きな名前で構いません） |
| API Endpoint | `http://127.0.0.1:8765/v1/audio/transcriptions` |
| API Key | コピーしたものを貼り付け |
| Model Name | `haas-ja-v1.5-clean` |

**Test** が成功したら **Add Model** で追加し、**Modes** で使うモードの **Model** に選んでください。

「えー」なども含めて話したとおりに書き起こす場合は、Model Name を `haas-ja-v1.5` にします。

## 用語の登録

`~/Library/Application Support/voiceink-haas-bridge/words.txt` に、`表記=読み` の形で1行ずつ書きます。保存すると次の録音から反映されます。

```text
Claude Code=クロードコード
Next.js=ネクストジェーエス、ネクストjs
```

うまく変換されない用語は、実際に出力された文字を読みに足すと直ることがあります。上の例の「ネクストjs」がそれです。

「カーソル」（Cursor）や「ラスト」（Rust）のように、普段の会話にも出てくる読みを登録すると、関係のない文まで変わってしまうので注意してください。

VoiceInk 側の辞書（Vocabulary）の内容は Haas には渡りません。

最初から入っている用語は [words/dev-ai.txt](words/dev-ai.txt) にあります。macOS の合成音声で101語を2文ずつ読ませたところ、正しい表記になったのは202回中179回でした（登録なしでは2回）。実際の声では結果が変わります。一度起動したあとなら、`scripts/measure-words.py` で同じ測定ができます。

## 自動起動の管理

```bash
scripts/autostart.sh status   # 状態の確認
scripts/autostart.sh off      # 停止と解除
```

ログインしてから使えるようになるまで30秒ほどかかります。

本体とモデルは `~/Library/Application Support/voiceink-haas-bridge/app` にコピーされます。コードを変更したときは `swift build -c release` でビルドし、もう一度 `scripts/autostart.sh on` を実行してください。古い変換済みデータも、このときに消えます。`run.sh` だけで使っている場合は、更新後に `~/Library/Caches/haas-bridge` を消してください（次の起動で作り直されます）。

メモリは約0.5GB使います。ディスクは、モデル（約1.3GB）、macOS が作る変換済みデータ（約1.2GB）、ビルド結果（約0.6GB）を合わせて約3GBです。

変換済みデータは録音の長さの区分ごとに作られます。以前は4区分すべてを使い、約4.8GBになっていました。今は30秒の区分だけを使います。手元の250件では変換結果がすべて同じで、10秒以下の録音にかかる時間は0.04〜0.07秒から0.13〜0.14秒に延びました。

## プライバシーとセキュリティ

- サーバーは `127.0.0.1` だけで待ち受けます。文字起こしには API Key が必要で、Web ページからの接続は拒否します。
- 録音は変換中だけ一時ファイルに置き、終わったら削除します。
- ログ（`~/Library/Logs/voiceink-haas-bridge.log`）に残るのは、録音のサイズ、文字数、処理時間です。話した内容は残りません。
- 取得する公式コードのバージョンは固定し、モデルはハッシュ値で確認しています。

## 開発

```bash
swift test   # scripts/setup.sh の実行後に使えます
```

実装には Claude Code を使っています。

個人で作っている試作品で、VoiceInk や Third Intelligence の公式ツールではありません。サポートはお約束できませんが、不具合や用語の追加は Issue で教えてください。

## ライセンス

[MIT License](LICENSE)

Haas-ja-v1.5 と [Haas-ASR](https://github.com/third-intelligence/Haas-ASR) は Third Intelligence が Apache License 2.0 で公開しているものです。このリポジトリには含まれず、セットアップ時に公式の配布元からダウンロードします。
