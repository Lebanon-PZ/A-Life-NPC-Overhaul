#!/usr/bin/env python3
"""A-Life NPC Overhaul: small shared bits for the Python helper (Linux) and the Python AI bridge.
Standard library only. Windows keeps its PowerShell helper; these files are what Linux runs instead.

Folders
  Zomboid\\Lua      the game's files (ALIFE_ZOMBOID_DIR overrides the Zomboid folder, e.g. a Proton prefix)
  data dir         Windows: %LOCALAPPDATA%\\ALifeNPCOverhaul  Linux: $XDG_DATA_HOME/ALifeNPCOverhaul (~/.local/share)
"""
import json
import os
import re
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
IS_WIN = os.name == "nt"

# Player2 (player2.game): a free desktop app that runs an AI for games on this PC, at 127.0.0.1:4315.
# Read from elefant-ai's own mods (chatclef, Player2APIDemo-AIGods, Nov 29 2026): OpenAI-style
# POST /v1/chat/completions with {"messages": [...]} (no model, no key), header player2-game-key = the game's name,
# GET /v1/health -> {"client_version": ...}, POST /v1/stt/start {"timeout": 30} + POST /v1/stt/stop -> {"text": ...}
# (the app records the microphone itself). Unverified: whether the app checks the game key, and its Linux build.
P2_URL = "http://127.0.0.1:4315/v1"
P2_GAME_KEY = "alife-npc-overhaul"


def zomboid_dir():
    env = os.environ.get("ALIFE_ZOMBOID_DIR")
    if env:
        return env
    home = os.environ.get("USERPROFILE") if IS_WIN else None
    return os.path.join(home or os.path.expanduser("~"), "Zomboid")


def legacy_lua_dir():
    return os.path.join(zomboid_dir(), "Lua")


def mod_storage_dir():
    # 42.23+: the game's getFileWriter/getFileReader use Zomboid/mod_storage/<mod id, lower case>
    return os.path.join(zomboid_dir(), "mod_storage", "alifechatplus")


def lua_dir():
    """Where the game's files are: ALIFE_LUA_DIR (set by the helper), else mod_storage once it exists, else Lua."""
    env = os.environ.get("ALIFE_LUA_DIR")
    if env:
        return env
    ms = mod_storage_dir()
    if not os.path.isdir(ms):
        return legacy_lua_dir()
    # the folder the game wrote to last wins (a leftover mod_storage after going back to 42.22)
    return ms if game_wrote(ms) >= game_wrote(legacy_lua_dir()) else legacy_lua_dir()


GAME_MARKERS = ("ALifeChatPlus_health.txt", "alifetalk_settings.txt", "alifetalk_request.json", "alifeai_ui.txt",
                "alifeai_where.txt")


def game_wrote(d):
    n = 0.0
    for f in GAME_MARKERS:
        try:
            n = max(n, os.path.getmtime(os.path.join(d, f)))
        except OSError:
            pass
    return n


def data_dir():
    if IS_WIN:
        base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    else:
        base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return os.path.join(base, "ALifeNPCOverhaul")


def now_ms():
    return int(time.time() * 1000)


