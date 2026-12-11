#!/usr/bin/env python3
"""A-Life NPC Overhaul - the AI helper for LINUX (Windows runs alifeai_watcher.ps1 instead; same job, same files).
Waits for Project Zomboid; starts Ollama (unless a cloud AI or the Player2 app is set up), the AI bridge
(alifeai_bridge.py), the chat bridge (alifetalk_bridge.py) and speech-to-text (alifeai_stt.py); stops them when the
game closes. Answers the game's AI tab through Zomboid/Lua files:
  alifeai_status.txt        helper -> game every 5 s
  alifeai_cmd.txt           game -> helper: ONE fixed action (the same list as the Windows helper + stt_install)
  alifeai_setup_status.txt  helper -> game: the running/last job
Run once:   python3 alifeai_helper.py --setup     (what "Set up on Linux.txt" does: autostart + start now)
Standard library only. Never runs a shell line built from game input: model names are checked and only go into
Ollama's web API as JSON."""
import argparse
import os
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import threading
import time
import urllib.request

sys.dont_write_bytecode = True  # no __pycache__ in the mod folder (it would ship with the next upload)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import alifeai_common as C  # noqa: E402

HELPER_VER = "1.0.0-linux"
HERE = C.HERE
LUA = C.lua_dir()
DATA = C.data_dir()
OLLAMA = "http://127.0.0.1:11434"
ACTIONS = ("pull", "delete", "pick", "warm", "test", "restart", "doctor", "get_ollama", "autostart", "power",
           "voice_install", "voice_remove", "voice_sample", "voice_install_hd", "voice_remove_hd", "voice_sample_hd",
           "stt_install", "stt_remove")
JOBS = ("pull", "warm", "test", "get_ollama", "voice_install", "voice_sample", "voice_install_hd", "voice_sample_hd",
        "stt_install")
VOICE_DIR = os.path.join(DATA, "voice")
HD_DIR = os.path.join(DATA, "voice_hd")
STT_DIR = os.path.join(DATA, "stt")
OLLAMA_DIR = os.path.join(DATA, "ollama")
AUTOSTART = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"),
                         "autostart", "alife-npc-overhaul-helper.desktop")
# 42.23+: game files can move to mod_storage while we run (see run()); our own log stays in Zomboid/Lua
HELPER_LOG = os.path.join(C.legacy_lua_dir(), "alifeai_helper_log.txt")
USER_FILES = ("alifeai_cloud.txt", "alifeai_cloud_usage.txt", "alifeai_prompts.txt", "alifeai_setup.txt",
              "alifeai_report.txt", "alifeai_off.flag")


def copy_user_files(src, dst):
    """Your own files follow to the new folder once: copies, never moves (going back to 42.21 still works)."""
    import shutil
    for n in USER_FILES:
        s, d = os.path.join(src, n), os.path.join(dst, n)
        if os.path.isfile(s) and not os.path.exists(d):
            try:
                shutil.copy2(s, d)
            except OSError:
                pass
    s, d = os.path.join(src, "alifetalk_mem"), os.path.join(dst, "alifetalk_mem")
    if os.path.isdir(s) and not os.path.exists(d):
        try:
            shutil.copytree(s, d)
        except OSError:
            pass


