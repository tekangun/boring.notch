#!/bin/sh
# Claude Code bildirimlerini çentiğe bağlar.
# - notch-claude-hook betiğini ~/Developer/bin (varsa) ya da ~/.local/bin altına kopyalar
# - verilen (yoksa ~/.claude ve varsa ~/.claude-is) Claude yapılandırmalarının
#   settings.json dosyasına hook'ları ekler. Var olan hook'lara dokunmaz, önce yedek alır,
#   tekrar çalıştırmak güvenlidir.
# Kullanım: ./scripts/install-claude-hook.sh [yapılandırma-klasörü ...]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
if [ -d "$HOME/Developer/bin" ]; then BIN="$HOME/Developer/bin"; else BIN="$HOME/.local/bin"; fi
mkdir -p "$BIN"
install -m 755 "$HERE/notch-claude-hook" "$BIN/notch-claude-hook"
echo "Hook betiği: $BIN/notch-claude-hook"

if [ $# -eq 0 ]; then
  set -- "$HOME/.claude"
  [ -d "$HOME/.claude-is" ] && set -- "$@" "$HOME/.claude-is"
fi

for DIR in "$@"; do
  mkdir -p "$DIR"
  F="$DIR/settings.json"
  [ -f "$F" ] && cp "$F" "$F.yedek-notch-$(date +%Y%m%d%H%M%S)"
  /usr/bin/python3 - "$F" "$BIN/notch-claude-hook" <<'PY'
import json, os, sys
path, cmd = sys.argv[1], sys.argv[2]
data = json.load(open(path)) if os.path.exists(path) and os.path.getsize(path) else {}
hooks = data.setdefault("hooks", {})
events = {"PermissionRequest": "*", "PostToolUse": "*", "Notification": None,
          "Stop": None, "UserPromptSubmit": None, "SessionEnd": None}
# PermissionRequest waits for the notch's Allow/Deny answer (NOTCH_PERMISSION_WAIT, default 45 s).
timeouts = {"PermissionRequest": 60}
added = updated = 0
for event, matcher in events.items():
    entries = hooks.setdefault(event, [])
    mine = [h for e in entries for h in e.get("hooks", []) if "notch-claude-hook" in h.get("command", "")]
    if mine:
        for h in mine:
            want = timeouts.get(event, 5)
            if h.get("timeout", 0) < want:
                h["timeout"] = want
                updated += 1
        continue
    entry = {"hooks": [{"type": "command", "command": cmd, "timeout": timeouts.get(event, 5)}]}
    if matcher:
        entry = {"matcher": matcher, **entry}
    entries.append(entry)
    added += 1
with open(path, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"{path}: {added} hook eklendi, {updated} hook süresi güncellendi")
PY
done
if ! /usr/bin/defaults read "${BORING_NOTCH_BUNDLE:-theboringteam.boringnotch}" claudeHookToken >/dev/null 2>&1; then
  echo "Uyarı: Boring Notch hook anahtarı henüz yok. Uygulamayı bir kez açın; anahtarsız olaylar reddedilir."
fi
echo "Tamam. Açık Claude Code oturumları hook'ları yeni oturumda alır."
