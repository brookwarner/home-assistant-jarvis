#!/bin/sh
set -e
# Run the deployed code in /config/jarvis with the package importable as `jarvis`.
cd /app

# Translate the add-on Configuration options (/data/options.json) into env vars BEFORE
# launching the bot. config.py's load_dotenv() does not override existing env vars, so
# any option the user sets in the UI wins over .env; blank options fall back to .env.
if [ -f /data/options.json ]; then
  settings="$(python3 -I - <<'PY'
import json, shlex
with open('/data/options.json') as options:
    o = json.load(options)

scalars = {
    'log_level': 'LOG_LEVEL', 'briefing_enabled': 'BRIEFING_ENABLED',
    'proactive_enabled': 'PROACTIVE_ENABLED',
    'proactive_poll_minutes': 'POLL_INTERVAL_MIN', 'proactive_watch_group': 'PROACTIVE_WATCH_GROUP',
    'default_mode': 'DEFAULT_MODE', 'mode_entity': 'MODE_ENTITY',
    'bot_name': 'BOT_NAME', 'owner_name': 'OWNER_NAME',
    'whisper_model': 'WHISPER_MODEL',
    'proactive_quiet_start': 'PROACTIVE_QUIET_START',
    'proactive_quiet_end': 'PROACTIVE_QUIET_END',
    'caravan_prompt_enabled': 'CARAVAN_PROMPT_ENABLED',
    'caravan_safety_hour': 'CARAVAN_SAFETY_HOUR',
}
lists = {
    'proactive_watch_substrings': 'PROACTIVE_WATCH',
    'proactive_watch_domains': 'PROACTIVE_WATCH_DOMAINS',
    'caravan_entities': 'CARAVAN_ENTITIES',
}
# Grouped (nested) options.
models = o.get('models') or {}
secrets = o.get('secrets') or {}
nested = {
    ('models', 'triage'): 'TRIAGE_MODEL', ('models', 'briefing'): 'BRIEFING_MODEL',
    ('models', 'conversation'): 'CONVERSATION_MODEL', ('models', 'proactive'): 'PROACTIVE_MODEL',
    ('models', 'opus'): 'OPUS_MODEL',
    ('secrets', 'telegram_bot_token'): 'TELEGRAM_BOT_TOKEN',
    ('secrets', 'telegram_chat_id'): 'TELEGRAM_CHAT_ID', ('secrets', 'ha_url'): 'HA_URL',
    ('secrets', 'ha_token'): 'HA_TOKEN', ('secrets', 'openrouter_api_key'): 'OPENROUTER_API_KEY',
    ('secrets', 'groq_api_key'): 'GROQ_API_KEY',
}
groups = {'models': models, 'secrets': secrets}

out = []

def emit(env, val):
    if isinstance(val, bool):
        val = 'true' if val else 'false'
    if val is not None and str(val) != '':
        out.append(f'export {env}={shlex.quote(str(val))}')

for k, e in scalars.items():
    emit(e, o.get(k))
for (grp, key), e in nested.items():
    emit(e, groups.get(grp, {}).get(key))
for k, e in lists.items():
    v = o.get(k)
    if v:
        out.append(f'export {e}={shlex.quote(",".join(str(x) for x in v))}')

print("\n".join(out))
PY
)"
  eval "$settings"
fi

# Supervisor owns the settings file. Never import from /config while root.
exec python3 -I - <<'PY'
import os
import pwd
import stat
import sys
from pathlib import Path

user = pwd.getpwnam("jarvis")
root = Path("/config/jarvis")
if root.is_symlink() or root.stat().st_uid != 0 or root.stat().st_mode & 0o022:
    raise RuntimeError("Expected a root-owned, non-writable Jarvis source directory")

def grant(path, *, writable, initial=None):
    # Keep root ownership. Never follow a link or grant access to a shared inode.
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        if initial is None:
            return
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.write(fd, initial)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != 0:
            raise RuntimeError(f"Unexpected owner, link or file type for {path}")
        os.fchown(fd, -1, user.pw_gid)
        os.fchmod(fd, 0o660 if writable else 0o640)
    finally:
        os.close(fd)

grant(root / ".env", writable=False)
for name in ("soul.md", "memory.md", "briefing_prompt.md", "ha_entities.md"):
    grant(root / name, writable=True, initial=b"")
for name in ("usage_state.json", "anomaly_state.json", "user_alerts.json"):
    grant(root / name, writable=True, initial=b"[]" if name == "user_alerts.json" else b"{}")

os.setgroups([])
os.setgid(user.pw_gid)
os.setuid(user.pw_uid)
if not os.getuid() or not os.getgid():
    raise RuntimeError("Refusing to run Jarvis as root")
os.chdir(root)
os.environ.update(HOME=user.pw_dir, PYTHONPATH="/config", PYTHONDONTWRITEBYTECODE="1")
print(f"[jarvis-addon] starting bot.py uid={os.getuid()} gid={os.getgid()}", flush=True)
os.execv(sys.executable, [sys.executable, "/config/jarvis/bot.py"])
PY
