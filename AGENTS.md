# AGENTS.md — Retyper

Local macOS keyboard-layout fixer (no text leaves the Mac; `ghbdtn` → `привет`, `en`/`ru`/`uk`) in plain Swift + AppKit + Carbon TIS. No Xcode project; `./build` compiles directly with `swiftc`.

A windowless edition with the same function, every setting a `retyper-cli` command and silent updates, is a separate repo (geragarazagh/retyper-cli, a copy of this source with window.swift, keyrow.swift and exceptions.swift cut out); a fix to core, detect, manual, cycle, tty, caps, learned, access or remote goes into both.

## Architecture

- `main.swift` — entry point, session `CGEventTap`, input-source observers, calls `runRetyperCLI`.
- `access.swift` — Accessibility given or taken away while the app runs: the tap is made anew at any change of the Accessibility list; on macOS 27 a fresh copy (`--has-access`) is asked, then the app starts itself again. Same file in retyper-cli.
- `cli.swift` — `retyper-cli` (`fix`, `exceptions list|add|remove`, `status`, `--version`, `--help`) with the `retyperAnswersForItself()` guard.
- `detect.swift` — 100k-word frequency + character n-gram `Detector`, `Layout` (`UCKeyTranslate`), structural code/URL/flag guards, back-sweep.
- `core.swift` — keystroke ring buffer (80 keys in RAM only), auto-fix replacement via `CGEventTapPostEvent`, `Exceptions` file (`~/Library/Application Support/Retyper/Exceptions.txt`, auto-reloaded on mtime change).
- `manual.swift`, `cycle.swift` — forced Retype key (default `⌥⌥`, changed in the window) and cycle through the installed languages (the other script's best reading first, then the rest by score, then back as typed), AX selection fallback.
- `caps.swift` — `capsSlip`: a word typed with Caps Lock on by accident («пРИВЕТ»), and `capsLockOff` (IOKit).
- `learned.swift` — a word retyped by hand twice to the same reading is learned (`jr → ок` lines in Exceptions.txt). Test: `tests/learned-words`.
- `remote.swift` — remote desktops and virtual machines, by bundle id: while one is in front the keys pass untouched. No setting.
- `tty.swift` — terminal password-prompt (`ECHO` off + `ICANON` on) and busy-tty guard across macOS terminals.
- `updates.swift` — Sparkle 2.10.1 updater (daily check, installs only on a click).
- `exceptions.swift`, `keyrow.swift`, `window.swift` — Settings & Exceptions UI.
- `data/{en,ru,uk}.{words,ngram}` — language models packed with LZFSE into `Contents/Resources/data/`.

## Build & Test

- `tests/typing` — the core on a made-up editor and keyboard (needs ABC, Russian and Ukrainian-PC enabled; types nothing on the Mac). It replaces everything that leaves the process, so the order of real keys, the permission and the windows still need a test machine.
- `./build` — builds ad-hoc signed `Retyper.app` (`-target arm64-apple-macos13.0`). Works with Xcode Command Line Tools alone (falls back to `iconutil`). Full Xcode is used for `Assets.car` (required when `SIGN_ID` is set).
- `TRACE=1 ./build` — diagnostic build logging decisions to stderr (never signed with Developer ID).

## Invariants

- **Privacy**: never logs keystrokes; keeps only `Exceptions.txt` and its defaults (`com.geragaraza.sourcekey`); where an app gives no selection through Accessibility it copies it with ⌘C and puts the clipboard back; skips Secure Input and terminal password prompts.
- **Bundle ID**: stays `com.geragaraza.sourcekey` (historical name) so macOS preserves Accessibility grants across updates.
- **Customizing locally**: edit source, run `./build`, replace `/Applications/Retyper.app`. Ad-hoc re-signing requires re-granting Accessibility.
