#!/usr/bin/env python3
"""Neural offline TTS (Kokoro-82M via kokoro-onnx). Not a clone of anyone's voice.

Usage: kokoro_tts.py SCENES_JSON OUT_DIR [VOICE] [SPEED]
Defaults: Kokoro's default voice af_heart, at normal speed (1.0).
Models (~350 MB) are downloaded once into docs/video/.models/ (gitignored).

Narration conventions (scenes.json):
  - Spell acronyms with spaces, "M C P", "A P I": they are spoken as letter names.
  - "[pause 0.8]" inserts that many seconds of real silence.
"""
import json, os, re, sys, urllib.request
import soundfile as sf
from kokoro_onnx import Kokoro

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, ".models")
BASE = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
FILES = ["kokoro-v1.0.onnx", "voices-v1.0.bin"]


def fetch():
    os.makedirs(MODELS, exist_ok=True)
    for f in FILES:
        p = os.path.join(MODELS, f)
        if not os.path.exists(p):
            print("downloading", f)
            urllib.request.urlretrieve(BASE + f, p)


# The phonemizer mangles spelled-out letters ("A I" -> "uh eye"), so acronyms
# are spliced in as explicit IPA letter names.
LETTERS = {
    "A": "ˈeɪ", "B": "bˈiː", "C": "sˈiː", "D": "dˈiː", "E": "ˈiː", "F": "ˈɛf", "G": "dʒˈiː",
    "H": "ˈeɪtʃ", "I": "ˈaɪ", "J": "dʒˈeɪ", "K": "kˈeɪ", "L": "ˈɛl", "M": "ˈɛm", "N": "ˈɛn",
    "O": "ˈoʊ", "P": "pˈiː", "Q": "kjˈuː", "R": "ˈɑːɹ", "S": "ˈɛs", "T": "tˈiː", "U": "jˈuː",
    "V": "vˈiː", "W": "dˈʌbəljuː", "X": "ˈɛks", "Y": "wˈaɪ", "Z": "zˈiː",
}
ACRONYM = re.compile(r"\b((?:[A-Z] )+[A-Z])\b('s)?")
PAUSE = re.compile(r"\[pause ([0-9.]+)\]")


def speakable(text):
    """Scene text for the ear."""
    text = text.replace("obsidian dash M C P dash server", "obsidian M C P server")
    text = text.replace("setup-vault dot s h", "setup vault dot S H")
    return text


def to_phonemes(k, text):
    """Phonemize normally, but speak acronyms as letter names. Possessive 's becomes a plain z."""
    out, pos = [], 0
    for m in ACRONYM.finditer(text):
        before = text[pos:m.start()].strip()
        if before:
            out.append(k.tokenizer.phonemize(before, "en-us"))
        out.append(" ".join(LETTERS[c] for c in m.group(1).split()) + ("z" if m.group(2) else ""))
        pos = m.end()
    rest = text[pos:].strip()
    if rest:
        out.append(k.tokenizer.phonemize(rest, "en-us"))
    return " ".join(out)


def synth(k, text, voice, speed):
    """Synthesise each part between [pause N] markers and put real silence between them."""
    import numpy as np
    parts, sr = [], 24000
    for i, piece in enumerate(PAUSE.split(speakable(text))):  # text, secs, text, secs, ...
        if i % 2 == 1:
            parts.append(np.zeros(int(float(piece) * sr), dtype="float32"))
        elif piece.strip():
            samples, sr = k.create(to_phonemes(k, piece.strip()), voice=voice, speed=speed,
                                   lang="en-us", is_phonemes=True)
            parts.append(samples)
    return np.concatenate(parts), sr


def main():
    scenes_path, out_dir = sys.argv[1], sys.argv[2]
    voice = sys.argv[3] if len(sys.argv) > 3 else "af_heart"
    speed = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
    fetch()
    k = Kokoro(os.path.join(MODELS, FILES[0]), os.path.join(MODELS, FILES[1]))
    os.makedirs(out_dir, exist_ok=True)
    for s in json.load(open(scenes_path)):
        samples, sr = synth(k, s["narration"], voice, speed)
        out = os.path.join(out_dir, s["id"] + ".wav")
        sf.write(out, samples, sr)
        print("generated", out, f"[kokoro:{voice} x{speed}]")


if __name__ == "__main__":
    main()
