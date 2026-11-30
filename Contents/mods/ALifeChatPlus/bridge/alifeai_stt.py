#!/usr/bin/env python3
"""A-Life NPC Overhaul - speech to text for Linux (started by alifeai_helper.py; Windows uses alifeai_whisper.ps1).
Hold the talk key IN GAME (the game writes Zomboid/Lua/alifetalk_ptt.txt "down <ms>" / "up <ms>"), speak, let go:
  --mode whisper  records the default microphone (pw-record, parecord or arecord) and transcribes it on the CPU with
                  faster-whisper (installed by the AI tab into the data folder's stt venv; this script then runs on it)
  --mode player2  the Player2 app records and transcribes (POST /v1/stt/start, /v1/stt/stop -> {"text": ...})
What you said goes to Zomboid/Lua/alifeai_say.txt (seq + text): the game says it to the nearest NPC, like typing.
Heartbeat: alifeai_voice_alive.txt every 2 s.
  --fetch         (install job) download + load the speech model once, print "OK <model>"."""
import argparse
import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import time

sys.dont_write_bytecode = True  # no __pycache__ in the mod folder (it would ship with the next upload)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import alifeai_common as C  # noqa: E402

PROMPT = "Rough survivors talking during a zombie outbreak. They swear a lot: ass, shit, damn, hell, fuck."
MAX_HOLD_S = 60  # a "down" older than this with no "up" (game closed mid-press) counts as let go


def log(*a):
    print(time.strftime("[%H:%M:%S]"), *a, flush=True)


def language(lua):
    try:
        with open(os.path.join(lua, "alifeai_language.txt"), encoding="utf-8-sig") as f:
            v = f.readline().strip().lower()
        return v if re.match(r"^[a-z]{2}$", v) else "en"
    except OSError:
        return "en"


def model_name(lua):
    """small.en (accurate on a CPU); setting stt_model=base.en/small.en/medium.en; non-English: the multilingual one."""
    m = C.setting("stt_model", "small.en", lua) or "small.en"
    if not re.match(r"^(tiny|base|small|medium)(\.en)?$|^large-v3(-turbo)?$|^distil-[a-z0-9.\-]+$", m):
        m = "small.en"
    if language(lua) != "en":
        m = re.sub(r"\.en$", "", m)
    return m


def clean_text(t, held_ms):
    """Same clean-up as alifeai_whisper.ps1: no [noise] / (asides), printable only, Whisper's stock silence guesses."""
    t = re.sub(r"\[[^\]]*\]", "", t or "")
    t = re.sub(r"\([^)]*\)", "", t)
    t = "".join(ch for ch in t if ch.isprintable())
    t = re.sub(r"\s+", " ", t).strip()
    if held_ms < 1500 and re.match(r"(?i)^\s*(thank you( very much)?|thanks( for watching)?|you|bye|okay|so)[.!\s]*$", t):
        return ""
    return t


class PttFile:
    """The game's talk key: alifetalk_ptt.txt ('down <ms>' / 'up <ms>')."""

    def __init__(self, lua):
        self.path = os.path.join(lua, "alifetalk_ptt.txt")
        self.stamp = None
        self.state, self.at = "up", 0

    def poll(self):
        try:
            st = os.path.getmtime(self.path)
        except OSError:
            return self.state
        if st != self.stamp:
            self.stamp = st
            try:
                with open(self.path, encoding="utf-8") as f:
                    m = re.match(r"^\s*(down|up)\s+(\d+)", f.readline())
                if m:
                    self.state, self.at = m.group(1), int(m.group(2))
            except OSError:
                pass
        if self.state == "down" and abs(C.now_ms() - self.at) > MAX_HOLD_S * 1000:
            self.state = "up"
        return self.state


