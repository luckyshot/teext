<img src="assets/teext.png" width="128" height="128" alt="Teext icon" align="right">

# Teext

[![Build](https://github.com/luckyshot/teext/actions/workflows/build.yml/badge.svg)](https://github.com/luckyshot/teext/actions/workflows/build.yml)

**A tiny plain-text editor that opens instantly.** The simplicity of the classic Notepad, native on macOS and Linux.

- **Fast.** Written in C and Objective-C against the system toolkits (AppKit and GTK 3). No Electron, no web view, no runtime.
- **Small.** The macOS app is about 120 KB, with both Apple Silicon and Intel code.
- **Plain.** Text goes in, text comes out. No formatting, plugins, accounts, telemetry or network access.

## Download

Get the latest version from [Releases](https://github.com/luckyshot/teext/releases/latest).

| Platform | File | Install |
|---|---|---|
| macOS 11 or later (Apple Silicon and Intel) | `Teext_*_universal.dmg` | Open it and drag Teext to Applications |
| Ubuntu 22.04 or later (x86_64) | `teext_*_amd64.deb` | `sudo apt install ./teext_*_amd64.deb` |
| Arch Linux (x86_64) | `teext-*.pkg.tar.zst` | `sudo pacman -U teext-*.pkg.tar.zst` |

The macOS app is not notarized by Apple. If macOS blocks it, follow [Apple's instructions for opening an app you trust](https://support.apple.com/en-us/102445).

## Open files with Teext

- **macOS:** with Teext in Applications, right-click a file and choose **Open With → Teext**. To make it the default for a file type, choose **Get Info**, pick Teext under **Open with**, then click **Change All**.
- **Linux:** after installing a package, right-click a text file and choose Teext under **Open With**.

On macOS, Teext keeps running after you close its last window, so the next file opens even faster. Press ⌘Q to quit it completely.

## Features

Open, save, undo/redo, find, word wrap and adjustable font size. Font size and word wrap are remembered. Pressing Return keeps the current line's indentation. Files with Windows (CRLF) line endings keep them when saved.

On macOS there's also Open Recent, tabs, Go to Line, and new windows open at the size you last used.

| Action | macOS | Linux |
|---|---|---|
| New window | ⌘N | Ctrl+N |
| New tab | ⌘T | not available |
| Open | ⌘O | Ctrl+O |
| Save / Save as | ⌘S / ⇧⌘S | Ctrl+S / Ctrl+Shift+S |
| Undo / Redo | ⌘Z / ⇧⌘Z | Ctrl+Z / Ctrl+Shift+Z |
| Find / next / previous | ⌘F / ⌘G / ⇧⌘G | Ctrl+F / Ctrl+G / Ctrl+Shift+G |
| Find and replace | ⌥⌘F | not available |
| Go to line | ⌘L | not available |
| Bigger / smaller / default text | ⌘+ / ⌘- / ⌘0 | Ctrl++ / Ctrl+- / Ctrl+0 |
| Toggle word wrap | View menu | Ctrl+R |

On Linux there is no menu bar: everything is a keyboard shortcut. You can also open a file from the terminal with `teext notes.txt`.

macOS detects other text encodings and preserves them. The Linux version opens UTF-8 files only.

## Teext and TextEdit

TextEdit comes with every Mac and does much more than Teext. Teext is for when you only want plain text and want it now.

### Speed

Time from opening a file until its window is on screen, measured the same way for both apps (median of 7 cold launches). Memory is the app's own footprint, as Activity Monitor shows it.

| | Teext | TextEdit |
|---|---:|---:|
| Open a 1 KB file | 379 ms | 414 ms |
| Open a 5 MB file | 385 ms | 454 ms |
| Open a 50 MB file | 479 ms | 660 ms |
| Memory with a 1 KB file open | 28 MB | 28 MB |
| Memory with a 5 MB file open | 33 MB | 35 MB |
| Memory with a 50 MB file open | 80 MB | 78 MB |
| App size on disk | 384 KB | 904 KB |

Measured on an Apple M5 with macOS 27.2, Teext 0.1.0 plus unreleased changes. Most of a launch is macOS loading its own frameworks, which both apps share, so the gap is widest with big files. Teext also stays running after its last window closes, so opening the next file skips the launch entirely. Run `swift scripts/benchmark-macos.swift` to measure on your Mac.

### Features

| | Teext | TextEdit |
|---|:---:|:---:|
| Plain-text editing | ✓ | ✓ |
| Opens new documents as plain text | ✓ | Rich text unless changed in Settings |
| Monospaced font | ✓ | Plain-text mode only |
| Find and replace, undo, word wrap, text size, print | ✓ | ✓ |
| Keeps a file's text encoding | ✓ | ✓ |
| Rich text, fonts, colors, images and tables | | ✓ |
| Word, RTF, HTML and OpenDocument files | | ✓ |
| Spell check | | ✓ |
| Autosave and version history | No: nothing changes on disk until you save | ✓ |
| iCloud Drive integration | | ✓ |
| Linux version | ✓ | |

## Build from source

**macOS** needs the Xcode Command Line Tools (`xcode-select --install`):

```bash
make
make install   # copies Teext.app to /Applications
```

**Ubuntu** needs `sudo apt install build-essential pkg-config libgtk-3-dev`.
**Arch** needs `sudo pacman -S base-devel gtk3`.

```bash
make
make install   # installs to ~/.local
```

## Project layout

| Path | Contents |
|---|---|
| `macos/main.m` | The macOS app |
| `linux/main.c` | The Linux app |
| `packaging/` | Debian and Arch package definitions |
| `scripts/smoke-linux.sh` | End-to-end test run in CI against the installed Linux packages |

## Releasing

Every push builds and tests all three packages. To publish a release, add an entry to [CHANGELOG.md](CHANGELOG.md), then push a version tag:

```bash
git tag v0.1.0
git push origin v0.1.0
```

## License

[MIT](LICENSE)
