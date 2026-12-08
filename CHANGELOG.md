# Changelog

## 1.1.2

- Safer tray handling: Omahex now reads the tray's hidden list again right before changing it, and never writes when that list couldn't be read (a timeout, the file caught mid-write, no tray on the bar). Before, a failed read could replace every other hidden tray item with just Hex. A missing list counts as empty only when the tray itself answers.
- Right-to-left languages: labels, rows and the vocabulary chevrons follow the reading direction.
- Lighter polling: Hex's status is read every 15 seconds while the panel is closed (was 4), and three times less often while Hex isn't running.
- Model sizes use your language's number format, and model details are whole translatable strings.

## 1.1.1

Found by testing against a real Hex (3.5.2) on Omarchy:

- Launch at login works where Hex starts through its `hex.service` user unit, as the Omarchy package sets it up. Hex refuses to change that itself, so Omahex enables or disables the unit (`systemctl --user`, no password), and turning it back on restores the same setup instead of adding Hex's own autostart file.
- A separator above the "new version available" line.

## 1.1.0

- A smaller panel: the choice settings (shortcut, indicator, other audio, sound theme, vocabulary boost, history) fold behind one "6 more settings…" row, with your shortcuts and where Hex runs inside it. `s` unfolds them.
- The vocabulary moved to a page of its own, opened from its row or with `v`; Esc goes back.
- The State and Model lines are gone: the header already says both.

## 1.0.0

First release.

- Bar icon: a microphone, dimmed while Hex isn't running and in the urgent color while it listens or transcribes. Left click opens the panel, right click starts or finishes a dictation, middle click refreshes.
- Panel: what Hex is doing, its model, language, backend and shortcuts; start, quit and restart; dictate, cancel and paste the last dictation.
- Models: switch among installed models; downloading more happens in Hex's own window.
- Settings: five switches (sounds, pause media, double tap, free the microphone, wired microphone) and six choices (shortcut mode, indicator, other audio, sound theme, vocabulary boost, history).
- Vocabulary: add and remove terms.
- System: Launch at Login, Hex's tray icon, logs in a terminal, restart.
- Hex's own tray icon is hidden once by default, through the system tray's hidden list, and can be shown again from the panel.
- Commands for scripts and key bindings, and a `demo` command for screenshots.
- English and Portuguese.
