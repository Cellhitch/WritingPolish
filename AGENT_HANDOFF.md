# WritingPolish Agent Handoff

## Purpose

WritingPolish is a macOS menu-bar helper app for improving English writing inside other apps.

The intended workflow:

1. The user selects text in an input box or editor in another app.
2. A small floating sparkle button appears near the cursor.
3. Clicking the button sends the selected text to an OpenAI-compatible LLM API.
4. The popup shows two improved sentence suggestions.
5. The user can replace the selected text or copy a suggestion.

The app is designed to work across apps such as TextEdit, Outlook, Firefox, and Chrome web editors.

## Current State

- App name: `WritingPolish`
- Source folder: `/Users/hitch.xie/Documents/New project/WritingPolish`
- Installed app: `/Applications/WritingPolish.app`
- GitHub repo: `https://github.com/Cellhitch/WritingPolish`
- Bundle identifier: `com.hitch.WritingPolish`
- Project type: Swift Package Manager macOS app
- UI mode: accessory/menu-bar app using `LSUIElement`

## User-Facing Features

- Global selected-text detection using macOS Accessibility APIs.
- Floating sparkle button shown after text selection.
- Two independent prompt windows in Settings, one per suggestion.
- Settings for:
  - API endpoint
  - model name
  - API key
  - prompt 1
  - prompt 2
- API key is stored in Keychain.
- Supports OpenAI-compatible APIs, including DeepSeek.
- Suggestion popup dynamically adjusts for longer text and uses scrolling when needed.
- Replace and Copy buttons are available for each suggestion.

## Important Permissions

The app may require these macOS permissions:

- Accessibility
- Input Monitoring
- Automation permission for Google Chrome when replacing text inside Chrome web editors

If the app is rebuilt or re-signed ad hoc, macOS may ask for permissions again because the binary identity can change.

## Important Files

- `Sources/WritingPolish/AppDelegate.swift`
  - App lifecycle, menu bar, settings, selection handling, LLM request flow, replacement action.

- `Sources/WritingPolish/Services/SelectionMonitor.swift`
  - Detects selected text globally.
  - Uses Accessibility first.
  - Includes Chrome/Chromium JavaScript and clipboard fallback for web editors.

- `Sources/WritingPolish/Services/TextReplacementService.swift`
  - Replaces selected text.
  - Uses direct Accessibility replacement first.
  - Uses Chrome JavaScript fallback for active web editors.
  - Uses paste fallback where needed.

- `Sources/WritingPolish/Services/LLMClient.swift`
  - Sends OpenAI-compatible chat completion requests.
  - Handles DeepSeek-specific options.
  - Parses JSON suggestions robustly.
  - Rejects incomplete or malformed JSON fragments.

- `Sources/WritingPolish/Views/SuggestionsPanelView.swift`
  - Suggestion popup UI.
  - Handles wrapping, scrolling, and Replace/Copy buttons.

- `Sources/WritingPolish/Controllers/SuggestionsPanelController.swift`
  - Calculates popup size and screen placement.

- `Sources/WritingPolish/Views/SettingsView.swift`
  - API settings and two prompt editors.

- `Sources/WritingPolish/Views/FloatingButtonView.swift`
  - Floating sparkle trigger button.

- `script/build_and_run.sh`
  - Builds, stages, signs, and launches the app from `dist/WritingPolish.app`.

- `script/generate_app_icon.swift`
  - Generates the deterministic app icon.

- `Resources/AppIcon.icns`
  - Bundle icon.

## Build And Run

From the project folder:

```bash
cd "/Users/hitch.xie/Documents/New project/WritingPolish"
./script/build_and_run.sh
```

This builds the Swift package, stages the app at `dist/WritingPolish.app`, signs it, and launches it.

## Install To Applications

After building:

```bash
pkill -x WritingPolish
cp -R "/Users/hitch.xie/Documents/New project/WritingPolish/dist/WritingPolish.app/Contents" "/Applications/WritingPolish.app/"
touch "/Applications/WritingPolish.app"
open -n "/Applications/WritingPolish.app"
```

## Logs

Useful log command:

```bash
log show --last 5m --info --style compact --predicate 'subsystem == "com.hitch.WritingPolish"'
```

Useful categories:

- `selection`
- `replacement`
- `llm`

## Known Behavior And Caveats

- TextEdit replacement works through standard Accessibility APIs.
- Outlook replacement works after focus/activation handling.
- Firefox selection and replacement generally work through Accessibility.
- Chrome web editors need special handling:
  - Selection detection may require JavaScript fallback.
  - Replacement inside web editors uses JavaScript fallback.
  - Automation permission for Chrome must be allowed.
- Chrome address bar selection is not the same as webpage editor selection.
- Long LLM replies must be valid JSON. The app expects two suggestion strings.
- If the LLM returns truncated JSON, the app should show an error instead of showing fragments like `{` or `"suggestions": [`.

## LLM Request Shape

The app expects an OpenAI-compatible chat completions endpoint.

Expected response content should be JSON with two suggestions, conceptually:

```json
{
  "suggestions": [
    "First improved sentence.",
    "Second improved sentence."
  ]
}
```

DeepSeek support includes:

- normalized `/chat/completions` endpoint handling
- `thinking: disabled`
- `response_format: json_object`

## GitHub Notes

The repo was uploaded as a private GitHub repository:

```text
https://github.com/Cellhitch/WritingPolish
```

The local source folder is inside another parent git working tree and is not itself the clean GitHub checkout. Be careful not to commit unrelated files from `/Users/hitch.xie/Documents/New project`.

If GitHub CLI auth is needed, the normal `~/.config` path may be root-owned. Previous GitHub commands used:

```bash
GH_CONFIG_DIR=/private/tmp/gh-config-writingpolish
```

## Security Notes

- Do not expose or log API keys.
- Do not inspect browser cookies, local storage, saved passwords, or password-manager fields.
- Keep Chrome Automation use limited to active editor selection/replacement behavior.

