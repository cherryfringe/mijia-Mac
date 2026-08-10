#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="MijiaLocal"
BUNDLE_ID="com.codex.MijiaLocal"
MIN_SYSTEM_VERSION="14.0"
CODESIGN_IDENTITY="${MIJIA_CODESIGN_IDENTITY:--}"
TEAM_ID="${MIJIA_TEAM_ID:-}"
APP_GROUP_IDENTIFIER=""
if [[ -n "$TEAM_ID" && "$CODESIGN_IDENTITY" != "-" ]]; then
  APP_GROUP_IDENTIFIER="${TEAM_ID}.com.codex.MijiaLocal.shared"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
MIIO_RUNTIME="$APP_RESOURCES/miio-runtime"
WIDGET_BUNDLE="$APP_CONTENTS/PlugIns/MijiaLocalWidget.appex"
APP_BINARY="$APP_MACOS/$APP_NAME"
WIDGET_BINARY="$WIDGET_BUNDLE/Contents/MacOS/MijiaLocalWidget"
INFO_PLIST="$APP_CONTENTS/Info.plist"
MIIO_ENV="$ROOT_DIR/../miio-venv"
APP_ENTITLEMENTS="$DIST_DIR/MijiaLocal.entitlements"
WIDGET_ENTITLEMENTS="$DIST_DIR/MijiaLocalWidget.entitlements"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

swift build --product "$APP_NAME"
swift build --product MijiaLocalWidget
BUILD_BIN_PATH="$(swift build --show-bin-path)"
BUILD_BINARY="$BUILD_BIN_PATH/$APP_NAME"
BUILD_WIDGET_BINARY="$BUILD_BIN_PATH/MijiaLocalWidget"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"

mkdir -p "$(dirname "$WIDGET_BINARY")"
cp "$BUILD_WIDGET_BINARY" "$WIDGET_BINARY"
chmod +x "$WIDGET_BINARY"
cat >"$WIDGET_BUNDLE/Contents/Info.plist" <<WIDGET_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDisplayName</key>
  <string>米家本地</string>
  <key>CFBundleExecutable</key>
  <string>MijiaLocalWidget</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}.widget</string>
  <key>CFBundleName</key>
  <string>MijiaLocalWidget</string>
  <key>CFBundlePackageType</key>
  <string>XPC!</string>
  <key>MijiaAppGroupIdentifier</key>
  <string>${APP_GROUP_IDENTIFIER}</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.widgetkit-extension</string>
    <key>NSExtensionPrincipalClass</key>
    <string>MijiaLocalWidgetBundle</string>
  </dict>
</dict>
</plist>
WIDGET_PLIST

if [[ ! -x "$MIIO_ENV/bin/miiocli" ]]; then
  echo "missing bundled python-miio runtime: $MIIO_ENV" >&2
  exit 1
