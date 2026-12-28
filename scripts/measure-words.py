#!/usr/bin/env python3
"""辞書の効き目と、ふつうの文への悪影響を、macOS の合成音声で測る。

使い方: scripts/measure-words.py [辞書]
辞書なしと辞書ありの両方で変換して比べる。実際の声での精度を示すものではない。
"""
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CARRIERS = ["昨日から{}を使っています。", "次は{}について調べておいてください。"]


def model_directory():
    # 自動起動に使っているモデルがあれば、それを使う。macOS のキャッシュを二重に作らずに済む。
    installed = Path.home() / "Library/Application Support/voiceink-haas-bridge/app/models"
    revision = re.search(r"HAAS_MODEL_REVISION=(\w+)", (ROOT / "scripts/common.sh").read_text())[1]
    for root in (installed, ROOT / ".deps/models"):
        model = root / revision / "Haas-ja-v1.5-fp16"
        if model.is_dir():
            return model
    sys.exit("モデルがありません。先に scripts/setup.sh を実行してください")


def speak(text, path):
    aiff = path.with_suffix(".aiff")
    subprocess.run(["say", "-v", "Kyoko", "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, path], check=True)


def transcribe(words, recordings):
    command = [ROOT / ".build/release/haas-bridge", "transcribe", "--model", model_directory(), "--words", words]
    result = subprocess.run([*command, *recordings], check=True, capture_output=True, text=True)
    lines = result.stdout.split("\n")[:-1]
    if len(lines) != len(recordings):
        sys.exit("変換結果の数が合いません:\n" + result.stdout)
    return lines


def correct(written, text):
    return re.search(rf"(?<![A-Za-z]){re.escape(written)}(?![A-Za-z])", text) is not None


def main():
    dictionary = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "words/dev-ai.txt"
    entries = [line.split("=", 1) for line in dictionary.read_text().splitlines() if "=" in line and line[0] != "#"]
    terms = [(w.strip(), c.format(r.split("、")[0])) for w, r in entries for c in CARRIERS]
    ordinary = (ROOT / "words/ordinary-sentences.txt").read_text().splitlines()
    sentences = [text for _, text in terms] + ordinary
    with tempfile.TemporaryDirectory() as directory:
        recordings = [Path(directory) / f"{i}.wav" for i in range(len(sentences))]
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(speak, sentences, recordings))
        empty = Path(directory) / "empty.txt"
        empty.touch()
        without, with_words = transcribe(empty, recordings), transcribe(dictionary, recordings)
    count = len(terms)
    score = [sum(correct(w, t) for (w, _), t in zip(terms, texts)) for texts in (without, with_words)]
    print(f"用語 {len(entries)} 語 × {len(CARRIERS)} 文: 正しい表記 辞書なし {score[0]}/{count} → 辞書あり {score[1]}/{count}")
    missed = [w for (w, _), t in zip(terms, with_words) if not correct(w, t)]
    print("2文とも外れ:", "、".join(sorted({w for w in missed if missed.count(w) == len(CARRIERS)})) or "なし")
    changed = [(a, b) for a, b in zip(without[count:], with_words[count:]) if a != b]
    print(f"ふつうの文 {len(ordinary)} 文のうち、辞書で変わった文: {len(changed)}")
    for a, b in changed:
        print(f"  {a} → {b}")


if __name__ == "__main__":
    main()
