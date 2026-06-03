# WritingPolish

WritingPolish is a macOS menu-bar utility that detects selected text in other apps and asks an OpenAI-compatible LLM for two improved English versions.

## Features

- Shows a small floating sparkle button near selected text.
- Requests two configurable writing-improvement suggestions from an OpenAI-compatible LLM.
- Stores the LLM API key in macOS Keychain.
- Replaces selected text directly where supported.
- Supports Chrome web editors with an Automation fallback for textareas, contenteditable fields, and Quill editors.
- Includes a generated macOS app icon.

## Run

```bash
./script/build_and_run.sh
```

The first launch asks for Accessibility and Input Monitoring permission. Add your API endpoint, model, API key, and prompt settings from the menu-bar item's Settings window.

## Notes

- The default endpoint is `https://api.openai.com/v1/chat/completions`.
- The model field is editable and can point at an OpenAI-compatible provider.
- Chrome web-editor replacement requires allowing WritingPolish to control Google Chrome when macOS prompts.
- Some apps, password fields, web views, and secure inputs may not expose selected text or allow replacement.