fi
mkdir -p "$MIIO_RUNTIME"
cp "$ROOT_DIR/Resources/miot-catalog.json.zlib" "$APP_RESOURCES/miot-catalog.json.zlib"
cp "$ROOT_DIR/Resources/mijia-desk-lamp.png" "$APP_RESOURCES/mijia-desk-lamp.png"
cp "$ROOT_DIR/Resources/mijia-smart-bulb.png" "$APP_RESOURCES/mijia-smart-bulb.png"
cp "$ROOT_DIR/Resources/mijia-desk-lamp-transparent.png" "$APP_RESOURCES/mijia-desk-lamp-transparent.png"
cp "$ROOT_DIR/Resources/mijia-smart-bulb-transparent.png" "$APP_RESOURCES/mijia-smart-bulb-transparent.png"
cp "$ROOT_DIR/Resources/mijia-smart-bulb-filament-mask.png" "$APP_RESOURCES/mijia-smart-bulb-filament-mask.png"
rm -rf "$APP_RESOURCES/LightEffects"
cp -R "$ROOT_DIR/Resources/LightEffects" "$APP_RESOURCES/LightEffects"
cp -R "$MIIO_ENV/lib/python3.9/site-packages" "$MIIO_RUNTIME/site-packages"
cp "$MIIO_ENV/bin/miiocli" "$MIIO_RUNTIME/miiocli"
cp "$ROOT_DIR/Resources/miiocli-run" "$MIIO_RUNTIME/miiocli-run"
cp "$ROOT_DIR/Resources/mihome-cloud-bridge.py" "$MIIO_RUNTIME/mihome-cloud-bridge.py"
cp "$ROOT_DIR/Resources/mihome-cloud-run" "$MIIO_RUNTIME/mihome-cloud-run"
cp "$ROOT_DIR/Resources/mihome-token-bridge.py" "$MIIO_RUNTIME/mihome-token-bridge.py"
cp "$ROOT_DIR/Resources/mihome-token-run" "$MIIO_RUNTIME/mihome-token-run"
chmod +x "$MIIO_RUNTIME/miiocli-run" "$MIIO_RUNTIME/mihome-cloud-run" "$MIIO_RUNTIME/mihome-token-run"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>用于连接米家云端服务读取和控制账号设备。</string>
  <key>MijiaAppGroupIdentifier</key>
  <string>${APP_GROUP_IDENTIFIER}</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>com.codex.MijiaLocal.control</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>mijialocal</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

if [[ -n "$APP_GROUP_IDENTIFIER" ]]; then
  APP_GROUP_ENTITLEMENT_BLOCK="  <key>com.apple.security.application-groups</key>\n  <array>\n    <string>${APP_GROUP_IDENTIFIER}</string>\n  </array>"
  WIDGET_GROUP_ENTITLEMENT_BLOCK="  <key>com.apple.security.application-groups</key>\n  <array>\n    <string>${APP_GROUP_IDENTIFIER}</string>\n  </array>"
  WIDGET_SANDBOX_ENTITLEMENT_BLOCK="  <key>com.apple.security.app-sandbox</key>\n  <true/>"
else
  APP_GROUP_ENTITLEMENT_BLOCK=""
  WIDGET_GROUP_ENTITLEMENT_BLOCK=""
  WIDGET_SANDBOX_ENTITLEMENT_BLOCK=""
  echo "warning: no Apple Team ID/signing identity; using local Application Support state for the widget" >&2
fi

cat >"$APP_ENTITLEMENTS" <<APP_ENTITLEMENTS_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
${APP_GROUP_ENTITLEMENT_BLOCK}
  <key>com.apple.security.network.client</key>
  <true/>
</dict>
</plist>
APP_ENTITLEMENTS_PLIST

cat >"$WIDGET_ENTITLEMENTS" <<WIDGET_ENTITLEMENTS_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
${WIDGET_SANDBOX_ENTITLEMENT_BLOCK}
${WIDGET_GROUP_ENTITLEMENT_BLOCK}
</dict>
</plist>
WIDGET_ENTITLEMENTS_PLIST

codesign --force --sign "$CODESIGN_IDENTITY" --entitlements "$WIDGET_ENTITLEMENTS" "$WIDGET_BUNDLE" >/dev/null
codesign --force --sign "$CODESIGN_IDENTITY" --entitlements "$APP_ENTITLEMENTS" "$APP_BUNDLE" >/dev/null

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

install_app() {
  local install_path="/Applications/${APP_NAME}.app"
  if [[ -e "$install_path" ]]; then
    local backup_path="/Users/macbook/.Trash/${APP_NAME}.previous.$(date +%Y%m%d-%H%M%S).app"
    /bin/mv "$install_path" "$backup_path"
  fi
  /usr/bin/ditto --rsrc --extattr "$APP_BUNDLE" "$install_path"
  /usr/bin/open -n "$install_path"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  --package|package)
    ;;
  --install|install)
    install_app
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--package|--install]" >&2
    exit 2
    ;;
esac
