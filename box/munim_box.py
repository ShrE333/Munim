"""Munim soundbox: listens for "Munim", talks with the shopkeeper and announces what happens.

Live call audio is never played here; calls are only announced.
"""
import argparse
import base64
import os
import queue
import sys
import threading
import time
from collections import deque
from pathlib import Path

from dotenv import load_dotenv

from boxlib import audio
from boxlib.api import Backend
from boxlib.face import Face

ROOT = Path(__file__).resolve().parent
# After these replies Munim keeps listening, so a conversation needs the wake word only once.
FOLLOW_UP_AFTER = {"wake", "chat", "sales_today", "last_payment", "dues", "forecast", "restock", "queue_list",
                   "pending", "call_customer", "answer_request", "check_stock", "stock_plan", "set_mode"}
MAX_FOLLOW_UPS = 6


class Box:
    def __init__(self):
        load_dotenv(ROOT / ".env")
        url, key = os.getenv("BACKEND_URL", "").strip(), os.getenv("BOX_API_KEY", "").strip()
        if not url or not key:
            sys.exit("Set BACKEND_URL and BOX_API_KEY in box/.env")
        self.backend = Backend(url, key)
        self.mode = os.getenv("WAKE_MODE", "vosk").strip().lower()
        self.delay_ms = int(os.getenv("MOUTH_DELAY_MS", "200") or 200)
        self.follow_up = os.getenv("FOLLOW_UP", "true").strip().lower() != "false"
        self.face = Face(int(os.getenv("FACE_PORT", "8765") or 8765))
        self.player = audio.Player(os.getenv("PLAYER", "").strip())
        self.announcements: queue.Queue[dict] = queue.Queue(maxsize=50)
        self.noise = audio.Silence(float(os.getenv("MIN_SPEECH_LEVEL", "220") or 220))
        self.mic = audio.Mic(os.getenv("MIC_DEVICE", "").strip())
        self.speech_id = 0
        self.wake = None
        if self.mode == "vosk":
            try:
                from boxlib.wake import Wake

                words = [w.strip() for w in os.getenv("WAKE_WORDS", "मुनीम").split(",") if w.strip()]
                self.wake = Wake(ROOT / os.getenv("VOSK_MODEL_DIR", "models/vosk-wake"), words)
            except Exception as exc:  # the box must still work by tapping the screen
                print(f"Wake word unavailable ({exc}). Tap the screen or press Enter to talk.")
                self.mode = "keyboard"

    # ------------------------------------------------------------ background

    def poll_events(self) -> None:
        last = -1
        while True:
            try:
                found = self.backend.events(last)
                for event in found["events"]:
                    if event.get("speak") and not self.announcements.full():
                        self.announcements.put(event)
                last = found["last"]
            except Exception as exc:
                print("events:", exc)
                time.sleep(5)
            time.sleep(2.5)

    def poll_screen(self) -> None:
        while True:
            try:
                data = self.backend.screen()
                self.face.update(screen=data["screen"], stats=data["stats"], shop=data["shop"],
                                 shopType=data.get("shopType"), calling=data["calling"], online=True)
            except Exception as exc:
                print("screen:", exc)
                self.face.update(online=False)
                time.sleep(4)
            time.sleep(1.5)

    def watch_keyboard(self) -> None:
        for _ in sys.stdin:
            self.face.listen_requested.set()

    # ------------------------------------------------------------ talking

    def say(self, text: str, encoded: str | None, language: str = "en-IN", mood: str = "neutral") -> None:
        wav = base64.b64decode(encoded) if encoded else audio.offline_voice(text, language)
        if wav:
            self.speech_id += 1
            self.face.update(mode="speaking", mood=mood, reply=text, speech={
                "id": self.speech_id, "frames": audio.envelope(wav), "frameMs": audio.FRAME_MS,
                "delayMs": self.delay_ms})
            self.player.play(wav)
            time.sleep(self.delay_ms / 1000 + 0.15)  # let the Bluetooth speaker finish
        else:
            self.face.update(mode="idle", mood=mood, reply=text)
            time.sleep(3)
        self.mic.flush()  # never react to our own voice
        self.face.update(mode="idle", mood="neutral", speech=None)

    def converse(self, recording: bytes | None, require_wake: bool = False) -> None:
        """Sends one recording, speaks the answer and keeps the conversation going."""
        for _ in range(MAX_FOLLOW_UPS):
            if recording is None:
                break
            self.face.update(mode="thinking")
            try:
                result = self.backend.command(recording, require_wake)
            except Exception as exc:
                print("command:", exc)
                self.say("Sorry, I could not do that just now.", None, mood="sad")
                return
            if result.get("ignored"):
                break
            require_wake = False
            print(f"you: {result['heard']}\nmunim: {result['reply']}")
            self.face.update(heard=result["heard"])
            mood = "sad" if result["reply"].lower().startswith("i could not") else "neutral"
            self.say(result["reply"], result.get("audio"), result.get("language", "en-IN"), mood)
            if not (self.follow_up and result.get("action") in FOLLOW_UP_AFTER):
                break
            self.face.update(mode="listening")
            recording = audio.record(self.mic, self.noise, wait_seconds=5)
        self.face.update(mode="idle")
        if self.wake:
            self.wake.reset()

    def announce(self) -> None:
        event = self.announcements.get_nowait()
        happy = event["type"] in ("payment_received", "repayment", "khata_approved", "promise")
        self.face.update(heard="")
        self.say(event["speak"], event.get("audio"), event.get("language", "en-IN"),
                 "happy" if happy else "neutral")
        if event["type"] == "availability_request" and self.announcements.empty():
            # Munim asked a question, so listen for the answer without the wake word.
            self.face.update(mode="listening")
            self.converse(audio.record(self.mic, self.noise, wait_seconds=7))

    # ------------------------------------------------------------ main loop

    def run(self) -> None:
        for job in (self.poll_events, self.poll_screen, self.watch_keyboard):
            threading.Thread(target=job, daemon=True).start()
        print(f"Munim is ready ({self.mode} mode). Face: http://127.0.0.1:{self.face.server.server_port}")
        recent: deque[bytes] = deque(maxlen=15)  # 1.5 s, so "Munim, show..." in one breath is kept
        while True:
            if not self.announcements.empty():
                self.announce()
                recent.clear()
                continue
            if self.face.listen_requested.is_set():
                self.face.listen_requested.clear()
                self.mic.flush()
                self.face.update(mode="listening", heard="", reply="")
                self.converse(audio.record(self.mic, self.noise, wait_seconds=6))
                recent.clear()
                continue
            block = self.mic.read()
            if block is None:
                continue
            recent.append(block)
            if self.mode == "vosk" and self.wake.heard(block):
                self.face.update(mode="listening", heard="", reply="")
                self.converse(audio.record(self.mic, self.noise, pre_roll=list(recent), end_silence=1.3))
                recent.clear()
            elif self.mode == "cloud" and audio.rms(block) >= self.noise.threshold:
                # Every sentence goes to the server, which acts only if it starts with "Munim".
                self.converse(audio.record(self.mic, self.noise, pre_roll=list(recent)[-4:]), require_wake=True)
                recent.clear()
            else:
                self.noise.observe(block)


def test_audio() -> None:
    load_dotenv(ROOT / ".env")
    player = audio.Player(os.getenv("PLAYER", "").strip())
    mic = audio.Mic(os.getenv("MIC_DEVICE", "").strip())
    voice = audio.offline_voice("Say something after this sentence.")
    if voice:
        player.play(voice)
    mic.flush()
    print("Recording... speak now.")
    recording = audio.record(mic, audio.Silence(), wait_seconds=6)
    if not recording:
        sys.exit("No speech detected. Check the microphone with --list-devices.")
    print("Playing it back.")
    player.play(recording)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list-devices", action="store_true", help="show microphones and speakers")
    parser.add_argument("--test-audio", action="store_true", help="record and play back")
    parser.add_argument("--say", metavar="TEXT", help="send a typed command to the backend and print the reply")
    args = parser.parse_args()
    if args.list_devices:
        import sounddevice

        print(sounddevice.query_devices())
    elif args.test_audio:
        test_audio()
    elif args.say:
        load_dotenv(ROOT / ".env")
        backend = Backend(os.getenv("BACKEND_URL", ""), os.getenv("BOX_API_KEY", ""))
        print(backend.command_text(args.say)["reply"])
    else:
        try:
            Box().run()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
