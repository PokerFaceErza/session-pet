#!/usr/bin/python3
"""Session Pet — Claude Code hook bridge.

Claude Code runs this on Stop / Notification / SessionEnd / PreToolUse and pipes
the hook payload on stdin. We work out a readable session name, a short summary
or the question on screen, and append ONE json line to ~/.claude/pet/inbox.jsonl.
The Session Pet app tails that file.

Rules this script keeps:
  * never blocks or fails a Claude turn: every error is swallowed, exit code is 0
  * never touches the network
  * anything that looks like a credential is redacted before it is written
"""
import glob
import json
import os
import re
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
SESSIONS_DIR = os.path.join(HOME, ".claude", "sessions")
INBOX_DIR = os.path.join(HOME, ".claude", "pet")
INBOX = os.path.join(INBOX_DIR, "inbox.jsonl")
MAX_INBOX_BYTES = 512 * 1024      # trim the inbox once it grows past this
TAIL_BYTES = 300 * 1024           # how much of a transcript we read
WIDTH = 110                       # max characters per bullet

SECRETS = [re.compile(p) for p in (
    r"sk-[A-Za-z0-9_\-]{16,}",
    r"gh[pousr]_[A-Za-z0-9]{16,}",
    r"github_pat_[A-Za-z0-9_]{20,}",
    r"xox[abprs]-[A-Za-z0-9\-]{10,}",
    r"AKIA[0-9A-Z]{16}",
    r"AIza[0-9A-Za-z_\-]{30,}",
    r"eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}",
    r"-----BEGIN[^-]{0,40}PRIVATE KEY-----",
    r"(?i)\b(api[_-]?key|secret|password|passwd|parola|şifre|token|bearer)\b\s*[:=]\s*\S+",
    r"[A-Za-z0-9+/_\-]{40,}={0,2}",
)]


def redact(text):
    for pattern in SECRETS:
        text = pattern.sub("[***]", text)
    return text


def fit(text, width=WIDTH):
    text = redact(" ".join(str(text).split()))
    return text if len(text) <= width else text[: width - 1].rstrip() + "…"


def read_tail(path, nbytes=TAIL_BYTES):
    if not path or not os.path.isfile(path):
        return []
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as f:
            f.seek(max(0, size - nbytes))
            data = f.read().decode("utf-8", "ignore")
    except OSError:
        return []
    lines = data.splitlines()
    if size > nbytes and lines:
        lines = lines[1:]                     # first line is probably cut in half
    out = []
    for line in lines:
        try:
            out.append(json.loads(line))
        except ValueError:
            pass
    return out


def session_record(session_id):
    """~/.claude/sessions/<pid>.json holds the live name (/rename or auto title)."""
    if not session_id:
        return {}
    for path in glob.glob(os.path.join(SESSIONS_DIR, "*.json")):
        try:
            with open(path) as f:
                rec = json.load(f)
        except (OSError, ValueError):
            continue
        if rec.get("sessionId") == session_id:
            return rec
    return {}


def tty_of(pid):
    if not pid:
        return ""
    try:
        out = subprocess.run(["/bin/ps", "-p", str(pid), "-o", "tty="],
                             capture_output=True, text=True, timeout=2).stdout.strip()
    except Exception:
        return ""
    if not out or "?" in out:
        return ""
    return out if out.startswith("/dev/") else "/dev/" + out


def plain(text):
    """Markdown → plain lines a speech bubble can show."""
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"`([^`]*)`", r"\1", text)
    text = re.sub(r"\*\*([^*]*)\*\*", r"\1", text)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"^#{1,6}\s*", "", text, flags=re.M)
    text = re.sub(r"<[^>]*>", " ", text)
    keep = []
    for line in text.splitlines():
        s = line.strip()
        if s.count("|") >= 2 or re.fullmatch(r"[-=_*\s]{3,}", s or "x"):
            continue                                  # tables and rules
        keep.append(line)
    return "\n".join(keep)


