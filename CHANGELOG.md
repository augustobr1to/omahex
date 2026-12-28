# Changelog

## 1.1.5

Marketplace review:

- Omahex no longer hides Hex's tray icon automatically on first run. The Tray icon tile hides or shows it when you click it, so Omahex only touches the tray's hidden list on your explicit action. The `hideHexTray` and `trayManaged` settings are gone.

## 1.1.4

Marketplace review: hiding the Hex tray icon could overwrite a tray change saved meanwhile.

- The Omarchy shell can only replace the tray's whole `hidden` list, so Omahex now changes it as a compare-and-swap: it reads the list, reads it again right before writing and writes only if nothing changed, then reads it back to confirm. A list that changed before the write is left alone ("The tray changed meanwhile; try again"); one that isn't what was written afterwards is reported, never rewritten.
- The automatic first-run hide uses the same steps, at most once a session, and gives up quietly on a conflict or a failed read.
- When Hex is already where it was asked to be, nothing is written.
- The README says what this can't rule out: a change saved in the instant between the last read and the write.

## 1.1.3

From a security re-review:

- The automatic tray hide is tried once per session. Before, a write that kept failing (the shell not answering, say) was retried in a loop.
- The tray's hidden list is written back exactly as read, with only `hex` added or removed. A list Omahex couldn't write back unchanged (a non-string entry, a very long entry, a very long list) is left alone instead of being trimmed.
- Launch at Login only goes through `hex.service` where that unit is how Hex starts now, or to re-enable a unit Omahex itself disabled. Elsewhere `hex launch-at-login` decides, so Hex can't end up starting twice.
- If saving Omahex's own settings fails, the tray choice still holds for the session, and the failure is logged.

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
