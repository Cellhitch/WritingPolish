#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="WritingPolish"
BUNDLE_ID="com.hitch.WritingPolish"
MIN_SYSTEM_VERSION="13.0"

INSTALL_APP="/Applications/$APP_NAME.app"

resolve_sign_identity() {
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    echo "$CODESIGN_IDENTITY"
    return
  fi

  local identity
  while IFS= read -r identity; do
    case "$identity" in
      "WritingPolish Dev"|"Developer ID Application:"*|"Apple Development:"*)
        echo "$identity"
        return
        ;;
    esac
  done < <(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/^[[:space:]]*[0-9]*)[[:space:]]*[0-9A-F]*[[:space:]]*"\(.*\)"/\1/p')

  local first_identity
  first_identity="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/^[[:space:]]*[0-9]*)[[:space:]]*[0-9A-F]*[[:space:]]*"\(.*\)"/\1/p' | head -n 1 || true)"
  if [[ -n "$first_identity" ]]; then
    echo "$first_identity"
    return
  fi

  echo "-"
}

install_app_bundle() {
  mkdir -p "$(dirname "$INSTALL_APP")"
  rm -rf "$INSTALL_APP"
  /usr/bin/ditto "$APP_BUNDLE" "$INSTALL_APP"
  codesign --force --deep --sign "$SIGN_IDENTITY" "$INSTALL_APP" >/dev/null
  /usr/bin/touch "$INSTALL_APP"
}

describe_signature() {
  codesign -dv --verbose=2 "$1" 2>&1 | awk -F= '/^Identifier=|^Signature=|^TeamIdentifier=|^Authority=/ {print}'
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
APP_ICON="$ROOT_DIR/Resources/AppIcon.icns"
SWIFT_FLAGS=(
  --disable-sandbox
  --cache-path "$ROOT_DIR/.build/cache"
  --config-path "$ROOT_DIR/.build/config"
  --security-path "$ROOT_DIR/.build/security"
  --manifest-cache local
)

export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-module-cache"

cd "$ROOT_DIR"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

swift build "${SWIFT_FLAGS[@]}"
BUILD_BINARY="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/$APP_NAME"

mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"

if [[ -f "$APP_ICON" ]]; then
  cp "$APP_ICON" "$APP_RESOURCES/AppIcon.icns"
fi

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
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>WritingPolish needs permission to read and replace selected text in Chrome web editors.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key>
      <dict>
        <key>default</key>
        <string>WritingPolish Improve</string>
      </dict>
      <key>NSMessage</key>
      <string>improveSelectionService</string>
      <key>NSPortName</key>
      <string>WritingPolish</string>
      <key>NSSendTypes</key>
      <array>
        <string>NSStringPboardType</string>
        <string>public.utf8-plain-text</string>
        <string>public.plain-text</string>
      </array>
    </dict>
    <dict>
      <key>NSMenuItem</key>
      <dict>
        <key>default</key>
        <string>WritingPolish Quick Replace</string>
      </dict>
      <key>NSMessage</key>
      <string>quickReplaceSelectionService</string>
      <key>NSPortName</key>
      <string>WritingPolish</string>
      <key>NSSendTypes</key>
      <array>
        <string>NSStringPboardType</string>
        <string>public.utf8-plain-text</string>
        <string>public.plain-text</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Privacy permissions are tied to the app's code signature. Ad-hoc signing resets grants
# after every rebuild. Prefer any stable codesigning identity on this Mac.
SIGN_IDENTITY="$(resolve_sign_identity)"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "warning: using ad-hoc signing; macOS privacy permissions may reset after rebuilds." >&2
  echo "warning: create a Keychain 'Code Signing' certificate named 'WritingPolish Dev', or set CODESIGN_IDENTITY." >&2
else
  echo "signing with: $SIGN_IDENTITY"
fi

codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE" >/dev/null
/usr/bin/touch "$APP_BUNDLE"
install_app_bundle
sleep 0.2

# Refresh Launch Services so right-click Services appear after install.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_APP" >/dev/null 2>&1 || true

# Force-enable WritingPolish items in the Services / context menu.
enable_service_menu_item() {
  local title="$1"
  local message="$2"
  local key="/Applications/WritingPolish.app - ${title} - ${message}"
  /usr/bin/defaults write pbs NSServicesStatus -dict-add "$key" '{ enabled_context_menu = 1; enabled_services_menu = 1; }' 2>/dev/null || true
}
enable_service_menu_item "WritingPolish Improve" "improveSelectionService"
enable_service_menu_item "WritingPolish Quick Replace" "quickReplaceSelectionService"
/System/Library/CoreServices/pbs -flush >/dev/null 2>&1 || true

echo "installed: $INSTALL_APP"
describe_signature "$INSTALL_APP" || true
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "tip: remove duplicate WritingPolish entries in System Settings > Privacy, then grant once for $INSTALL_APP only."
fi

INSTALL_BINARY="$INSTALL_APP/Contents/MacOS/$APP_NAME"

open_app() {
  # If a dev API key is set, launch the installed binary directly so the env var is inherited.
  if [[ -n "${WRITING_POLISH_API_KEY:-}" ]]; then
    echo "dev: launching with WRITING_POLISH_API_KEY from environment"
    "$INSTALL_BINARY" &
  else
    /usr/bin/open -n "$INSTALL_APP" || {
      sleep 1
      /usr/bin/open -n "$INSTALL_APP"
    }
  fi
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$INSTALL_BINARY"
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
    pgrep -x "$APP_NAME" >/dev/null 2>&1 \
      || osascript -e "application \"$APP_NAME\" is running" | grep -q true
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
