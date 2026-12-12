#!/usr/bin/env python3
"""A-Life NPC Overhaul - AI bridge, Python edition (Linux; runs on Windows too). Same job as alifeai_bridge.ps1:
reads Zomboid/Lua/alifeai_req_*.txt (understand, ask, note, haggle, radio, initiate, banter), asks Ollama, the cloud
AI or the Player2 app, writes alifeai_resp_<id>.txt, beats alifeai_alive.txt every 2 s.
The prompt texts are read from alifeai_bridge.ps1 itself, so both bridges always say exactly the same thing.
Standard library only."""
import argparse
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.request

sys.dont_write_bytecode = True  # no __pycache__ in the mod folder (it would ship with the next upload)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import alifeai_common as C  # noqa: E402


def log(*a):
    print(time.strftime("[%H:%M:%S]"), *a, flush=True)


def load_rules(ps1):
    """The 8 here-strings ($system, $understandRules, ...) of alifeai_bridge.ps1."""
    with open(ps1, encoding="utf-8-sig") as f:
        t = f.read()
    out = {m.group(1): m.group(2).replace("\r\n", "\n")
           for m in re.finditer(r'^\$(\w+)\s*=\s*@"\r?\n(.*?)\r?\n"@', t, re.S | re.M)}
    need = ("system", "understandRules", "storyRules", "initiateRules", "banterRules", "radioRules", "haggleRules",
            "noteRules")
    miss = [n for n in need if n not in out]
    if miss:
        raise RuntimeError("alifeai_bridge.ps1 is missing prompt blocks: " + ", ".join(miss))
    return out


def clean(t):
    """Same as Clean in the PowerShell bridge: plain quotes, no *actions* or (asides), no control chars/emoji, 220 max."""
    if not t:
        return ""
    t = re.sub("[‘’]", "'", t)
    t = re.sub("[“”]", "", t)
    t = re.sub("[–—]", "-", t).replace("…", "...")
    t = re.sub(r"\*[^*]*\*", "", t)
    t = re.sub(r"\([^)]*\)", "", t)
    t = "".join(ch for ch in t if not unicodedata.category(ch).startswith("C") and not (0x1F000 <= ord(ch) <= 0x1FFFF))
    t = t.replace('"', "")
    t = re.sub(r"\s+", " ", t).strip()
    return t[:220]