def hlog(m):
    try:
        if os.path.exists(HELPER_LOG) and os.path.getsize(HELPER_LOG) > 200000:
            os.remove(HELPER_LOG)
        with open(HELPER_LOG, "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + m + "\n")
    except OSError:
        pass


def setting(key, default=None):
    return C.setting(key, default, LUA)


def venv_py(d):
    return os.path.join(d, "venv", "Scripts" if C.IS_WIN else "bin", "python.exe" if C.IS_WIN else "python")


# ===== processes ====================================================================================================
def our_cmdline(c):
    return re.search(r"alifeai_|alifetalk_", c) is not None


def proc_lines():
    """(pid, cmdline) of every process (Linux /proc)."""
    out = []
    try:
        for d in os.listdir("/proc"):
            if not d.isdigit():
                continue
            try:
                with open("/proc/%s/cmdline" % d, "rb") as f:
                    c = f.read().replace(b"\0", b" ").decode("utf-8", "replace").strip()
                if c:
                    out.append((int(d), c))
            except OSError:
                pass
    except OSError:
        pass
    return out


def game_running():
    """Project Zomboid: the ProjectZomboid64 launcher or its Java (projectzomboid.jar / zombie.* main class).
    Our own processes are skipped (their arguments hold the Zomboid folder). Unverified on every distro / Proton."""
    for pid, c in proc_lines():
        if pid == os.getpid() or our_cmdline(c):
            continue
        low = c.lower()
        if re.search(r"projectzomboid(64|32)?\b|projectzomboid\.jar|zombie\.gamestates", low):
            return True
    return False


def stop_old_helpers():
    n = 0
    for pid, c in proc_lines():
        if pid != os.getpid() and re.search(r"alifeai_helper\.py|alifeai_bridge\.py|alifeai_stt\.py|alifetalk_bridge\.py", c) \
                and not re.search(r"--(setup|restart|stop|on)\b", c):
            try:
                os.kill(pid, signal.SIGTERM)
                n += 1
                hlog("stopped old process %d: %s" % (pid, c[:200]))
            except OSError:
                pass
    return n


class Proc:
    """One child process with its log file (stdout -> log, stderr -> log.err)."""

    def __init__(self, name, log):
        self.name, self.log, self.p, self.fails, self.sig = name, log, None, 0, None

    def alive(self):
        return self.p is not None and self.p.poll() is None

    def start(self, argv, env=None, nice=False):
        try:
            out = open(self.log, "w", encoding="utf-8")
            err = open(self.log + ".err", "w", encoding="utf-8")
            pre = None
            if nice:
                pre = lambda: os.nice(5)  # noqa: E731  (the game always goes first)
            self.p = subprocess.Popen(argv, stdout=out, stderr=err, stdin=subprocess.DEVNULL, cwd=HERE, env=env,
                                      preexec_fn=pre, start_new_session=True)
            return True
        except Exception as e:  # noqa
            self.p = None
            self.fails += 1
            hlog("could not start %s: %s" % (self.name, e))
            return False

    def stop(self):
        if self.alive():
            try:
                os.killpg(self.p.pid, signal.SIGTERM)
            except OSError:
                try:
                    self.p.terminate()
                except OSError:
                    pass
            try:
                self.p.wait(5)
            except Exception:  # noqa
                try:
                    os.killpg(self.p.pid, signal.SIGKILL)
                except OSError:
                    pass
        self.p = None

    def last_line(self, err=False):
        try:
            with open(self.log + (".err" if err else ""), encoding="utf-8", errors="replace") as f:
                return " ".join(l.strip() for l in f.readlines()[-3:])[:300]
        except OSError:
            return ""


# ===== small file helpers ============================================================================================
def ai_off():
    return any(os.path.exists(os.path.join(d, "alifeai_off.flag")) for d in (LUA, C.legacy_lua_dir()))


def set_power(on):
    f = os.path.join(LUA, "alifeai_off.flag")
    if on:
        for g in (f, os.path.join(C.legacy_lua_dir(), "alifeai_off.flag")):
            if os.path.exists(g):
                os.remove(g)
    else:
        C.write_atomic(f, "AI is off. Delete this file (or press Turn the AI on in the game's AI tab) to turn it on.")


def job_status(jid, act, state, pct, msg, arg="", extra=None):
    t = "id=%s\naction=%s\narg=%s\nstate=%s\nprogress=%d\nmsg=%s\nt=%d\n" % (
        jid, act, arg, state, pct, re.sub(r"[\r\n]", " ", str(msg)), C.now_ms())
    for k, v in (extra or {}).items():
        t += "%s=%s\n" % (k, re.sub(r"[\r\n]", " ", str(v)))
    C.write_atomic(os.path.join(LUA, "alifeai_setup_status.txt"), t)


def tail(path, n):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return [l.rstrip("\n") for l in f.readlines()[-n:]]
    except OSError:
        return ["(no file)"]


# ===== Ollama =======================================================================================================
def ollama_bin():
    own = os.path.join(OLLAMA_DIR, "bin", "ollama")
    if os.path.isfile(own):
        return own
    return shutil.which("ollama")


def ollama_tags():
    try:
        return C.http_json(OLLAMA + "/api/tags", timeout=2)
    except Exception:  # noqa
        return None


def write_models(tags):
    if not tags:
        return
    lines = ["%s|%d" % (m.get("name"), int(m.get("size") or 0)) for m in tags.get("models") or []]
    C.write_atomic(os.path.join(LUA, "alifeai_models.txt"), "\n".join(lines) + "\n")


def ollama_env():
    env = dict(os.environ)
    # the same low-memory settings Setup.cmd makes on Windows (only for an Ollama WE start)
    for k, v in (("OLLAMA_MAX_LOADED_MODELS", "1"), ("OLLAMA_NUM_PARALLEL", "1"), ("OLLAMA_FLASH_ATTENTION", "1"),
                 ("OLLAMA_KV_CACHE_TYPE", "q8_0")):
        env.setdefault(k, v)
    return env


def fallback_model(m):
    kv = C.read_kv(os.path.join(LUA, "alifeai_model_fallback.txt"))
    # audit H9: the file is in the game's Lua folder (any mod can write it); only a plain model name is used
    if kv and kv.get("from") == m and kv.get("to") and C.valid_model(kv.get("to")):
        return kv
    return None


# ===== autostart (XDG: ~/.config/autostart) =========================================================================
def autostart_on():
    return os.path.exists(AUTOSTART)


def set_autostart(on):
    if not on:
        if os.path.exists(AUTOSTART):
            os.remove(AUTOSTART)
        return
    os.makedirs(os.path.dirname(AUTOSTART), exist_ok=True)
    os.makedirs(DATA, exist_ok=True)
    # self-cleaning: unsubscribed (helper gone) -> the launcher deletes the autostart entry instead of erroring
    launcher = os.path.join(DATA, "start-helper.sh")
    me = os.path.abspath(__file__)
    py = sys.executable or "python3"
    q = lambda s: "'" + s.replace("'", "'\\''") + "'"  # noqa: E731
    with open(launcher, "w", encoding="utf-8", newline="\n") as f:
        f.write("#!/bin/sh\n# A-Life NPC Overhaul AI helper (made by its setup; delete to stop it starting)\n"
                "if [ -f %s ]; then exec %s %s; else rm -f %s %s; fi\n" % (q(me), q(py), q(me), q(AUTOSTART), q(launcher)))
    os.chmod(launcher, 0o755)
    with open(AUTOSTART, "w", encoding="utf-8", newline="\n") as f:
        f.write("[Desktop Entry]\nType=Application\nName=A-Life NPC Overhaul AI helper\n"
                "Comment=Starts the AI for Project Zomboid when the game opens\n"
                'Exec=sh "%s"\nTerminal=false\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n' % launcher.replace('"', ''))


# ===== install jobs (one at a time, on a thread) ===================================================================
class Job(threading.Thread):
    def __init__(self, jid, act, arg):
        super().__init__(daemon=True)
        self.jid, self.act, self.arg = jid, act, arg
        self.cancel = False

    def say(self, state, pct, msg, extra=None):
        job_status(self.jid, self.act, state, pct, msg, self.arg, extra)

    def run(self):
        try:
            getattr(self, "do_" + self.act)()
        except Exception as e:  # noqa
            self.say("failed", 0, "%s failed: %s" % (self.act, e))
            hlog("job %s failed: %s" % (self.act, e))

    # -- Ollama ------------------------------------------------------------------------------------------------------
    def do_pull(self):
        import json
        self.say("running", 0, "connecting")
        req = urllib.request.Request(OLLAMA + "/api/pull", data=json.dumps({"model": self.arg, "name": self.arg,
                                     "stream": True}).encode(), headers={"Content-Type": "application/json"})
        last, pct = 0, 0
        with urllib.request.urlopen(req, timeout=3600) as r:
            for raw in r:
                try:
                    j = json.loads(raw.decode("utf-8", "replace"))
                except ValueError:
                    continue
                if j.get("error"):
                    self.say("failed", pct, j["error"])
                    return
                extra = {}
                if j.get("total") and j.get("completed"):
                    pct = int(100 * j["completed"] / j["total"])
                    extra = {"done_mb": j["completed"] // 1048576, "total_mb": j["total"] // 1048576}
                if C.now_ms() - last > 700:
                    last = C.now_ms()
                    self.say("running", pct, j.get("status") or "", extra)
        self.say("done", 100, "downloaded " + self.arg)

    def do_warm(self):
        self.do_test(warm=True)

    def do_test(self, warm=False):
        ctx = int(setting("num_ctx", 4096) or 4096)
        wait = int(setting("warmup", 180) or 180)
        prompt = "" if warm else ("You are a tired survivor in a zombie apocalypse in Kentucky. A stranger walks up. "
                                  "Greet them in one short sentence, in character.")
        self.say("running", 10, "loading " + self.arg)
        t0 = time.time()
        try:
            r = C.http_json(OLLAMA + "/api/generate", {"model": self.arg, "prompt": prompt, "stream": False,
                            "keep_alive": "60m", "options": {"num_ctx": ctx, "num_predict": 40}}, timeout=wait + 60)
        except Exception as e:  # noqa
            self.say("failed", 0, "no answer: %s" % e)
            return
        ms = int((time.time() - t0) * 1000)
        if r.get("error"):
            self.say("failed", 0, r["error"])
            return
        extra = {"model": self.arg, "ms": ms, "load_ms": int(float(r.get("load_duration") or 0) / 1e6)}
        if float(r.get("eval_duration") or 0) > 0:
            extra["tps"] = round(float(r.get("eval_count") or 0) / (float(r["eval_duration"]) / 1e9), 1)
        extra["reply"] = str(r.get("response") or "").strip()[:180]
        try:
            for e in C.http_json(OLLAMA + "/api/ps", timeout=5).get("models") or []:
                if self.arg in (e.get("name"), e.get("model"), (e.get("name") or "").replace(":latest", "")) and e.get("size"):
                    extra["gpu"] = int(100 * float(e.get("size_vram") or 0) / float(e["size"]))
                    break
        except Exception:  # noqa
            pass
        self.say("done", 100, "answered in %.1f s" % (ms / 1000), extra)

    def do_get_ollama(self):
        """No sudo: Ollama's own Linux tarball, unpacked into our data folder (bin/ollama + lib/ollama), run as
        'ollama serve' by the helper. The address and the archive kinds (.tgz, newer .tar.zst) are unverified."""
        if ollama_bin():
            self.say("done", 100, "Ollama is already installed")
            return
        import platform
        arch = {"x86_64": "amd64", "amd64": "amd64", "aarch64": "arm64", "arm64": "arm64"}.get(platform.machine().lower())
        if not arch:
            self.say("failed", 0, "no Ollama build for this CPU (%s). See ollama.com/download/linux" % platform.machine())
            return
        os.makedirs(OLLAMA_DIR, exist_ok=True)
        err = ""
        for ext in ("tgz", "tar.zst"):
            url = "https://ollama.com/download/ollama-linux-%s.%s" % (arch, ext)
            dst = os.path.join(OLLAMA_DIR, "ollama." + ext)
            try:
                self.fetch(url, dst, 5, 85, "downloading Ollama (about 1.5 GB)")
            except Exception as e:  # noqa
                err = str(e)
                continue
            self.say("running", 88, "unpacking Ollama")
            try:
                if ext == "tgz":
                    with tarfile.open(dst, "r:gz") as tf:
                        safe_extract(tf, OLLAMA_DIR)
                elif shutil.which("tar") and subprocess.run(["tar", "--zstd", "-xf", dst, "-C", OLLAMA_DIR],
                                                            capture_output=True).returncode == 0:
                    pass
                else:
                    raise RuntimeError("can't unpack .tar.zst (needs tar with zstd)")
            except Exception as e:  # noqa
                err = str(e)
                continue
            finally:
                try:
                    os.remove(dst)
                except OSError:
                    pass
            b = os.path.join(OLLAMA_DIR, "bin", "ollama")
            if os.path.isfile(b):
                os.chmod(b, 0o755)
                self.say("done", 100, "Ollama installed (in your own folder, no password needed)")
                return
            err = "unpacked, but bin/ollama isn't there"
        self.say("failed", 0, "could not install Ollama (%s). Or install it yourself: ollama.com/download/linux" % err)

    def fetch(self, url, dst, p0, p1, msg, size=None, sha=None):
        """Download with resume (Range) and progress; optional size + sha256 check. Raises on failure."""
        import hashlib
        part = dst + ".part"
        for attempt in range(3):
            have = os.path.getsize(part) if os.path.exists(part) else 0
            req = urllib.request.Request(url, headers={"User-Agent": "ALifeNPCOverhaul-helper"})
            if have:
                req.add_header("Range", "bytes=%d-" % have)
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    if have and r.status != 206:
                        have = 0
                    total = have + int(r.headers.get("Content-Length") or 0)
                    last = 0
                    with open(part, "ab" if have else "wb") as f:
                        done = have
                        while True:
                            b = r.read(262144)
                            if not b:
                                break
                            f.write(b)
                            done += len(b)
                            if C.now_ms() - last > 700:
                                last = C.now_ms()
                                pct = p0 + int((p1 - p0) * done / max(1, total or size or done))
                                self.say("running", pct, msg, {"done_mb": done // 1048576, "total_mb": (total or size or 0) // 1048576})
            except Exception as e:  # noqa
                if attempt == 2:
                    raise
                hlog("download retry %s: %s" % (url, e))
                time.sleep(2)
                continue
            if size and os.path.getsize(part) != size:
                os.remove(part)
                raise RuntimeError("the download was damaged (size)")
            if sha:
                h = hashlib.sha256()
                with open(part, "rb") as f:
                    for b in iter(lambda: f.read(1048576), b""):
                        h.update(b)
                if h.hexdigest() != sha:
                    os.remove(part)
                    raise RuntimeError("the download was damaged (checksum)")
            os.replace(part, dst)
            return
        raise RuntimeError("download failed")

    # -- a private Python (venv) -------------------------------------------------------------------------------------
    def make_venv(self, d, pct):
        py = venv_py(d)
        if os.path.isfile(py):
            return py
        self.say("running", pct, "making a private Python")
        os.makedirs(d, exist_ok=True)
        v = os.path.join(d, "venv")
        r = subprocess.run([sys.executable, "-I", "-m", "venv", v], capture_output=True, text=True)
        if r.returncode != 0 or not os.path.isfile(py):
            # Debian/Ubuntu ship Python without ensurepip (python3-venv): make it without pip, then fetch pip itself
            shutil.rmtree(v, ignore_errors=True)
            r = subprocess.run([sys.executable, "-I", "-m", "venv", "--without-pip", v], capture_output=True, text=True)
            if r.returncode != 0 or not os.path.isfile(py):
                raise RuntimeError("could not make a private Python: " + (r.stderr or "").strip()[-160:])
            gp = os.path.join(d, "get-pip.py")
            self.fetch("https://bootstrap.pypa.io/get-pip.py", gp, pct, pct + 1, "getting pip")
            r = subprocess.run([py, "-I", gp, "--disable-pip-version-check", "--no-warn-script-location", "-q"],
                               capture_output=True, text=True)
            if r.returncode != 0:
                raise RuntimeError("could not install pip: " + (r.stderr or "").strip()[-160:])
        return py

    def pip(self, py, pkgs, pct, msg, extra=None):
        self.say("running", pct, msg)
        r = subprocess.run([py, "-I", "-m", "pip", "install", "--disable-pip-version-check", "--no-input", "-q",
                            "--progress-bar", "off"] + (extra or []) + pkgs, capture_output=True, text=True)
        if r.returncode != 0:
            last = [l for l in (r.stderr or r.stdout or "").strip().split("\n") if l.strip()]
            raise RuntimeError((last[-1] if last else "pip failed")[-200:])

    def check(self, py, code, want):
        r = subprocess.run([py, "-I", "-c", code], capture_output=True, text=True)
        out = (r.stdout or "") + (r.stderr or "")
        return re.search(r"(?m)^" + re.escape(want) + r"\s*$", out) is not None, out.strip().split("\n")[-1:][0][-200:] if out.strip() else ""

    # -- NPC voices (Piper): same files, pin and checksums as alifeai_job.ps1 ---------------------------------------
    VOICE_FILES = (("en_US-libritts_r-medium.onnx.json", 20123, "b471dc60d2d8335e819c393d196d6fbf792817f40051257b269878505bc9afb3"),
                   ("en_US-libritts_r-medium.onnx", 78580914, "10bb85e071d616fcf4071f369f1799d0491492ab3c5d552ec19fb548fac13195"))
    VOICE_URL = "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/libritts_r/medium/"
    PIPER_PIN = "piper-tts==1.8.0"

    def do_voice_install(self):
        py = self.make_venv(VOICE_DIR, 2)
        self.pip(py, [self.PIPER_PIN], 8, "installing the voice engine (Piper)")
        ok, last = self.check(py, "import piper, onnxruntime, numpy; print('ok')", "ok")
        if not ok:
            raise RuntimeError("Piper installed but won't load: " + last)
        for i, (name, size, sha) in enumerate(self.VOICE_FILES):
            dst = os.path.join(VOICE_DIR, name)
            if os.path.exists(dst) and os.path.getsize(dst) == size:
                continue
            self.fetch(self.VOICE_URL + name, dst, 40 + i, 41 + i * 57, "downloading voices", size, sha)
        C.write_atomic(os.path.join(VOICE_DIR, "ready.txt"), "piper=%s\nmodel=libritts_r\nt=%d\n" % (self.PIPER_PIN, C.now_ms()))
        self.say("done", 100, "NPC voices installed")

    def do_voice_sample(self):
        py = venv_py(VOICE_DIR)
        if not os.path.isfile(py):
            self.say("failed", 0, "NPC voices aren't installed yet")
            return
        vol = setting("voice_volume", "80")
        vol = vol if re.match(r"^\d{1,3}$", vol or "") else "80"
        self.say("running", 50, "playing a sample")
        r = subprocess.run([py, "-I", os.path.join(HERE, "alifetalk_voice_sample.py"), VOICE_DIR, vol],
                           capture_output=True, text=True, timeout=120)
        if "OK" in (r.stdout or ""):
            self.say("done", 100, "sample played")
        else:
            self.say("failed", 0, "no sample: " + ((r.stdout or "") + (r.stderr or "")).strip().split("\n")[-1][-160:])

    # -- HD voices (Chatterbox, NVIDIA): same pins as alifeai_job.ps1; Linux wheels of PyTorch cu128 ---------------
    TORCH_PIN = ["torch==2.11.0", "torchaudio==2.11.0"]
    TORCH_INDEX = "https://download.pytorch.org/whl/cu128"
    HD_NODEPS = ["chatterbox-tts==0.1.7", "s3tokenizer==0.3.0"]
    HD_DEPS = ["librosa==0.11.0", "transformers==5.2.0", "diffusers==0.29.0", "resemble-perth>=1.0.0", "conformer==0.3.2",
               "safetensors==0.5.3", "pyloudnorm", "omegaconf", "onnx", "tqdm", "einops", "huggingface_hub", "scipy",
               "soundfile", "sounddevice"]

    def do_voice_install_hd(self):
        self.say("running", 1, "checking the graphics card")
        smi = shutil.which("nvidia-smi")
        q = ""
        if smi:
            r = subprocess.run([smi, "--query-gpu=name,memory.total,compute_cap", "--format=csv,noheader,nounits"],
                               capture_output=True, text=True)
            q = (r.stdout or "").strip().split("\n")[0]
        if not q:
            self.say("failed", 0, "HD voices need an NVIDIA graphics card with its driver (none found). Standard voices work on any PC.")
            return
        g = [x.strip() for x in q.split(",")]
        name, vram, cc = g[0], int(float(g[1])), float(g[2])
        if cc < 7.5:
            self.say("failed", 0, "HD voices need an RTX 20 series card or newer (found %s). Standard voices work fine." % name)
            return
        if vram < 5800:
            self.say("failed", 0, "HD voices need 6 GB of video memory (%s has %.1f GB). Standard voices work fine." % (name, vram / 1024))
            return
        os.makedirs(HD_DIR, exist_ok=True)
        if shutil.disk_usage(HD_DIR).free < 11 * 1024 ** 3:
            self.say("failed", 0, "HD voices need about 10 GB of free disk space in %s." % DATA)
            return
        warn = " (6 GB card: use a small AI model, 3-4B)" if vram < 7800 else ""
        C.write_atomic(os.path.join(HD_DIR, "gpu.txt"), "name=%s\nvram_mb=%d\ncc=%s\n" % (name, vram, cc))
        py = self.make_venv(HD_DIR, 2)
        tq = "import torch; print('TORCH=' + ('gpu' if torch.version.cuda else 'cpu'))"
        ok, _ = self.check(py, tq, "TORCH=gpu")
        if not ok:
            try:
                self.pip(py, self.TORCH_PIN, 3, "downloading PyTorch for your %s (about 3 GB)%s" % (name, warn),
                         ["--no-cache-dir", "--index-url", self.TORCH_INDEX])
            except RuntimeError:
                self.pip(py, ["torch", "torchaudio"], 3, "downloading PyTorch (about 3 GB)",
                         ["--no-cache-dir", "--index-url", self.TORCH_INDEX])
            ok, _ = self.check(py, tq, "TORCH=gpu")
            if not ok:
                self.say("failed", 0, "PyTorch installed without graphics card support. Press Retry.")
                return
        r = subprocess.run([py, "-I", "-c", "import torch, torchaudio; print('torch==' + torch.__version__); "
                            "print('torchaudio==' + torchaudio.__version__)"], capture_output=True, text=True)
        cons = os.path.join(HD_DIR, "constraints.txt")
        with open(cons, "w", encoding="utf-8") as f:
            f.write(r.stdout or "")
        self.pip(py, self.HD_DEPS, 60, "installing the HD voice engine", ["--no-cache-dir", "-c", cons])
        self.pip(py, self.HD_NODEPS, 70, "installing Chatterbox", ["--no-cache-dir", "--no-deps", "-c", cons])
        try:
            self.pip(py, [self.PIPER_PIN], 71, "installing the light voices for background talk", ["--no-cache-dir", "-c", cons])
        except RuntimeError:
            pass
        ok, last = self.check(py, "import sounddevice; print('SD=ok')", "SD=ok")
        if not ok:
            self.say("failed", 0, "HD voices play through PortAudio: install it (Debian/Ubuntu: sudo apt install libportaudio2, "
                     "Fedora: sudo dnf install portaudio, Arch: sudo pacman -S portaudio), then press Retry.")
            return
        ok, last = self.check(py, "import torch, torchaudio, chatterbox.tts, sounddevice, perth; print('LOAD=' + str(torch.cuda.is_available()))",
                              "LOAD=True")
        if not ok:
            self.say("failed", 0, "PyTorch can't use the graphics card. Update the NVIDIA driver, then press Retry."
                     if "LOAD=False" in last else "HD engine installed but won't load: " + last)
            return
        env = dict(os.environ, HF_HOME=os.path.join(HD_DIR, "hf"), HF_HUB_DISABLE_TELEMETRY="1")
        env.pop("HF_HUB_OFFLINE", None)
        self.say("running", 72, "downloading the HD voice model (about 3 GB)")
        r = subprocess.run([py, "-I", os.path.join(HERE, "alifetalk_hd_check.py"), "fetch", HD_DIR], capture_output=True,
                           text=True, env=env)
        if "OK" not in (r.stdout or ""):
            self.say("failed", 0, "could not download the HD model: " + ((r.stdout or "") + (r.stderr or "")).strip()[-160:])
            return
        self.say("running", 96, "testing a voice on the graphics card")
        env["HF_HUB_OFFLINE"] = "1"
        r = subprocess.run([py, "-I", os.path.join(HERE, "alifetalk_hd_check.py"), "smoke", HD_DIR,
                            os.path.join(HERE, "voices", "hd_refs")], capture_output=True, text=True, env=env)
        last = ((r.stdout or "").strip().split("\n") or [""])[-1]
        if not last.startswith("OK"):
            self.say("failed", 0, last or (r.stderr or "").strip()[-160:])
            return
        C.write_atomic(os.path.join(HD_DIR, "ready.txt"), "engine=chatterbox-tts 0.1.7\ncheck=%s\nt=%d\n" % (last, C.now_ms()))
        self.say("done", 100, "HD voices installed: " + re.sub(r"^OK\s*", "", last))

    def do_voice_sample_hd(self):
        wav = os.path.join(HD_DIR, "sample.wav")
        if not os.path.exists(wav):
            self.say("failed", 0, "HD voices aren't installed yet")
            return
        self.say("running", 50, "playing a sample")
        from alifetalk_tts import play_wav_cli
        with open(wav, "rb") as f:
            ok = play_wav_cli(f.read())
        self.say("done" if ok else "failed", 100 if ok else 0, "sample played" if ok else "no pw-play, paplay or aplay on this PC")

    # -- speech to text (faster-whisper on the CPU) ------------------------------------------------------------------
    STT_PINS = ["faster-whisper==1.1.1"]

    def do_stt_install(self):
        py = self.make_venv(STT_DIR, 2)
        self.pip(py, self.STT_PINS, 10, "installing speech to text (faster-whisper, about 150 MB)")
        ok, last = self.check(py, "import faster_whisper; print('ok')", "ok")
        if not ok:
            raise RuntimeError("faster-whisper installed but won't load: " + last)
        self.say("running", 60, "downloading the speech model (about 250 MB)")
        r = subprocess.run([py, "-I", os.path.join(HERE, "alifeai_stt.py"), "--fetch", "--lua", LUA, "--stt-dir", STT_DIR],
                           capture_output=True, text=True, timeout=3600)
        last = ((r.stdout or "").strip().split("\n") or [""])[-1]
        if not last.startswith("OK"):
            self.say("failed", 0, "could not get the speech model: " + (last or (r.stderr or "").strip()[-160:]))
            return
        C.write_atomic(os.path.join(STT_DIR, "ready.txt"), "engine=%s\n%s\nt=%d\n" % (self.STT_PINS[0], last, C.now_ms()))
        self.say("done", 100, "speech to text installed: " + re.sub(r"^OK\s*", "", last))


def safe_extract(tf, dest):
    """tarfile with no paths outside dest (Python 3.12+ has filter='data'; older: check by hand)."""
    dest = os.path.realpath(dest)
    for m in tf.getmembers():
        p = os.path.realpath(os.path.join(dest, m.name))
        if not (p == dest or p.startswith(dest + os.sep)):
            raise RuntimeError("bad path in the archive: " + m.name)
    try:
        tf.extractall(dest, filter="data")
    except TypeError:
        tf.extractall(dest)


# ===== the helper ===================================================================================================
class Helper:
    def __init__(self):
        self.model = C.read_model(LUA)
        self.bridge = Proc("AI bridge", os.path.join(LUA, "alifeai_bridge_log.txt"))
        self.talk = Proc("chat bridge", os.path.join(LUA, "alifetalk_bridge_log.txt"))
        self.stt = Proc("speech to text", os.path.join(LUA, "alifeai_voice_log.txt"))
        self.serve = Proc("ollama serve", os.path.join(LUA, "alifeai_ollama_log.txt"))
        self.pull = None
        self.pulled = set()
        self.job = None
        self.job_info = None
        self.serve_at = 0
        self.off_logged = False
        self.me = os.path.abspath(__file__)
        self.stamp = self.stamps()

    def stamps(self):
        out = []
        for n in ("alifeai_helper.py", "alifeai_common.py", "alifeai_bridge.py", "alifeai_stt.py"):
            try:
                out.append(os.path.getmtime(os.path.join(HERE, n)))
            except OSError:
                out.append(0)
        return out

    def stop_all(self):
        for p in (self.bridge, self.talk, self.stt):
            p.stop()
        for p in (self.bridge, self.talk, self.stt):
            p.fails = 0
        self.talk.sig = None
        # an Ollama WE started is stopped with the game (frees the video memory); a system service is left alone
        self.serve.stop()

    def restart_if_updated(self):
        if self.stamps() != self.stamp:
            hlog("mod updated: restarting the helper on the new files")
            self.stop_all()
            os.execv(sys.executable, [sys.executable, self.me])

    # -- status -------------------------------------------------------------------------------------------------------
    def status(self, st):
        st = dict(st)
        st.setdefault("helper", HELPER_VER)
        st["os"] = "linux"
        st["autostart"] = "on" if autostart_on() else "off"
        t = "t=%d\n" % C.now_ms() + "".join("%s=%s\n" % (k, re.sub(r"[\r\n]", " ", str(v))) for k, v in st.items())
        C.write_atomic(os.path.join(LUA, "alifeai_status.txt"), t)

    # -- the command channel ------------------------------------------------------------------------------------------
    def check_job(self):
        if self.job is not None and not self.job.is_alive():
            kv = C.read_kv(os.path.join(LUA, "alifeai_setup_status.txt")) or {}
            if kv.get("state") == "running":
                job_status(self.job_info[0], self.job_info[1], "failed", 0, "the job stopped without an answer", self.job_info[2])
            if self.job_info[1] == "pull":
                write_models(ollama_tags())
            self.job = None

    def check_cmd(self):
        self.check_job()
        f = os.path.join(LUA, "alifeai_cmd.txt")
        kv = C.read_kv(f)
        if kv is None:
            return
        try:
            os.remove(f)
        except OSError:
            return
        jid, act, arg = kv.get("id", "0"), kv.get("action", ""), kv.get("arg", "")
        if not re.match(r"^\d{1,20}$", jid):
            jid = "0"
        if act not in ACTIONS:
            hlog("ignored unknown command '%s'" % re.sub(r"[^\w]", "?", act))
            job_status(jid, "unknown", "failed", 0, "unknown action")
            return
        if act in ("pull", "delete"):
            if not C.valid_model(arg):
                job_status(jid, act, "failed", 0, "bad model name")
                return
            if act == "pull" and not C.model_source_ok(arg):  # audit M10
                job_status(jid, act, "failed", 0, "only models from Ollama's library or hf.co", arg)
                return
        elif act in ("autostart", "power"):
            if arg not in ("on", "off"):
                job_status(jid, act, "failed", 0, "on or off only")
                return
        else:
            arg = ""
        if ai_off() and act in ("pull", "warm", "test", "get_ollama", "restart", "pick"):
            job_status(jid, act, "failed", 0, "the AI is turned off: turn it back on first", arg)
            return
        busy = self.job is not None and self.job.is_alive()
        if busy and (act in JOBS or act in ("delete", "voice_remove", "voice_remove_hd", "stt_remove")):
            job_status(jid, act, "failed", 0, "busy: another job is still running", arg)
            return
        hlog("command %s %s (id %s)" % (act, arg, jid))
        fb = os.path.join(LUA, "alifeai_model_fallback.txt")
        if act in ("restart", "pick"):
            self.stop_all()
            try:
                os.remove(fb)
            except OSError:
                pass
            self.model = C.read_model(LUA)
            if act == "pick":
                self.pulled = set()
            job_status(jid, act, "done", 100, ("now using " if act == "pick" else "restarting with ") + self.model)
        elif act == "delete":
            if arg in (self.model, self.model + ":latest") or arg.replace(":latest", "") == self.model:
                job_status(jid, act, "failed", 0, "it's in use: pick another model first", arg)
                return
            try:
                C.http_json(OLLAMA + "/api/delete", {"model": arg, "name": arg}, timeout=30, method="DELETE")
                write_models(ollama_tags())
                job_status(jid, act, "done", 100, "deleted " + arg, arg)
            except Exception as e:  # noqa
                job_status(jid, act, "failed", 0, "could not delete: %s" % e, arg)
        elif act == "autostart":
            try:
                set_autostart(arg == "on")
                job_status(jid, act, "done", 100, "start with your desktop: " + arg, arg)
            except Exception as e:  # noqa
                job_status(jid, act, "failed", 0, "could not change the autostart entry: %s" % e, arg)
        elif act == "power":
            try:
                set_power(arg == "on")
                if arg == "off":
                    self.stop_all()
                job_status(jid, act, "done", 100, "AI " + arg, arg)
            except Exception as e:  # noqa
                job_status(jid, act, "failed", 0, "could not change the AI switch: %s" % e, arg)
        elif act in ("voice_remove", "voice_remove_hd", "stt_remove"):
            d = {"voice_remove": VOICE_DIR, "voice_remove_hd": HD_DIR, "stt_remove": STT_DIR}[act]
            (self.stt if act == "stt_remove" else self.talk).stop()
            time.sleep(1)
            try:
                shutil.rmtree(d)
                job_status(jid, act, "done", 100, {"voice_remove": "voice files removed", "stt_remove": "speech to text removed",
                                                   "voice_remove_hd": "HD voice files removed (about 9 GB freed)"}[act])
            except FileNotFoundError:
                job_status(jid, act, "done", 100, "nothing to remove")
            except Exception as e:  # noqa
                job_status(jid, act, "failed", 0, "could not remove the files: %s" % e)
        elif act == "doctor":
            p = self.doctor()
            job_status(jid, act, "done" if p else "failed", 100 if p else 0, ("saved " + p) if p else "could not write the file")
        else:
            if act in ("warm", "test"):
                f2 = fallback_model(self.model)
                arg = f2["to"] if f2 else self.model
            job_status(jid, act, "running", 0, "starting", arg)
            self.job_info = (jid, act, arg)
            self.job = Job(jid, act, arg)
            self.job.start()

    def doctor(self):
        import platform
        out = ["A-Life NPC Overhaul doctor check %s | helper %s | %s" % (time.strftime("%Y-%m-%dT%H:%M:%S"), HELPER_VER, HERE),
               "%s | Python %s" % (platform.platform(), platform.python_version())]

        def sec(t, lines):
            out.append("")
            out.append("===== %s =====" % t)
            out.extend(lines)
        sec("game side", tail(os.path.join(LUA, "alifeai_doctor_game.txt"), 400))
        sec("status", tail(os.path.join(LUA, "alifeai_status.txt"), 40))
        sec("AI tab choices (alifeai_setup.txt)", tail(os.path.join(LUA, "alifeai_setup.txt"), 40))
        sec("cloud (key hidden)", ["key=(hidden)" if re.match(r"^\s*key\s*=", l) else l
                                   for l in tail(os.path.join(LUA, "alifeai_cloud.txt"), 40)])
        ol = []
        try:
            ol.append("version: " + str(C.http_json(OLLAMA + "/api/version", timeout=2).get("version")))
            for m in (ollama_tags() or {}).get("models") or []:
                ol.append("installed: %s %.1f GB" % (m.get("name"), (m.get("size") or 0) / 1e9))
        except Exception:  # noqa
            ol.append("version: not reachable")
        ol.append("binary: %s" % ollama_bin())
        sec("ollama", ol)
        sec("tools", ["%s: %s" % (t, shutil.which(t)) for t in ("pw-record", "parecord", "arecord", "pw-play", "paplay",
                                                                 "aplay", "nvidia-smi", "tar")]
            + ["player2 app: " + ("running" if C.p2_health() else "not running")])
        sec("helper log", tail(HELPER_LOG, 60))
        for p in (self.bridge, self.talk, self.stt, self.serve):
            sec(p.name + " log", tail(p.log, 60))
            sec(p.name + " errors", tail(p.log + ".err", 30))
        con = os.path.join(C.zomboid_dir(), "console.txt")
        sec("console.txt (A-Life lines and errors, last 3000 lines)",
            [l for l in tail(con, 3000) if re.search(r"ALife|A-Life|ProjectALife|Jimmy|ERROR|Exception|STACK TRACE", l)])
        f = os.path.join(LUA, "alifeai_doctor.txt")
        return f if C.write_atomic(f, "\n".join(out) + "\n") else None

    # -- what to run ---------------------------------------------------------------------------------------------------
    def voice_ready(self):
        return os.path.isfile(venv_py(VOICE_DIR)) and os.path.exists(os.path.join(VOICE_DIR, "ready.txt")) and \
            os.path.exists(os.path.join(VOICE_DIR, "en_US-libritts_r-medium.onnx"))

    def hd_ready(self):
        return os.path.isfile(venv_py(HD_DIR)) and os.path.exists(os.path.join(HD_DIR, "ready.txt"))

    def stt_ready(self):
        return os.path.isfile(venv_py(STT_DIR)) and os.path.exists(os.path.join(STT_DIR, "ready.txt"))

    def voice_args(self):
        a = ["--voice", "out", "--voice-dir", VOICE_DIR]
        for key, flag, rx in (("voice_threads", "--tts-threads", r"^[1-8]$"), ("voice_volume", "--voice-volume", r"^\d{1,3}$"),
                              ("voice_gap", "--chatter-gap", r"^\d{1,3}$")):
            v = setting(key)
            if v and re.match(rx, v):
                a += [flag, v]
        return a

    def hd_args(self):
        a = ["--tts-engine", "hd", "--hd-dir", HD_DIR]
        if setting("hd_stream") == "off":
            a += ["--hd-stream", "0"]
        if setting("hd_chatter") == "on":
            a += ["--hd-chatter", "1"]
        e = setting("hd_emotion")
        if e == "flat":
            a += ["--hd-emotion", "calm=0.5/0.5,worried=0.5/0.5,angry=0.55/0.5,scared=0.55/0.5,grief=0.5/0.5,happy=0.5/0.5"]
        elif e == "strong":
            a += ["--hd-emotion", "calm=0.55/0.5,worried=0.7/0.45,angry=0.85/0.4,scared=0.8/0.4,grief=0.7/0.45,happy=0.7/0.45"]
        return a

    def stt_mode(self):
        """stt=whisper (default) / player2 / off (the AI tab)."""
        m = (setting("stt", "whisper") or "whisper").lower()
        return m if m in ("whisper", "player2", "off") else "whisper"

    def tick(self):
        st = {"power": "on"}
        cloud = C.load_cloud(LUA)
        if cloud:
            st["ollama"], st["model"] = "cloud", "ok"
            kv = C.read_kv(os.path.join(LUA, "alifeai_cloud_status.txt")) or {}
            if kv.get("state"):
                st["cloud"] = kv["state"]
            if kv.get("msg"):
                st["cloud_error"] = kv["msg"]
            if cloud["player2"]:
                up = C.p2_health(cloud["url"])
                st["player2"] = "ok" if up else "down"
                if not up:
                    st["cloud"] = "p2down"
        else:
            tags = ollama_tags()
            if not tags:
                b = ollama_bin()
                if b:
                    if not self.serve.alive() and C.now_ms() - self.serve_at > 30000:
                        self.serve_at = C.now_ms()
                        self.serve.start([b, "serve"], env=ollama_env())
                    st["ollama"] = "starting"
                else:
                    st["ollama"] = "missing"
            else:
                st["ollama"] = "ok"
                write_models(tags)
                names = [m.get("name") for m in tags.get("models") or []]
                st["model"] = "ok" if (self.model in names or self.model + ":latest" in names) else "missing"
                if st["model"] == "missing":
                    if self.pull is not None and self.pull.poll() is None:
                        st["model"] = "downloading"
                    elif self.model not in self.pulled and C.valid_model(self.model) and C.model_source_ok(self.model):
                        self.pulled.add(self.model)
                        self.pull = subprocess.Popen([ollama_bin() or "ollama", "pull", self.model], stdout=subprocess.DEVNULL,
                                                     stderr=subprocess.DEVNULL, start_new_session=True)
                        st["model"] = "downloading"
        ready = st.get("ollama") in ("ok", "cloud") and st.get("model") == "ok"
        py = sys.executable or "python3"
        # AI bridge (alifeai_bridge.py)
        if ready:
            if not self.bridge.alive():
                if self.bridge.p is not None:
                    self.bridge.fails += 1
                if self.bridge.fails < 3:
                    self.bridge.start([py, "-I", os.path.join(HERE, "alifeai_bridge.py"), "--model", self.model, "--dir", LUA])
                    self.bridge.at = time.time()
                    st["bridge"] = "starting"
                else:
                    st["bridge"], st["bridge_error"] = "failed", self.bridge.last_line()
            else:
                try:
                    with open(os.path.join(LUA, "alifeai_alive.txt"), encoding="utf-8") as f:
                        beat = int(f.readline().strip() or 0)
                except (OSError, ValueError):
                    beat = 0
                if C.now_ms() - beat < 15000:
                    st["bridge"] = "ok"
                elif time.time() - getattr(self.bridge, "at", time.time()) > int(setting("warmup", 180) or 180) * 2 + 60:
                    st["bridge"], st["bridge_error"] = "stuck", self.bridge.last_line()
                    self.bridge.stop()
                else:
                    st["bridge"] = "starting"
        fbk = fallback_model(self.model)
        talk_model = fbk["to"] if fbk else self.model
        if fbk:
            st["fallback"], st["fallback_from"], st["fallback_at"] = fbk["to"], self.model, fbk.get("at", "")
        voice_wanted = setting("npc_voice") == "on"
        hd_on = voice_wanted and setting("voice_quality") == "hd" and self.hd_ready()
        voice_on = voice_wanted and (self.voice_ready() or hd_on)
        sig = ("on " + " ".join(self.voice_args()) + (" " + " ".join(self.hd_args()) if hd_on else "")) if voice_on else "off"
        sig += " | " + talk_model
        if self.talk.alive() and self.talk.sig and self.talk.sig != sig:
            hlog("chat bridge restarts: " + sig)
            self.talk.stop()
        # A-Life Talk bridge (alifetalk_bridge.py): free chat, relationships, news
        if ready:
            if not self.talk.alive():
                if self.talk.p is not None:
                    self.talk.fails += 1
                if self.talk.fails < 3:
                    exe = py
                    argv = [os.path.join(HERE, "alifetalk_bridge.py"), "--exit-with-game", "--model", talk_model, "--dir", LUA]
                    np_ = setting("num_predict")
                    if np_ and re.match(r"^\d{1,4}$", np_):
                        argv += ["--num-predict", np_]
                    to = setting("timeout")
                    if to and re.match(r"^\d{1,3}$", to):
                        argv += ["--timeout", to]
                    env = dict(os.environ, ALIFETALK_VOICE="none")
                    if voice_on:
                        exe = venv_py(VOICE_DIR)
                        argv += self.voice_args()
                        env["ALIFETALK_VOICE"] = "out"
                        if hd_on:
                            exe = venv_py(HD_DIR)
                            argv += self.hd_args()
                            env.update(HF_HOME=os.path.join(HD_DIR, "hf"), HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
                    self.talk.sig = sig
                    self.talk.start([exe, "-I"] + argv, env=env, nice=setting("bridge_priority") != "normal")
                    st["talk"] = "starting"
                else:
                    st["talk"], st["talk_error"] = "failed", self.talk.last_line(True)
            else:
                st["talk"] = "ok"
        # speech to text: the game sends the talk key's state (alifeai_ptt.txt); whisper here or the Player2 app
        mode = self.stt_mode()
        stt_sig = mode + " " + str(self.stt_ready())
        if self.stt.alive() and self.stt.sig != stt_sig:
            self.stt.stop()
        st["stt"] = mode
        if mode == "off":
            st["voice"] = "off"
        elif mode == "whisper" and not self.stt_ready():
            st["voice"], st["stt"] = "missing", "missing"
        elif not self.stt.alive():
            if self.stt.p is not None:
                self.stt.fails += 1
            if self.stt.fails < 3:
                exe = venv_py(STT_DIR) if mode == "whisper" else py
                self.stt.sig = stt_sig
                self.stt.start([exe, "-I", os.path.join(HERE, "alifeai_stt.py"), "--mode", mode, "--lua", LUA,
                                "--stt-dir", STT_DIR], nice=True)
                st["voice"] = "starting"
            else:
                st["voice"], st["voice_error"] = "failed", self.stt.last_line()
        else:
            st["voice"] = "ok"
        st["ptt"] = "game"  # the game window reads the talk key (no global key hook on Linux)
        st["stt_ready"] = "yes" if self.stt_ready() else "no"
        if mode == "player2" and "player2" not in st:
            st["player2"] = "ok" if C.p2_health() else "down"
        st["npc_voice"] = ("off_installed" if (self.voice_ready() or self.hd_ready()) else "off") if not voice_wanted else \
            ("missing" if not (self.voice_ready() or hd_on) else ("on" if st.get("talk") in ("ok", "starting") else "waiting"))
        hd_wanted = setting("voice_quality") == "hd"
        st["hd_voice"] = ("off_installed" if self.hd_ready() else "off") if not hd_wanted else \
            ("missing" if not self.hd_ready() else ("on" if voice_wanted and st.get("talk") in ("ok", "starting") else "waiting"))
        st["model_name"] = self.model
        return st

    def run(self):
        global LUA
        hlog("helper starting from %s (pid %d)" % (HERE, os.getpid()))
        try:
            os.makedirs(C.legacy_lua_dir(), exist_ok=True)
        except OSError:
            pass
        if LUA != C.legacy_lua_dir():
            copy_user_files(C.legacy_lua_dir(), LUA)
        while True:
            self.restart_if_updated()
            nl = C.lua_dir()
            if nl != LUA:
                hlog("game files now in %s (was %s)" % (nl, LUA))
                copy_user_files(LUA, nl)
                LUA = nl
                self.stop_all()
            if not game_running():
                if self.bridge.alive() or self.talk.alive() or self.stt.alive() or self.serve.alive():
                    hlog("game closed: stopping the AI")
                    self.stop_all()
                self.model = C.read_model(LUA)
                try:
                    os.remove(os.path.join(LUA, "alifeai_model_fallback.txt"))
                except OSError:
                    pass
                self.check_job()
                time.sleep(5)
                continue
            if ai_off():
                if self.bridge.alive() or self.talk.alive() or self.stt.alive():
                    self.stop_all()
                if not self.off_logged:
                    self.off_logged = True
                    hlog("AI is turned off (alifeai_off.flag): starting nothing")
                self.status({"power": "off", "model_name": self.model})
            else:
                self.off_logged = False
                try:
                    self.status(self.tick())
                except Exception as e:  # noqa
                    hlog("loop error: %s" % e)
            for _ in range(5):
                try:
                    self.check_cmd()
                except Exception as e:  # noqa
                    hlog("command error: %s" % e)
                time.sleep(1)


def single_instance():
    """The newest helper wins: stop older copies, then hold a lock file for as long as we run."""
    import fcntl
    os.makedirs(DATA, exist_ok=True)
    n = stop_old_helpers()
    if n:
        time.sleep(2)
    f = open(os.path.join(DATA, "helper.lock"), "w")
    for _ in range(10):
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            f.write(str(os.getpid()))
            f.flush()
            return f
        except OSError:
            time.sleep(1)
    hlog("another helper still holds the lock - exiting")
    sys.exit(0)


def start_detached():
    """Start a helper that outlives this terminal (setsid, no stdio)."""
    subprocess.Popen([sys.executable, os.path.abspath(__file__)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True, cwd=HERE)


def main(argv=None):
    p = argparse.ArgumentParser(description="A-Life NPC Overhaul AI helper (Linux)")
    p.add_argument("--setup", action="store_true", help="first time: start with your desktop + start now")
    p.add_argument("--restart", action="store_true", help="start (or restart) the helper in the background")
    p.add_argument("--stop", action="store_true", help="turn the AI off (stays off until --on or the AI tab)")
    p.add_argument("--on", action="store_true", help="turn the AI back on")
    a = p.parse_args(argv)
    if C.IS_WIN:
        print("On Windows the helper is alifeai_watcher.ps1 (Setup.cmd). This one is for Linux.")
        return 1
    os.makedirs(LUA, exist_ok=True)
    if a.stop or a.on:
        set_power(bool(a.on))
        print("AI turned %s." % ("on" if a.on else "off (it stays off until you turn it on)"))
        return 0
    if a.setup or a.restart:
        try:
            os.remove(os.path.join(LUA, "alifeai_off.flag"))
        except OSError:
            pass
        if a.setup:
            set_autostart(True)
            print("The helper now starts with your desktop (%s)." % AUTOSTART)
        start_detached()
        print("Helper started. Start Project Zomboid and open the AI tab: it does the rest (Ollama, a model, Player2,")
        print("a cloud AI, speech to text and NPC voices are all set up from there).")
        return 0
    lock = single_instance()  # noqa: F841  (held while we run)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    h = Helper()
    try:
        h.run()
    finally:
        h.stop_all()
    return 0


if __name__ == "__main__":
    sys.exit(main())
