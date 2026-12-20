#!/bin/sh
# Gemini Antigravity bildirimlerini çentiğe bağlar.
# - notch-antigravity-hook betiğini ~/Developer/bin (varsa) ya da ~/.local/bin altına kopyalar
# - verilen (yoksa ~/.gemini/config/hooks.json) hooks.json dosyasına "boring-notch"
#   girdisini ekler. Var olan diğer hook'lara dokunmaz, önce yedek alır, tekrar çalıştırmak güvenlidir.
# Kullanım: ./scripts/install-antigravity-hook.sh [hooks.json yolu]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
if [ -d "$HOME/Developer/bin" ]; then BIN="$HOME/Developer/bin"; else BIN="$HOME/.local/bin"; fi
mkdir -p "$BIN"
install -m 755 "$HERE/notch-antigravity-hook" "$BIN/notch-antigravity-hook"
echo "Hook betiği: $BIN/notch-antigravity-hook"

TARGET="${1:-$HOME/.gemini/config/hooks.json}"
mkdir -p "$(dirname "$TARGET")"
[ -f "$TARGET" ] && cp "$TARGET" "$TARGET.yedek-notch-$(date +%Y%m%d%H%M%S)"

/usr/bin/python3 - "$TARGET" "$BIN/notch-antigravity-hook" <<'PY'
import json, os, sys

path, cmd = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(path) and os.path.getsize(path) > 0:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)

handler = {"type": "command", "command": cmd, "timeout": 5}
data["boring-notch"] = {
    "SessionStart": [handler],
    "PreInvocation": [handler],
    "PreToolUse": [
        {
            "matcher": "ask_question",
            "hooks": [handler],
        }
    ],
    "PostToolUse": [
        {
            "matcher": "ask_question",
            "hooks": [handler],
        }
    ],
    "Stop": [handler],
}

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"{path}: boring-notch hook eklendi")
PY
if ! /usr/bin/defaults read "${BORING_NOTCH_BUNDLE:-theboringteam.boringnotch}" claudeHookToken >/dev/null 2>&1; then
  echo "Uyarı: Boring Notch hook anahtarı henüz yok. Uygulamayı bir kez açın; anahtarsız olaylar reddedilir."
fi
echo "Tamam. Antigravity yeni tur/oturumlarda hook'ları otomatik alır."
