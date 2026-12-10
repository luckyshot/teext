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

Open, save, undo/redo, find, word wrap and adjustable font size. Font size and word wrap are remembered. Files with Windows (CRLF) line endings keep them when saved.

| Action | macOS | Linux |
|---|---|---|
| New window | ⌘N | Ctrl+N |
| Open | ⌘O | Ctrl+O |
| Save / Save as | ⌘S / ⇧⌘S | Ctrl+S / Ctrl+Shift+S |
| Undo / Redo | ⌘Z / ⇧⌘Z | Ctrl+Z / Ctrl+Shift+Z |
| Find / next / previous | ⌘F / ⌘G / ⇧⌘G | Ctrl+F / Ctrl+G / Ctrl+Shift+G |
| Find and replace | ⌥⌘F | not available |
| Bigger / smaller / default text | ⌘+ / ⌘- / ⌘0 | Ctrl++ / Ctrl+- / Ctrl+0 |
| Toggle word wrap | View menu | Ctrl+R |

On Linux there is no menu bar: everything is a keyboard shortcut. You can also open a file from the terminal with `teext notes.txt`.

macOS detects other text encodings and preserves them. The Linux version opens UTF-8 files only.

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
