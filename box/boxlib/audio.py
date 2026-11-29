"""Microphone capture, silence detection, playback and the mouth movement curve."""
import io
import queue
import shutil
import subprocess
import tempfile
import time
import wave
from collections import deque
from pathlib import Path

import numpy as np

RATE = 16000
BLOCK_MS = 100
FRAME_MS = 40  # mouth animation step


def to_wav(pcm: bytes, rate: int = RATE) -> bytes:
    out = io.BytesIO()
    with wave.open(out, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(rate)
        wav.writeframes(pcm)
    return out.getvalue()


def rms(pcm: bytes) -> float:
    samples = np.frombuffer(pcm, dtype=np.int16).astype(np.float32)
    return float(np.sqrt(np.mean(samples ** 2))) if samples.size else 0.0


def envelope(wav_bytes: bytes) -> list[int]:
    """Loudness from 0 to 100 for every FRAME_MS of audio."""
    with wave.open(io.BytesIO(wav_bytes)) as wav:
        rate, channels, width = wav.getframerate(), wav.getnchannels(), wav.getsampwidth()
        raw = wav.readframes(wav.getnframes())
    if width != 2:
        return []
    samples = np.frombuffer(raw[: len(raw) // 2 * 2], dtype=np.int16).astype(np.float32)[::channels]
    step = max(1, int(rate * FRAME_MS / 1000))
    levels = np.array([np.sqrt(np.mean(samples[i:i + step] ** 2)) for i in range(0, len(samples), step)])
    if not levels.size:
        return []
    peak = np.percentile(levels, 95) or 1.0
    scaled = np.clip((levels / peak - 0.08) / 0.92, 0, 1) ** 0.7
    return [int(v * 100) for v in scaled]


class Mic:
    """Delivers 16 kHz mono blocks, resampling when the USB microphone only offers other rates."""

    def __init__(self, device: str = ""):
        import sounddevice as sd

        self.blocks: queue.Queue[bytes] = queue.Queue(maxsize=200)
        selected = self._find(sd, device)
        try:
            sd.check_input_settings(device=selected, samplerate=RATE, channels=1, dtype="int16")
            rate = RATE
        except Exception:
            rate = int(sd.query_devices(selected, "input")["default_samplerate"])
        self.rate = rate
        self.stream = sd.InputStream(device=selected, samplerate=rate, channels=1, dtype="int16",
                                     blocksize=int(rate * BLOCK_MS / 1000), callback=self._callback)
        self.stream.start()

    @staticmethod
    def _find(sd, device: str):
        if not device:
            return None
        if device.isdigit():
            return int(device)
        for index, info in enumerate(sd.query_devices()):
            if info["max_input_channels"] > 0 and device.lower() in info["name"].lower():
                return index
        raise RuntimeError(f"No microphone matching '{device}'. Run: ./run.sh --list-devices")

    def _callback(self, data, frames, time_info, status):
        samples = data[:, 0]
        if self.rate != RATE:
            target = int(round(len(samples) * RATE / self.rate))
            samples = np.interp(np.linspace(0, len(samples), target, endpoint=False),
                                np.arange(len(samples)), samples).astype(np.int16)
        try:
            self.blocks.put_nowait(samples.tobytes())
        except queue.Full:
            pass

    def read(self, timeout: float = 1.0) -> bytes | None:
        try:
            return self.blocks.get(timeout=timeout)
        except queue.Empty:
            return None

    def flush(self) -> None:
        while not self.blocks.empty():
            try:
                self.blocks.get_nowait()
            except queue.Empty:
                return


class Silence:
    """Tracks the background noise level, so speech is judged relative to the room."""

    def __init__(self, minimum: float = 220.0):
        self.minimum = minimum
        self.levels: deque[float] = deque(maxlen=100)

    def observe(self, block: bytes) -> None:
        self.levels.append(rms(block))

    @property
    def threshold(self) -> float:
        floor = float(np.percentile(self.levels, 30)) if self.levels else 0.0
        return max(self.minimum, floor * 2.2)


def record(mic: Mic, noise: Silence, pre_roll: list[bytes] | None = None, wait_seconds: float = 5.0,
           end_silence: float = 1.2, max_seconds: float = 14.0) -> bytes | None:
    """Records one sentence. None when nobody spoke."""
    blocks = list(pre_roll or [])
    threshold = noise.threshold
    spoke = bool(pre_roll)
    quiet = elapsed = 0.0
    while elapsed < max_seconds:
        block = mic.read()
        if block is None:
            break
        blocks.append(block)
        seconds = len(block) / 2 / RATE
        elapsed += seconds
        if rms(block) >= threshold:
            spoke, quiet = True, 0.0
        else:
            quiet += seconds
        if spoke and quiet >= end_silence:
            break
        if not spoke:
            blocks = blocks[-4:]  # keep a little lead-in
            if elapsed >= wait_seconds:
                return None
    return to_wav(b"".join(blocks)) if spoke else None


class Player:
    """Plays through the system default output, which is the Bluetooth speaker once selected."""

    def __init__(self, command: str = ""):
        self.command = command or next((c for c in ("pw-play", "paplay", "aplay") if shutil.which(c)), "")
        if not self.command:
            raise RuntimeError("No audio player found. Install pulseaudio-utils.")

    def play(self, wav_bytes: bytes) -> None:
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "speech.wav"
            path.write_bytes(wav_bytes)
            try:
                subprocess.run([self.command, str(path)], check=True, timeout=90,
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            except (subprocess.SubprocessError, OSError) as exc:
                print("playback failed:", exc)
                time.sleep(1)


def offline_voice(text: str, language: str = "en-IN") -> bytes | None:
    """A robotic fallback voice for when no cloud voice is available."""
    if not shutil.which("espeak-ng"):
        return None
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "say.wav"
        text = text.replace("₹", " rupees ")
        try:
            subprocess.run(["espeak-ng", "-v", language.split("-")[0], "-s", "150", "-w", str(path), "--", text],
                           check=True, timeout=30, stderr=subprocess.DEVNULL)
            return path.read_bytes()
        except (subprocess.SubprocessError, OSError):
            return None
