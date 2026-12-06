<p align="center">
  <img src="Resources/AppIcon-preview.png" alt="WritingPolish App Icon" width="120" />
</p>

<h1 align="center">WritingPolish</h1>

<p align="center">
  A lightweight macOS menu-bar writing assistant that detects selected text in any app and shows Redline tracked-change suggestions powered by an OpenAI-compatible LLM.
</p>

---

## Preview

### Floating Selection Bar
Select text in Mail, Outlook, Chrome, TextEdit, or other macOS apps to summon the floating action bar (**Polish**, **Quick**, **Ask…**, and a configurable **1-click action**).

<p align="center">
  <img src="docs/images/preview-floating-bar.png" alt="Floating selection bar preview" width="640" />
</p>

### Redline Tracked Changes (Light & Dark Mode)
Review inline word-level diffs in warm paper (Light) or warm charcoal (Dark), switch between two configurable options or API profiles, and apply with **Accept & replace** or **Copy**.

<table>
  <tr>
    <td align="center">
      <img src="docs/images/preview-redline-light.png" alt="Redline tracked changes — Light mode" width="420" />
    </td>
    <td align="center">
      <img src="docs/images/preview-redline-dark.png" alt="Redline tracked changes — Dark mode" width="420" />
    </td>
  </tr>
</table>

### Custom Instructions
Ask for any rewrite on the fly (e.g., warmer tone, shorter summary, translation) without leaving your current window.

<p align="center">
  <img src="docs/images/preview-custom-instruction.png" alt="Custom instruction mode preview" width="460" />
</p>

---

## Features

- **Floating action bar** near selected text: **Polish**, **Quick** (instant replace), **Ask…** (custom instruction), and a customizable **1-click button** (default: *Translate & Explain*).
- **Redline tracked-change diff view** with automatic Light and Dark mode support.
- **Two configurable LLM API profiles** (OpenAI, DeepSeek, or any OpenAI-compatible endpoint) with a 1-click API switcher in the panel header.
- **macOS Keychain storage** for API keys — keys are never written to plain-text config files.
- **Direct text replacement** across native macOS apps, Outlook, and Chrome web editors (with Automation fallback for textareas, `contenteditable`, and Quill editors).
- **Optional local token usage logging** that can be toggled on/off in Settings.

## Requirements

- macOS 13.0 or later
- Swift toolchain (Xcode or Xcode Command Line Tools)
- An API key for OpenAI, DeepSeek, or any OpenAI-compatible chat completions provider

## Build & Run

```bash
./script/build_and_run.sh
```

On first launch, macOS will prompt for **Accessibility** and **Input Monitoring** permissions. Open **Settings** from the menu-bar icon to configure your API endpoint, model, API key, and prompts.

## Notes

- Default endpoints are `https://api.openai.com/v1/chat/completions` (Profile 1) and `https://api.deepseek.com/v1/chat/completions` (Profile 2).
- Chrome web-editor replacement requires granting Automation permission for Google Chrome when prompted.
- Password fields, secure inputs, and some sandboxed web views intentionally restrict text selection and replacement.
