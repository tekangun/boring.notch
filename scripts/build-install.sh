#!/bin/zsh
# Boring Notch (kişisel çatal): Release derle, yerel (ad-hoc) imzala, /Applications'a kur, başlat.
set -euo pipefail
cd "$(dirname "$0")/.."
DD=build/dd
xcodebuild -scheme boringNotch -configuration Release -derivedDataPath $DD \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build -quiet
APP="$DD/Build/Products/Release/Boring Notch.app"
ENT="$DD/Build/Intermediates.noindex/boringNotch.build/Release/boringNotch.build/Boring Notch.app.xcent"

# Sabit kimlik: "Boring Notch Local Signing" (bu Mac'e özel, kendinden imzalı) varsa onunla imzala,
# böylece Erişilebilirlik/Konum izinleri her derlemede sıfırlanmaz. Yoksa ad-hoc.
SIGN_ID="-"
if security find-identity -p codesigning | grep -q "Boring Notch Local Signing"; then
  SIGN_ID="Boring Notch Local Signing"
fi

# Hazır gelen çerçeveler başka ekip kimliğiyle imzalı; hepsini ad-hoc yeniden imzala
find "$APP/Contents/Frameworks" -maxdepth 1 -name "*.framework" -print0 | while IFS= read -r -d '' f; do
  codesign --force --sign "$SIGN_ID" --timestamp=none --preserve-metadata=identifier,entitlements,flags "$f"
done
find "$APP/Contents/XPCServices" -maxdepth 1 -name "*.xpc" -print0 2>/dev/null | while IFS= read -r -d '' x; do
  codesign --force --sign "$SIGN_ID" --timestamp=none --preserve-metadata=identifier,entitlements,flags "$x"
done
codesign --force --sign "$SIGN_ID" --timestamp=none --entitlements "$ENT" "$APP"
codesign --verify --deep --strict "$APP"

osascript -e 'tell application id "theboringteam.boringnotch" to quit' >/dev/null 2>&1 || true
sleep 1
ditto "$APP" "/Applications/Boring Notch.app.new"
rm -rf "/Applications/Boring Notch.app"
mv "/Applications/Boring Notch.app.new" "/Applications/Boring Notch.app"
open "/Applications/Boring Notch.app"
echo "Kuruldu: /Applications/Boring Notch.app"
