#!/bin/sh
# Exercise the image with fake Supervisor options and no access to Home Assistant.
set -eu
# Never run against an existing mount or a configured Home Assistant app.
test -f /.dockerenv && test -x /app/run.sh || exit 1
mkdir /config /data
mkdir /config/jarvis
printf '%s\n' '{"bot_name":"A test bot","proactive_enabled":false}' >/data/options.json
chmod 600 /data/options.json
echo 'TEST=fixture' >/config/jarvis/.env
echo 'retained' >/config/jarvis/memory.md
cat >/config/jarvis/bot.py <<'PY'
import os
from pathlib import Path
assert os.getuid() == os.getgid() == 10001
assert os.getgroups() == []
assert os.environ['BOT_NAME'] == 'A test bot'
assert os.environ['PROACTIVE_ENABLED'] == 'false'
assert not os.access('/data/options.json', os.R_OK)
assert not os.access('bot.py', os.W_OK)
assert not os.access('.env', os.W_OK)
assert Path('.env').read_text().strip() == 'TEST=fixture'
assert Path('memory.md').read_text().strip() == 'retained'
assert Path('user_alerts.json').read_text() == '[]'
for name in ['memory.md', 'anomaly_state.json', 'usage_state.json', 'user_alerts.json']:
    with open(name, 'a') as f:
        f.write(' ')
PY
/app/run.sh
ln -sf /data/options.json /config/jarvis/memory.md
if /app/run.sh 2>/dev/null; then
    echo "Launcher accepted a symlink" >&2
    exit 1
fi
test "$(stat -c %a /data/options.json)" = 600