class Bridge:
    def __init__(self, a):
        self.a = a
        self.lua = a.dir
        self.ollama = a.ollama.rstrip("/")
        self.model = a.model
        self.num_ctx = int(C.setting("num_ctx", 4096, self.lua) or 4096)
        self.warmup = int(C.setting("warmup", 180, self.lua) or 180)
        self.fallback = C.setting("fallback", "gemma3:4b", self.lua)
        self.ask_timeout = 20
        self.cloud = C.load_cloud(self.lua)
        self.R = load_rules(os.path.join(C.HERE, "alifeai_bridge.ps1"))
        self.cat_stamp, self.cat_text, self.cat_ids = None, "", set()

    # ---- one model call ----------------------------------------------------------------------------------------
    def llm(self, body, timeout):
        if not self.cloud:
            j = C.http_json(self.ollama + "/api/chat", body, timeout=timeout)
            return str((j.get("message") or {}).get("content") or "")
        C.cloud_budget(self.lua, self.cloud["cap"])
        o = body.get("options") or {}
        ob = {"messages": [{"role": m["role"], "content": m["content"]} for m in body["messages"]],
              "max_tokens": max(int(o.get("num_predict", 80)) * 2, 120), "temperature": float(o.get("temperature", 0.7))}
        if not self.cloud["player2"]:
            ob["model"] = self.cloud["model"]
        try:
            j = C.http_json(self.cloud["url"] + "/chat/completions", ob, timeout=timeout,
                            headers=C.cloud_headers(self.cloud))
        except urllib.error.HTTPError as e:
            raise RuntimeError("cloud AI error HTTP %d" % e.code)
        except Exception as e:  # noqa
            who = "the Player2 app" if self.cloud["player2"] else "cloud AI"
            raise RuntimeError("%s error: %s" % (who, e))
        txt = str((((j.get("choices") or [{}])[0]).get("message") or {}).get("content") or "")
        if re.search(r"(?i)\b(i can(no|')t (help|assist|continue|comply)|i'?m not able to (help|continue)|content polic)", txt):
            return ""
        return txt

    def body(self, system, user, predict, temp):
        return {"model": self.model, "stream": False, "think": False, "keep_alive": "30m",
                "options": {"num_predict": predict, "temperature": temp, "num_ctx": self.num_ctx},
                "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}

    def chat(self, system, user, predict, temp):
        return self.llm(self.body(system, user, predict, temp), 30)

    # ---- the request kinds (same prompts and parsing as alifeai_bridge.ps1) -----------------------------------
    def make_story(self, req):
        if not req.get("seed"):
            return ""
        t = self.llm(self.body(self.R["storyRules"], "Survivor: " + req["seed"], 260, 0.9), 30)
        t = re.sub(r"[^\x20-\x7E\n]", "", t).replace("*", "")
        lines = [l.strip() for l in t.split("\n")
                 if re.match(r"^\s*(before|family|outbreak|survived|walkers|people|want|hide)\s*:", l, re.I)]
        return " | ".join(lines)

    @staticmethod
    def person(req, p):
        g = lambda k: req.get(p + k, "")  # noqa: E731
        return ("%s (%s; %s, %s; sex %s). Attitude to the stranger: %s. Mood: %s. Needs: %s. Lives at the stranger's base: %s.\n"
                "SITUATION: %s\nSTORY: %s\nREMEMBERS ABOUT THE STRANGER: %s\nRecent talk with the stranger: %s"
                % (g("name"), g("faction"), g("role"), g("temperament"), g("sex"), g("stance"), g("mood"), g("needs"),
                   g("resident"), g("situation"), g("story"), g("memory"), g("history")))

    def load_catalog(self):
        p = os.path.join(self.lua, "alifeai_intents.txt")
        try:
            st = os.path.getmtime(p)
        except OSError:
            return
        if st == self.cat_stamp:
            return
        with open(p, encoding="utf-8-sig") as f:
            lines = f.read().splitlines()
        self.cat_text = "\n".join(lines)
        self.cat_ids = {l[:l.index(":")].strip() for l in lines if l.find(":") > 0}
        self.cat_stamp = st
        log("Loaded %d things NPCs can understand." % len(self.cat_ids))

    def understand(self, req):
        self.load_catalog()
        g = lambda k: req.get(k, "")  # noqa: E731
        who = g("name") or "an unnamed survivor"
        extra = ""
        if g("force") == "none":
            extra += "This is a personal question about you: choose NONE and answer it in character from YOUR STORY."
        if g("lang") and g("lang") != "en":
            extra += ("The stranger may speak any language: judge the meaning. Keep INTENT / SAY / NOTE labels and intent IDs "
                      "in English; write the SAY text " + ("in the stranger's language." if g("lang") == "auto"
                                                           else "in " + g("langName") + "."))
        user = ("The survivor: %s. Group: %s. Role: %s (%s, %s). Sex: %s.\n"
                "Voice: %s. Attitude to the stranger: %s. Mood: %s. Day %s, hour %s.\n"
                "Bond with the stranger: %s\nSITUATION: %s\n"
                "YOUR STORY (the truth about you; answer personal questions from it, consistent every time; you may lie or dodge to a\n"
                "stranger if your story says you lie easily or the truth is dangerous, and you may refuse to answer at all): %s\n"
                "WHAT YOU REMEMBER ABOUT THE STRANGER (things they did, you saw, your people told you, or word going around; bring it up\n"
                "when it matters, hold grudges, owe them, be wary): %s\nRecent talk: %s\nThe stranger says: %s\n%s"
                % (who, g("faction"), g("role"), g("register"), g("temperament"), g("sex"), g("voice"), g("stance"),
                   g("mood"), g("day"), g("hour"), g("bond"), g("situation"), g("story"), g("memory"), g("history"),
                   g("player"), extra))
        out = self.llm(self.body(self.R["understandRules"] + "\n" + self.cat_text, user, 100, 0.3), 20)
        intent, say, note = "NONE", "", ""
        m = re.search(r"(?im)^\s*INTENT\s*:\s*([A-Z_]+)", out)
        if m:
            intent = m.group(1).upper()
        m = re.search(r"(?ims)^\s*SAY\s*:\s*(.+)$", out)
        if m:
            say = clean(m.group(1).split("\n")[0])
        m = re.search(r"(?im)^\s*NOTE\s*:\s*(.+)$", out)
        if m:
            note = clean(m.group(1))
            if note == "-":
                note = ""
        if intent != "NONE" and intent not in self.cat_ids:
            intent = "NONE"
        if g("force") == "none":
            intent = "NONE"
        if say == "-":
            say = ""
        return intent, say, note

    def ask(self, req, timeout=None):
        g = lambda k: req.get(k, "")  # noqa: E731
        who = g("name") or "an unnamed survivor"
        if g("lang") and g("lang") not in ("en", "auto"):
            lang = "LANGUAGE: reply in the language of the stranger's line; if you can't tell, speak " + g("langName") + "."
        else:
            lang = "LANGUAGE: reply in the same language the stranger used (English if unsure)."
        user = ("You are %s. Group: %s. Role: %s (%s, %s). Sex: %s.\n"
                "Voice: %s. Attitude to the stranger: %s. Mood: %s. Day %s of the outbreak, hour %s.\n"
                "Your bond with them: %s. romance_ok: %s\nSITUATION: %s\n"
                "YOUR STORY (keep consistent with it, never contradict it): %s\n"
                "WHAT YOU REMEMBER ABOUT THE STRANGER (things they did, you saw, your people told you, or word going around; bring it up\n"
                "when it matters, hold grudges, owe them, be wary): %s\nRecent talk: %s\nThe stranger says: %s\n"
                "What they meant (game): %s. reason: %s\nGIST: %s\n%s\nYour line:"
                % (who, g("faction"), g("role"), g("register"), g("temperament"), g("sex"), g("voice"), g("stance"),
                   g("mood"), g("day"), g("hour"), g("bond"), g("romance_ok"), g("situation"), g("story"), g("memory"),
                   g("history"), g("player"), g("intent"), g("reason"), g("gist"), lang))
        return clean(self.llm(self.body(self.R["system"], user, 60, 0.8), timeout or self.ask_timeout))

    def resp(self, rid, text):
        C.write_atomic(os.path.join(self.lua, "alifeai_resp_%s.txt" % rid), text)

    def handle(self, req):
        g = lambda k: req.get(k, "")  # noqa: E731
        rid, mode = g("id"), g("mode")
        if mode == "note":
            if g("kind") == "sign":
                user = "Kind: sign. The group's name is %s. Write only the words painted on the sign." % g("group")
            else:
                user = ("Kind: %s. Group: %s (%s). What they are doing: %s. Direction to them from here: %s, %s. Day %s. "
                        "Their base name if relevant: %s. What they know about the stranger: %s"
                        % (g("kind"), g("group"), g("squad"), g("task"), g("dir"), g("far"), g("day"), g("base"), g("known")))
            out = self.chat(self.R["noteRules"], user, 90, 0.9)
            t = clean(" ".join(l for l in out.split("\n") if l.strip()))
            if g("kind") == "sign":
                t = re.sub(r"\b(KIND|GROUP|WHAT THEY ARE DOING|DIRECTION|DAY|THEIR BASE|SIGN)\s*:.*$", "", t.upper())
                t = re.sub(r"\s+", " ", re.sub(r"[^A-Z0-9 .!',-]", " ", t)).strip(" ,-")
                w = t.split(" ")
                if len(w) > 8:
                    t = " ".join(w[:8])
                if len(t) < 4:
                    t = ""
            self.resp(rid, "id=%s\ntext=%s\ndone=1\n" % (rid, t))
            log("  [%s] %s" % (g("kind"), t))
            return
        if mode == "haggle":
            user = ("You: %s (%s). Attitude to the stranger: %s. Needs: %s.\nSITUATION: %s\nSTORY: %s\n"
                    "REMEMBERS ABOUT THE STRANGER: %s\nYOUR ITEMS: %s\nTHE STRANGER'S ITEMS: %s\nOffer on the table: %s\n"
                    "Recent talk: %s\nThe stranger says: %s"
                    % (g("name"), g("temperament"), g("stance"), g("needs"), g("situation"), g("story"), g("memory"),
                       g("theirs"), g("yours"), g("offer"), g("history"), g("player")))
            out = self.chat(self.R["haggleRules"], user, 120, 0.6)
            say, give, take, status = "", "", "", "offer"
            m = re.search(r"(?im)^\s*SAY\s*:\s*(.+)$", out)
            if m:
                say = clean(m.group(1))
            m = re.search(r"(?im)^\s*GIVE\s*:\s*(.+)$", out)
            if m:
                give = m.group(1).strip()
            m = re.search(r"(?im)^\s*TAKE\s*:\s*(.+)$", out)
            if m:
                take = m.group(1).strip()
            m = re.search(r"(?im)^\s*STATUS\s*:\s*(\w+)", out)
            if m:
                status = m.group(1).lower()
            self.resp(rid, "id=%s\ntext=%s\ngive=%s\ntake=%s\nstatus=%s\ndone=1\n" % (rid, say, give, take, status))
            log("  [haggle] %s: %s  (gives %s for %s, %s)" % (g("name"), say, give, take, status))
            return
        if mode == "radio":
            user = ("Group: %s (%s), %s people. Doing: %s. Supplies: %s. Morale (0-1): %s. Day %s. Rumors they have heard: %s"
                    % (g("group"), g("squad"), g("members"), g("task"), g("needs"), g("morale"), g("day"), g("heard")))
            out = self.chat(self.R["radioRules"], user, 110, 0.9)
            r = "id=%s\n" % rid
            for l in out.split("\n"):
                c = clean(l)
                if len(c) > 1:
                    r += "line=" + c + "\n"
                    log("  [radio] " + c)
            self.resp(rid, r + "done=1\n")
            return
        if mode == "initiate":
            ns = ""
            if not g("story") and g("seed"):
                try:
                    ns = self.make_story(req)
                    req["story"] = ns
                except Exception:  # noqa
                    pass
            out = self.chat(self.R["initiateRules"], "Day %s. The stranger is %s tiles away.\n%s"
                            % (g("day"), g("distance"), self.person(req, "")), 50, 0.8)
            line = clean(out.split("\n")[0])
            if re.match(r"^\s*-?\s*$", line):
                line = "-"
            self.resp(rid, "id=%s\ntext=%s%s\ndone=1\n" % (rid, line, ("\nstory=" + ns) if ns else ""))
            if line != "-":
                log("  %s (unprompted): %s" % (g("name"), line))
            return
        if mode == "banter":
            user = "Day %s. The stranger is %s tiles away.\nA: %s\nB: %s" % (
                g("day"), g("stranger_distance"), self.person(req, "a_"), self.person(req, "b_"))
            out = self.chat(self.R["banterRules"], user, 160, 0.9)
            r = "id=%s\n" % rid
            for l in out.split("\n"):
                m = re.match(r"^\s*([AB])\s*:\s*(.+)$", l)
                if m:
                    r += "line=%s|%s\n" % (m.group(1).lower(), clean(m.group(2)))
                    log("  %s: %s" % (g("a_name") if m.group(1) == "A" else g("b_name"), clean(m.group(2))))
            self.resp(rid, r + "done=1\n")
            return
        t0 = time.time()
        new_story = ""
        if not g("story") and g("seed"):
            try:
                new_story = self.make_story(req)
                if new_story:
                    req["story"] = new_story
                    log("  new story for %s: %s" % (g("name"), new_story))
            except Exception as e:  # noqa
                log("  story failed: %s" % e)
        story_out = ("\nstory=" + new_story) if new_story else ""
        if mode == "understand":
            i, s, n = self.understand(req)
            # (no done=1 here: same as the PowerShell bridge)
            self.resp(rid, "id=%s\nintent=%s\ntext=%s\nnote=%s%s\n" % (rid, i, s, n, story_out))
            log("[%d ms] heard '%s' as %s%s" % ((time.time() - t0) * 1000, g("player"), i, (" -> " + s) if s else ""))
            return
        line = self.ask(req)
        if line:
            self.resp(rid, "id=%s\ntext=%s%s\n" % (rid, line, story_out))
            log("[%d ms] %s: %s" % ((time.time() - t0) * 1000, g("name") or "NPC", line))

    # ---- warm-up with fallback (same as the PowerShell bridge) -------------------------------------------------
    def ollama_why(self, err, m):
        msg = str(err)
        try:
            C.http_json(self.ollama + "/api/tags", timeout=3)
        except Exception:  # noqa
            return "Ollama is not running at %s (%s). Start Ollama (or restart the AI helper)." % (self.ollama, msg)
        if re.search(r"(?i)timed? ?out", msg):
            return ("Ollama is running, but model %s did not answer in %d s: still loading, or too big for your video memory "
                    "(run 'ollama ps' - a CPU/GPU split means it spills to the CPU). Real error: %s" % (m, self.ask_timeout, msg))
        return "Ollama is running but answered an error for model %s: %s" % (m, msg)

    def warm(self, m):
        old = self.model
        self.model, self.ask_timeout = m, self.warmup
        try:
            self.ask({"name": "Test", "player": "hello", "gist": "Hey.", "reason": "answered", "stance": "neutral"})
            return None
        except Exception as e:  # noqa
            self.model = old
            return self.ollama_why(e, m)
        finally:
            self.ask_timeout = 20

    def start(self):
        fb_path = os.path.join(self.lua, "alifeai_model_fallback.txt")
        if self.cloud:
            self.model = self.cloud["model"]
            log("A-Life AI bridge | %s %s | %s" % ("PLAYER2" if self.cloud["player2"] else "CLOUD",
                                                  C.url_for_log(self.cloud["url"]), self.lua))
            log("Cloud AI set up (no test call, to save credits).")
            return True
        log("A-Life AI bridge | model %s | %s" % (self.model, self.lua))
        log("Warming up the model %s (num_ctx %d, waiting up to %d s)..." % (self.model, self.num_ctx, self.warmup))
        try:
            os.remove(fb_path)
        except OSError:
            pass
        why = self.warm(self.model)
        if why is None:
            log("Model ready.")
            return True
        log("Model %s failed to warm up: %s" % (self.model, why))
        fb = self.fallback
        have = False
        try:
            names = [x.get("name") for x in C.http_json(self.ollama + "/api/tags", timeout=3).get("models") or []]
            have = fb in names or (fb + ":latest") in names
        except Exception:  # noqa
            pass
        if fb and fb != self.model and have and "not running" not in why:
            log("Falling back to %s..." % fb)
            why2 = self.warm(fb)
            if why2 is None:
                C.write_atomic(fb_path, "from=%s\nto=%s\nwhy=%s\nat=%d\n" % (self.a.model, fb, re.sub(r"[\r\n]", " ", why),
                                                                          C.now_ms()))
                log("Model ready (fallback %s)." % fb)
                return True
            log("Fallback %s failed too: %s" % (fb, why2))
        return False

    # ---- the loop ----------------------------------------------------------------------------------------------
    def loop(self):
        last_beat = 0
        while True:
            t = C.now_ms()
            if t - last_beat > 2000:
                C.write_atomic(os.path.join(self.lua, "alifeai_alive.txt"), "%d\n" % t)
                last_beat = t
            queue = []
            try:
                names = [n for n in os.listdir(self.lua) if n.startswith("alifeai_req_") and n.endswith(".txt")]
            except OSError:
                names = []
            for n in names:
                p = os.path.join(self.lua, n)
                prio = 5
                try:
                    at = os.path.getmtime(p)
                    with open(p, encoding="utf-8-sig") as f:
                        for _ in range(3):
                            m = re.match(r"^priority=(\d+)", f.readline())
                            if m:
                                prio = int(m.group(1))
                except (OSError, ValueError):
                    continue
                # background requests older than 6 s are dropped: the moment has passed
                if prio >= 6 and time.time() - at > 6:
                    try:
                        os.remove(p)
                    except OSError:
                        pass
                    continue
                queue.append((prio, at, p))
            queue.sort()
            did = False
            for prio, at, p in queue:
                if did and prio >= 6:
                    break  # after any answer, look again: someone may have spoken meanwhile
                try:
                    with open(p, encoding="utf-8-sig") as f:
                        lines = f.read().split("\n")
                    lines = [l.rstrip("\r") for l in lines]
                    if "end=1" not in lines:
                        if time.time() - os.path.getmtime(p) > 10:
                            os.remove(p)
                        continue
                    req = {}
                    for l in lines:
                        i = l.find("=")
                        if i > 0:
                            req[l[:i]] = l[i + 1:]
                    os.remove(p)
                    did = True
                    # audit M8: the id becomes part of a file name; any mod can write a request file
                    if not re.match(r"^[A-Za-z0-9_\-]{1,64}$", req.get("id", "")):
                        log("request skipped: bad id")
                        continue
                    self.handle(req)
                except Exception as e:  # noqa
                    log("request failed: %s" % e)
            try:
                for n in os.listdir(self.lua):
                    if n.startswith("alifeai_resp_") and n.endswith(".txt"):
                        p = os.path.join(self.lua, n)
                        try:
                            if os.path.getsize(p) == 0 or time.time() - os.path.getmtime(p) > 30:
                                os.remove(p)
                        except OSError:
                            pass
            except OSError:
                pass
            time.sleep(0.1)


def main(argv=None):
    p = argparse.ArgumentParser(description="A-Life NPC Overhaul AI bridge (Python)")
    p.add_argument("--model", default=None)
    p.add_argument("--ollama", default="http://127.0.0.1:11434")
    p.add_argument("--dir", default=C.lua_dir())
    a = p.parse_args(argv)
    if not a.model:
        a.model = C.read_model(a.dir)
    if not os.path.isdir(a.dir):
        log("Can't find %s - is Zomboid installed for this user?" % a.dir)
        return 1
    b = Bridge(a)
    if not b.start():
        log("Start Ollama, then run this again.")
        return 1
    b.loop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
