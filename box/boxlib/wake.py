"""Offline wake word detection with Vosk."""
import json
from pathlib import Path

from .audio import RATE


class Wake:
    def __init__(self, model_dir: Path, words: list[str]):
        from vosk import KaldiRecognizer, Model, SetLogLevel

        if not model_dir.is_dir():
            raise RuntimeError(f"Vosk model not found at {model_dir}. Run install.sh again or set WAKE_MODE=cloud.")
        SetLogLevel(-1)
        self.words = words
        # Limiting the vocabulary to the wake word keeps it fast and accurate.
        self.recognizer = KaldiRecognizer(Model(str(model_dir)), RATE,
                                          json.dumps(words + ["[unk]"], ensure_ascii=False))

    def heard(self, block: bytes) -> bool:
        if self.recognizer.AcceptWaveform(block):
            text = json.loads(self.recognizer.Result()).get("text", "")
        else:
            text = json.loads(self.recognizer.PartialResult()).get("partial", "")
        if any(word in text.split() for word in self.words):
            self.recognizer.Reset()
            return True
        return False

    def reset(self) -> None:
        self.recognizer.Reset()
