#!/usr/bin/env bash
set -euo pipefail

APP_NAME="WritingPolish"
INSTALL_APP="/Applications/$APP_NAME.app"
DIST_APP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/dist/$APP_NAME.app"

echo "WritingPolish permission doctor"
echo

for app in "$INSTALL_APP" "$DIST_APP"; do
  if [[ -d "$app" ]]; then
    echo "== $app"
    if codesign -dv "$app" 2>&1 | sed -n 's/^Executable=//p; s/^Identifier=//p; s/^Signature=//p; s/^TeamIdentifier=//p'; then
      true
    fi
    echo
  fi
done

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  echo "running from: $(ps -p "$(pgrep -x "$APP_NAME" | head -n 1)" -o command=)"
else
  echo "WritingPolish is not running."
fi

echo
echo "If permissions keep resetting after rebuild:"
echo "1. Quit WritingPolish."
echo "2. System Settings > Privacy & Security > Accessibility and Input Monitoring."
echo "3. Remove every WritingPolish entry, especially old dist/ copies."
echo "4. Run: ./script/build_and_run.sh"
echo "5. Grant permissions only to /Applications/WritingPolish.app"
echo
echo "Stable signing avoids repeat prompts. Current identities:"
security find-identity -v -p codesigning 2>/dev/null || true
