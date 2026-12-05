# grab-select

Read the current text selection from whatever macOS app is frontmost — designed for global hotkeys and shell workflows.

`grab-select` tries macOS Accessibility (`kAXSelectedText`) first so native apps are read instantaneously without touching your clipboard, and falls back to a synthesized `⌘C` with full pasteboard save/restore only when Accessibility can't answer (e.g., web content and Electron apps).

## Install

### Homebrew (recommended)

```bash
brew install heyalchang/tap/grab-select
```

Prebuilt universal (`arm64` + `x86_64`) binary, signed with Developer ID and notarized. Requires macOS 14 (Sonoma) or later.

### From source

Requires Swift 6 (Xcode 16+ or Command Line Tools) on macOS 14+:

```bash
git clone https://github.com/heyalchang/grab-select.git
cd grab-select
make install                  # installs to ~/.local/bin/grab-select (ad-hoc signed)
```

To install to a custom prefix or sign with your own certificate:

```bash
make install PREFIX=/usr/local SIGN_IDENTITY="Apple Development: Your Name (TEAMID)"
```

## Accessibility Permission

Reading `kAXSelectedText` and synthesizing `⌘C` both require macOS **Accessibility** permission:

> **System Settings → Privacy & Security → Accessibility**

Grant permission to whichever process triggers `grab-select` (for example, your terminal, Keyboard Maestro Engine, Raycast, or Hammerspoon — or `grab-select` itself if invoked directly).

- **Homebrew releases** are signed with a consistent Developer ID certificate so Accessibility grants survive upgrades.
- **Ad-hoc local builds** change their code signature on every rebuild, requiring Accessibility to be re-granted after rebuilding.

Without Accessibility trust, both the AX and `⌘C` paths are skipped (behaving as "nothing freshly selected"): default mode falls back to the clipboard, `--strict` returns nothing, and one diagnostic line is printed to `stderr`:

```text
grab-select: not Accessibility-trusted (System Settings → Privacy & Security → Accessibility)
```

## Usage

`grab-select` prints the captured text to `stdout` with **no trailing newline**.

```bash
grab-select                  # selection-or-clipboard: fresh AX/⌘C grab if any, else clipboard text
grab-select --strict         # freshly grabbed selection only; never falls back to existing clipboard
grab-select --json           # print a single JSON object with metadata
grab-select --ax-only        # Accessibility only; never synthesize ⌘C
grab-select --version        # print version
grab-select --help           # print usage
```

Flags compose (for example, `grab-select --strict --json`).

### Exit codes

| Code | Meaning |
| ---: | --- |
| `0` | Text found and printed |
| `1` | Nothing found (nothing selected, and clipboard is empty or `--strict` was passed) |
| `2` | Unknown flag / invalid usage |

### JSON output (`--json`)

```json
{"app":"Safari","bundle_id":"com.apple.Safari","method":"ax","source":"selection","text":"selected text"}
```

- `source`: `"selection"` | `"clipboard"` | `"none"`
- `method`: `"ax"` | `"cmd-c"` | `"clipboard"` | `"none"`
- `app` / `bundle_id`: the frontmost app at invocation, captured before any `⌘C`
- When `source` is `"none"`, `--json` still prints the JSON object and exits with code `1`.

## How It Works

1. **AX first (clipboard-silent).** Queries `kAXSelectedText` on the system-wide focused element, distinguishing three outcomes:
   - **Non-empty text** → return immediately (clipboard untouched; zero clipboard-manager history pollution).
   - **Authoritative empty** → stop; nothing is selected. To avoid "lying empty" Electron/terminal views that return `""` with `.success` on non-text container elements, empty is trusted only when the focused element has a text role (`AXTextArea`, `AXTextField`, `AXComboBox`, `AXSearchField`, `AXWebArea`) **and** exposes `kAXSelectedTextRange`.
   - **Unsupported / untrusted empty** → fall through to `⌘C` (unless `--ax-only`).
2. **`⌘C` fallback (only when AX is blind).**
   - Snapshots **all** pasteboard items and data types (so copied images/files survive the round-trip; lazy file promises excepted).
   - Writes a unique sentinel string and records `NSPasteboard.changeCount`.
   - Posts `⌘C` from a **private** `CGEventSource` (`.privateState`) so physically held hotkey modifiers (such as `⌥` during an `⌥⌘` shortcut) don't fold into the event and turn `⌘C` into `⌥⌘C`.
   - Polls `changeCount` (up to ~256 ms) instead of sleeping a fixed duration, reads the result, and restores the saved pasteboard in `defer`.

### Known edge cases

- **Editors with empty-selection copy:** VS Code and JetBrains IDEs copy the current line on `⌘C` when nothing is selected (`editor.emptySelectionClipboard`), so the `⌘C` fallback returns that line.
- **Apps that ignore synthesized `⌘C`:** Some custom terminal/canvas apps ignore synthetic `CGEvent` keystrokes entirely; in those apps, default mode still works if the app autocopies selections to the clipboard.

## Development & Release

```bash
make test                    # run unit tests (swift test)
make release                 # build release binary
```

To build, sign, notarize, and package a universal release tarball locally:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="your-notary-profile" \
make dist
```

## License

MIT — see [LICENSE](LICENSE).