def write_atomic(path, text):
    """The game reads these files: UTF-8, no BOM, \\n lines, never half-written."""
    tmp = "%s.%d.tmp" % (path, os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.replace(tmp, path)
        return True
    except OSError:
        try:
            os.remove(tmp)
        except OSError:
            pass
        return False


def read_kv(path):
    """key=value lines (first '=' splits; '#' lines skipped). None when the file is missing."""
    try:
        with open(path, encoding="utf-8-sig") as f:
            out = {}
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, _, v = line.partition("=")
                out[k.strip()] = v.strip()
            return out
    except OSError:
        return None


def setting(key, default=None, lua=None):
    """The AI tab's choices (Zomboid/Lua/alifeai_setup.txt) first, then bridge/model.txt, then the default.
    Same rule as the PowerShell helper: the first non-space word after '='."""
    for path in (os.path.join(lua or lua_dir(), "alifeai_setup.txt"), os.path.join(HERE, "model.txt")):
        try:
            with open(path, encoding="utf-8-sig") as f:
                for line in f:
                    m = re.match(r"^\s*" + re.escape(key) + r"\s*=\s*(\S+)", line)
                    if m:
                        return m.group(1)
        except OSError:
            pass
    return default


def valid_model(m):
    """An Ollama model name: letters, digits . _ : / - only (nothing a shell could read)."""
    return isinstance(m, str) and re.match(r"^[A-Za-z0-9._:/\-]{1,120}$", m) is not None and ".." not in m \
        and not re.match(r"^[-/]", m)


def read_model(lua=None):
    m = setting("model", None, lua)
    if m and valid_model(m):
        return m
    try:
        with open(os.path.join(HERE, "model.txt"), encoding="utf-8-sig") as f:
            return f.readline().strip()
    except OSError:
        return "gemma3:4b"


def is_player2(cfg):
    """provider=player2, or an address on Player2's port (4315) on this PC."""
    if (cfg.get("provider") or "").lower() == "player2":
        return True
    u = (cfg.get("url") or "").lower()
    return re.match(r"^https?://(127\.0\.0\.1|localhost):4315(/|$)", u) is not None


def load_cloud(lua=None):
    """Zomboid/Lua/alifeai_cloud.txt -> {} when off; else url, key, model, cap, background, player2.
    Player2 needs no key and no model (the app picks it)."""
    c = read_kv(os.path.join(lua or lua_dir(), "alifeai_cloud.txt")) or {}
    c = {k.lower(): v for k, v in c.items()}
    if (c.get("enabled") or "").lower() not in ("true", "yes", "1", "on"):
        return {}
    p2 = is_player2(c)
    url = (c.get("url") or (P2_URL if p2 else "")).rstrip("/")
    if not url or (not p2 and (not c.get("key") or not c.get("model"))):
        return {}
    try:
        cap = int(c.get("max_per_hour", "150"))
    except ValueError:
        cap = 150
    return {"url": url, "key": c.get("key") or "", "model": c.get("model") or ("player2" if p2 else ""),
            "cap": max(1, cap), "background": (c.get("background") or "off").lower(), "player2": p2}


def cloud_headers(cloud):
    h = {"Content-Type": "application/json; charset=utf-8", "Accept": "application/json; charset=utf-8"}
    if cloud.get("player2"):
        h["player2-game-key"] = P2_GAME_KEY
    if cloud.get("key"):
        h["Authorization"] = "Bearer " + cloud["key"]
    if not cloud.get("player2"):
        h["HTTP-Referer"] = "https://steamcommunity.com/sharedfiles/filedetails/?id=3827364142"
        h["X-Title"] = "A-Life NPC Overhaul"
    return h


def http_json(url, body=None, timeout=10, method=None, headers=None):
    """GET (body None) or POST JSON; returns the parsed JSON (or {} for an empty body). Raises on HTTP errors."""
    data = None if body is None else json.dumps(body).encode("utf-8")
    h = {"Content-Type": "application/json"}
    h.update(headers or {})
    req = urllib.request.Request(url, data=data, headers=h, method=method or ("GET" if body is None else "POST"))
    with urllib.request.urlopen(req, timeout=timeout) as r:
        raw = r.read().decode("utf-8", "replace")
    return json.loads(raw) if raw.strip() else {}


def p2_base(url=None):
    """Player2's root (no /v1) from a cloud url, default the local app."""
    u = (url or P2_URL).rstrip("/")
    return u[:-3] if u.endswith("/v1") else u


def p2_health(url=None, timeout=2):
    """True when the Player2 app answers /v1/health (it returns client_version)."""
    try:
        j = http_json(p2_base(url) + "/v1/health", timeout=timeout, headers={"player2-game-key": P2_GAME_KEY})
        return isinstance(j, dict) and "client_version" in j
    except Exception:  # noqa
        return False


def cloud_budget(lua, cap):
    """max_per_hour, shared by every bridge through alifeai_cloud_usage.txt. Raises when the cap is reached."""
    h = int(time.time() // 3600)
    path = os.path.join(lua, "alifeai_cloud_usage.txt")
    used = 0
    kv = read_kv(path) or {}
    try:
        if int(kv.get("hour", -1)) == h:
            used = int(kv.get("used", 0))
    except ValueError:
        used = 0
    if used >= cap:
        raise RuntimeError("cloud hourly cap reached")
    write_atomic(path, "hour=%d\nused=%d" % (h, used + 1))