BULLET = re.compile(r"^\s*([-*•]|\d+[.)])\s+")


def summary(entries, limit=6):
    """Bullets from the last assistant message that actually reports work."""
    fallback = ""
    seen = 0
    for entry in reversed(entries):
        if entry.get("type") != "assistant":
            continue
        content = (entry.get("message") or {}).get("content")
        if not isinstance(content, list):
            continue
        text = "\n".join(b.get("text", "") for b in content
                         if isinstance(b, dict) and b.get("type") == "text").strip()
        if len(text) < 60:
            continue
        seen += 1
        if seen > 10:
            break
        clean = plain(text)
        bullets = [BULLET.sub("", l).strip(" :—-") for l in clean.splitlines() if BULLET.match(l)]
        bullets = [b for b in bullets if len(b) > 6]
        if len(bullets) >= 2:
            return [fit(b) for b in bullets[:limit]]
        if not fallback and len(clean) >= 150:
            fallback = clean
    if not fallback:
        return []
    flat = " ".join(fallback.split())
    sentences = [s for s in re.split(r"(?<=[.!?])\s+", flat) if len(s.strip()) > 12]
    return [fit(s) for s in sentences[:limit]]


def transcript_title(entries):
    title, prompt = "", ""
    for entry in reversed(entries):
        kind = entry.get("type")
        if kind == "ai-title" and not title:
            title = (entry.get("aiTitle") or "").strip()
        elif kind == "last-prompt" and not prompt:
            raw = entry.get("lastPrompt") or ""
            raw = re.sub(r"<[^>]+>.*?</[^>]+>", " ", raw, flags=re.S)
            raw = re.sub(r"\[Image[^\]]*\]|<[^>]*>|/private/\S+|/var/folders/\S+", " ", raw)
            prompt = fit(raw, 140)
        if title and prompt:
            break
    return redact(title), prompt


# --- language: which language is this session speaking? -------------------
TR_CHARS = set("çğıöşüÇĞİÖŞÜ")
TR_WORDS = {"ve", "bir", "bu", "için", "ile", "da", "de", "mi", "mı", "ne", "çok", "daha", "olarak",
            "şu", "ama", "gibi", "var", "yok", "değil", "ben", "sen", "nasıl", "şimdi", "tamam",
            "evet", "hayır", "olan", "sonra", "önce", "dosya", "yaptım", "ekledim", "kurdum"}
EN_WORDS = {"the", "and", "is", "to", "of", "you", "it", "for", "that", "this", "with", "are",
            "was", "be", "on", "not", "have", "what", "can", "your", "i", "now", "done", "added",
            "will", "file", "from", "all", "it's", "i've", "here"}


def lang_of(text):
    """'tr', 'en', or '' when the text gives no clear signal."""
    if not text:
        return ""
    words = re.findall(r"[a-zçğıöşü']+", text.lower())
    tr = sum(1 for c in text if c in TR_CHARS) * 0.5 + sum(2 for w in words if w in TR_WORDS)
    en = sum(2 for w in words if w in EN_WORDS)
    if tr == en:
        return ""
    return "tr" if tr > en else "en"


def assistant_texts(entries, limit=4):
    """Text of the newest few assistant messages (newest first)."""
    out = []
    for entry in reversed(entries):
        if entry.get("type") != "assistant":
            continue
        content = (entry.get("message") or {}).get("content")
        text = ""
        if isinstance(content, str):
            text = content
        elif isinstance(content, list):
            text = "\n".join(b.get("text", "") for b in content
                             if isinstance(b, dict) and b.get("type") == "text")
        text = text.strip()
        if text:
            out.append(text[:3000])
            if len(out) >= limit:
                break
    return out


def typed_prompt(entries):
    """What the person actually typed last (Claude Code records it as 'last-prompt')."""
    for entry in reversed(entries):
        if entry.get("type") == "last-prompt":
            raw = entry.get("lastPrompt") or ""
            raw = re.sub(r"<[^>]+>.*?</[^>]+>", " ", raw, flags=re.S)
            return re.sub(r"\[Image[^\]]*\]|<[^>]*>", " ", raw)
    return ""