class Recorder:
    """The default microphone, 16 kHz mono 16-bit WAV, through whatever the desktop has."""
    CMDS = (["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16"],
            ["parecord", "--rate=16000", "--channels=1", "--format=s16le", "--file-format=wav"],
            ["arecord", "-q", "-f", "S16_LE", "-r", "16000", "-c", "1", "-t", "wav"])

    def __init__(self):
        self.cmd = next((c for c in self.CMDS if shutil.which(c[0])), None)
        self.p = None

    def start(self, path):
        try:
            os.remove(path)
        except OSError:
            pass
        self.p = subprocess.Popen(self.cmd + [path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def stop(self):
        if self.p is None:
            return
        try:
            self.p.send_signal(signal.SIGINT)  # all three finish the file on Ctrl+C
            self.p.wait(3)
        except Exception:  # noqa
            try:
                self.p.kill()
            except OSError:
                pass
        self.p = None


def fix_wav(path):
    """A recorder stopped by a signal can leave the RIFF/data sizes at 0: rewrite them from the real file size.
    Returns seconds of audio (0 when there's nothing usable)."""
    try:
        with open(path, "r+b") as f:
            b = f.read()
            if len(b) < 44 or b[:4] != b"RIFF" or b[8:12] != b"WAVE":
                return 0
            i, rate, ch, bits = 12, 16000, 1, 16
            while i + 8 <= len(b):
                cid, ln = b[i:i + 4], struct.unpack("<I", b[i + 4:i + 8])[0]
                if cid == b"fmt ":
                    ch, rate = struct.unpack("<HI", b[i + 10:i + 16])
                    bits = struct.unpack("<H", b[i + 22:i + 24])[0]
                if cid == b"data":
                    real = len(b) - (i + 8)
                    if ln == 0 or ln > real or ln == 0xFFFFFFFF:
                        f.seek(i + 4)
                        f.write(struct.pack("<I", real))
                        f.seek(4)
                        f.write(struct.pack("<I", len(b) - 8))
                        ln = real
                    return ln / float(max(1, rate * ch * bits // 8))
                i += 8 + ln + (ln & 1)
    except OSError:
        pass
    return 0


class Whisper:
    def __init__(self, a):
        from faster_whisper import WhisperModel
        self.lang = language(a.lua)
        self.name = model_name(a.lua)
        threads = max(1, min(8, (os.cpu_count() or 4) // 2))
        self.m = WhisperModel(self.name, device="cpu", compute_type="int8", cpu_threads=threads,
                              download_root=os.path.join(a.stt_dir, "models"))
        log("speech model %s loaded (CPU, %d threads)" % (self.name, threads))

    def text(self, wav):
        segs, _ = self.m.transcribe(wav, language=self.lang, initial_prompt=PROMPT, temperature=0, beam_size=1,
                                    vad_filter=False, condition_on_previous_text=False)
        return " ".join(s.text for s in segs)


def p2_post(path, body=None):
    return C.http_json(C.p2_base() + path, body if body is not None else {}, timeout=40,
                       headers={"player2-game-key": C.P2_GAME_KEY})


def main(argv=None):
    p = argparse.ArgumentParser()
    p.add_argument("--mode", default="whisper", choices=("whisper", "player2"))
    p.add_argument("--lua", default=C.lua_dir())
    p.add_argument("--stt-dir", default=os.path.join(C.data_dir(), "stt"))
    p.add_argument("--fetch", action="store_true")
    a = p.parse_args(argv)
    if a.fetch:
        w = Whisper(a)
        print("OK " + w.name, flush=True)
        return 0
    say = os.path.join(a.lua, "alifeai_say.txt")
    alive = os.path.join(a.lua, "alifeai_voice_alive.txt")
    wav = os.path.join(a.stt_dir, "ptt.wav")
    os.makedirs(a.stt_dir, exist_ok=True)
    eng, rec = None, None
    if a.mode == "whisper":
        rec = Recorder()
        if rec.cmd is None:
            log("no recorder found: install pipewire (pw-record), pulseaudio-utils (parecord) or alsa-utils (arecord)")
            return 1
        eng = Whisper(a)
        log("recording with " + rec.cmd[0])
    else:
        if not C.p2_health():
            log("the Player2 app isn't running (127.0.0.1:4315). Open it, then the helper restarts this.")
            return 1
        log("speech to text: the Player2 app")
    ptt = PttFile(a.lua)
    seq = C.now_ms() % 1000000
    beat = 0
    log("Hold the talk key in game, speak, let go.")
    while True:
        t = C.now_ms()
        if t - beat > 2000:
            C.write_atomic(alive, "%d\n" % t)
            beat = t
        if ptt.poll() != "down":
            time.sleep(0.03)
            continue
        started = C.now_ms()
        try:
            if rec:
                rec.start(wav)
            else:
                p2_post("/v1/stt/start", {"timeout": 30})
        except Exception as e:  # noqa
            log("  could not start listening: %s" % e)
            while ptt.poll() == "down":
                time.sleep(0.05)
            continue
        while ptt.poll() == "down":
            time.sleep(0.025)
            if C.now_ms() - beat > 2000:
                beat = C.now_ms()
                C.write_atomic(alive, "%d\n" % beat)
        time.sleep(0.25)  # catch the last syllable
        held = C.now_ms() - started
        t0 = time.time()
        text = ""
        try:
            if rec:
                rec.stop()
                if held < 1000:  # a tap or bump: ignore it completely
                    continue
                if fix_wav(wav) < 0.3:
                    log("  (nothing recorded: check the default microphone)")
                    continue
                text = eng.text(wav)
            else:
                j = p2_post("/v1/stt/stop")
                if held < 1000:
                    continue
                text = str((j or {}).get("text") or "")
        except Exception as e:  # noqa
            log("  (speech to text failed: %s)" % e)
            continue
        text = clean_text(text, held)
        if len(text) < 2:
            log("  (didn't catch that)")
            continue
        seq += 1
        C.write_atomic(say, "seq=%d\ntext=%s\n" % (seq, text))
        log("[%d ms] you: %s" % ((time.time() - t0) * 1000, text))


if __name__ == "__main__":
    sys.exit(main())
