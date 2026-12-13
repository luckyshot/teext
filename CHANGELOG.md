# Changelog

## 0.1.5 (2026-12-13)

- macOS: the File menu no longer shows Open Recent twice
- macOS: Go to Line counts lines correctly in files with old Mac (CR) line breaks
- Linux: Ctrl+Z undoes a word at a time instead of one character
- Linux: Return takes the indentation of the line where the selection starts
- Linux: shortcuts work with non-Latin keyboard layouts
- Linux: less work per keystroke

## 0.1.4 (2026-12-11)

- Linux: find and replace (Ctrl+H), with Replace All undone in one step

## 0.1.3 (2026-12-11)

- Pasting text with Windows line endings into a Windows-style file no longer adds stray characters when saved
- Linux: Return confirms text being composed with an input method instead of starting a new line

## 0.1.2 (2026-12-11)

- Return keeps the current line's indentation
- macOS: Open Recent menu
- macOS: tabs (File → New Tab, ⌘T) and tab commands in the Window menu
- macOS: Go to Line (⌘L)
- macOS: new windows open at the size you last used

## 0.1.1 (2026-12-11)

- macOS: UTF-8 files that start with a byte-order mark keep it when saved

## 0.1.0 (2026-12-11)

First release.

- Plain-text editing on macOS and Linux
- Open, save, undo/redo and find
- "Open With" support from the file manager
- Adjustable font size and word wrap
- App icon
- Opens big files quickly and with little memory on macOS (a 50 MB file opens in under half a second)
- macOS universal `.dmg`, Ubuntu `.deb` and Arch package