def session_lang(entries, payload):
    """The language Claude is answering in; falls back to what the person typed."""
    texts = assistant_texts(entries)
    if texts:
        lang = lang_of(texts[0]) or lang_of("\n".join(texts))
        if lang:
            return lang
    return lang_of(typed_prompt(entries))


def question(payload, lang):
    """(question, options) when Claude puts a picker or a plan on screen."""
    tool = payload.get("tool_name") or ""
    args = payload.get("tool_input") or {}
    if tool == "ExitPlanMode":
        if lang == "en":
            return "wants your OK on the plan before it starts coding", ["Approve the plan, or send it back"]
        return "kodlamaya başlamak için planını onaylamanı bekliyor", ["Planı onayla ya da geri gönder"]
    qs = args.get("questions") if isinstance(args, dict) else None
    if not isinstance(qs, list) or not qs or not isinstance(qs[0], dict):
        return "", []
    first = qs[0]
    q = fit(first.get("question") or first.get("header") or "")
    if len(qs) > 1:
        q += "  (1/%d)" % len(qs)
    opts = [fit(o.get("label", "")) for o in first.get("options") or [] if isinstance(o, dict)]
    then = "then: " if lang == "en" else "sonra: "
    opts += [then + fit(x.get("header") or x.get("question") or "") for x in qs[1:] if isinstance(x, dict)]
    return q, [o for o in opts if o][:6]


def trim_inbox():
    try:
        if os.path.getsize(INBOX) <= MAX_INBOX_BYTES:
            return
        with open(INBOX) as f:
            lines = f.readlines()[-200:]
        tmp = INBOX + ".tmp"
        with open(tmp, "w") as f:
            f.writelines(lines)
        os.chmod(tmp, 0o600)
        os.replace(tmp, INBOX)
    except OSError:
        pass


def main():
    kind = sys.argv[1] if len(sys.argv) > 1 else "done"
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        payload = {}
    if not isinstance(payload, dict):
        payload = {}

    sid = payload.get("session_id") or ""
    if not sid:
        return                                       # not a real Claude Code payload
    rec = session_record(sid)
    cwd = payload.get("cwd") or rec.get("cwd") or ""
    folder = os.path.basename(cwd.rstrip("/")) or "claude"

    name = rec.get("name") or ""
    named = bool(name) and rec.get("nameSource") != "derived"
    entries = read_tail(payload.get("transcript_path", ""))
    title, prompt = ("", "") if named else transcript_title(entries)

    lang = session_lang(entries, payload)
    if kind == "ask" and not lang:
        qs = (payload.get("tool_input") or {}).get("questions") or [{}]
        lang = lang_of(str(qs[0].get("question", "")) if isinstance(qs[0], dict) else "")

    hint, points = "", []
    if kind == "done":
        points = summary(entries)
        hint = "" if named else prompt
    elif kind == "ask":
        hint, points = question(payload, lang)
        if not hint and not points:
            return                                   # nothing worth interrupting for
    elif kind == "idle":
        hint = fit(payload.get("message") or "", 140)

    event = {
        "ts": time.time(),
        "kind": kind,
        "session": fit(name if named else (title or folder), 60),
        "session_id": sid,
        "hint": hint,
        "points": points,
        "cwd": cwd,
        "tty": tty_of(rec.get("pid")),
        "pid": rec.get("pid") or 0,
        "app": "desktop" if rec.get("entrypoint") == "claude-desktop" else "terminal",
        "lang": lang,
    }
    os.makedirs(INBOX_DIR, mode=0o700, exist_ok=True)
    with open(INBOX, "a") as f:
        f.write(json.dumps(event, ensure_ascii=False) + "\n")
    os.chmod(INBOX, 0o600)
    trim_inbox()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
