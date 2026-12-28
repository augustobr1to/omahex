# Omahex

[![CI](https://github.com/augustobr1to/omahex/actions/workflows/ci.yml/badge.svg)](https://github.com/augustobr1to/omahex/actions/workflows/ci.yml)

[Hex](https://github.com/anomalyco/hex) voice dictation in the [Omarchy](https://omarchy.org) bar, with Hex's own tray icon out of the way.

<img src="preview.png" alt="The Omahex panel: Hex idle with its installed models, dictation switches, folded settings, the vocabulary row, and system tiles" width="420">

The picture uses the built-in demo data, not a real setup.

- **Bar icon**: a microphone, dimmed while Hex isn't running, and in the urgent color while it listens or transcribes. Left click opens the panel, right click starts or finishes a dictation (as Hex's shortcut would), middle click refreshes.
- **Header**: what Hex is doing and with which model, and four buttons: paste the last dictation, open the Hex window, dictate, and start or quit Hex.
- **Status**: state (idle, listening, transcribing), model and language, where it runs (CPU, Vulkan…), your shortcuts, and whether an update is waiting.
- **Model**: switch among the models you have installed (`hex model use`, which never downloads). Downloading another opens Hex's own model picker.
- **Dictation**: switches for sounds, pausing browser media, double-tap lock, freeing the microphone between dictations, and preferring a wired microphone; and choices for the shortcut mode, the indicator, what other audio does, the sound theme, the vocabulary boost and how long history is kept. The choices stay folded behind one "6 more settings…" row (`s`) that unfolds them with your shortcuts and where Hex runs; left and right change a choice.
- **Vocabulary**: a page of its own (`v`, or the Vocabulary row): the terms Hex should spell your way, with their "sounds like" spellings; add one from the field, remove one with its button. Esc goes back.
- **System**: Launch at Login, Hex's tray icon, Hex's log in a terminal, and restart. Where Hex starts through its `hex.service` user unit (the Omarchy package), Launch at Login enables or disables that unit with `systemctl --user`, since Hex won't change it itself.

## Hex's tray icon

Omahex stands in for Hex's tray icon, so by default it hides it. Hex can hide its own icon only on macOS, so Omahex uses the Omarchy system tray's own list of hidden items, the same one the tray's menu edits:

- On first run, if the system tray is on your bar and Hex isn't hidden yet, Omahex adds `hex` to `omarchy.tray`'s `hidden` list, once. Nothing else in that list, or in your pinned items, changes.
- After that the choice is yours: the **Tray icon** tile in the panel, the tray's own menu, or `omarchy-shell augustobr1to.omahex tray shown` puts it back, and Omahex never hides it again on its own.
- Set `hideHexTray` to `false` before first run to leave the tray alone entirely.
- To undo by hand: `omarchy bar get omarchy.tray hidden` shows the list; remove `"hex"` and set it back with `omarchy bar set omarchy.tray hidden '<list>' --json`.

### How the change is made, and what it can't rule out

The Omarchy shell has no way to add or remove a single hidden tray item: `omarchy bar set` and the `setBarWidget` call behind it replace the whole `hidden` list (the tray's own menu does the same, inside the shell). So Omahex changes it as a compare-and-swap:

1. Read the list, and work out the same list with only `hex` added or removed.
2. Read it again right before writing. If it differs in any way from the first read, nothing is written and the panel says the tray changed meanwhile; try again.
3. Write the new list, then read it back. If it isn't exactly what was written, the panel reports the conflict. Omahex never writes a second time to fix it.

The automatic first-run hide goes through the same steps, once a session. On a conflict or a failed read it gives up without a word and tries again only in the next session.

What this can't rule out: a change another program saves in the moment between Omahex's second read and its write reaching the shell (the time it takes to start `omarchy-shell`, usually well under a second) is overwritten, and the read afterwards can't tell. Only an update inside the shell that touches one entry would close that gap, and the shell doesn't offer one. If that matters to you, set `hideHexTray` to `false` and hide Hex from the tray's own menu.

## Keyboard

| Key | Action |
| --- | --- |
| `j` / `k`, arrows | move |
| `←` / `→` | change the selected choice |
| `Enter` | activate the button, tile, model or choice |
| `d` | start or finish a dictation |
| `c` | cancel the dictation |
| `p` | paste the last dictation |
| `w` | open the Hex window |
| `s` | show or hide the folded settings |
| `v` | open the vocabulary page (Esc goes back) |
| `a` | add a vocabulary term |
| `x` | on the vocabulary page, remove the selected term (press twice) |
| `l` | follow Hex's log in a terminal |
| `r` | refresh |
| `Esc` | close |

Quitting Hex, restarting it and removing a term ask for a second press.

## Install

```bash
omarchy plugin add https://github.com/augustobr1to/omahex --enable
omarchy bar put augustobr1to.omahex --section right
```

Requires Hex for Linux (`hex-bin`; in Omarchy, Setup > Default > Dictation > Hex). The tray icon feature uses the Omarchy system tray (`omarchy.tray`) on the bar.

## Remove

```bash
omarchy-shell augustobr1to.omahex tray shown   # optional: give Hex its tray icon back first
omarchy plugin remove augustobr1to.omahex
```

This removes the widget only; Hex and its settings stay as they are.

## Settings

| Setting | Default | What it does |
| --- | --- | --- |
| `label` | `Off` | Optional text beside the bar icon while Hex runs: `Model`, `Language`, or `Title` (Omahex). |
| `refreshIntervalSec` | `15` | How often Hex's status is read while the panel is closed, three times less often while Hex isn't running. |
| `hideHexTray` | `true` | Hide Hex's tray icon on first run (see above). |
| `trayManaged` | `false` | Set by Omahex once it has applied the tray choice, so it never overrides you later. |
| `launchUnit` | `false` | Set by Omahex when it turned Launch at Login off by disabling `hex.service`, so turning it on again re-enables that unit. Not meant to be edited by hand. |

`hex status --json` is a local call to the running Hex. It runs every `refreshIntervalSec` seconds while the panel is closed (three times that while Hex isn't running), every 2 seconds while it's open, and every second while a dictation records or transcribes. Settings, models, vocabulary and Launch at Login are read when the panel opens. Omahex makes no network requests.

## Commands

For scripts and Hyprland key bindings, through `omarchy-shell augustobr1to.omahex <command>`:

| Command | What it does |
| --- | --- |
| `toggle`, `open`, `close` | show or hide the panel |
| `status` | print `idle`, `recording`, `transcribing`, `busy`, `stopped`, `unknown` or `missing` |
| `refresh` | read everything now |
| `dictation <toggle\|start\|stop\|cancel>` | as Hex's shortcut would |
| `pasteLast` | paste the last dictation |
| `start`, `quit`, `restart` | Hex itself (a script asking is the confirmation) |
| `model <id>` | switch to an installed model |
| `set <key> <value>` | change one of the settings the panel shows; `on`/`off` for switches |
| `vocabularyAdd <term>`, `vocabularyRemove <term>` | edit the vocabulary |
| `launchAtLogin <on\|off>` | Launch at Login |
| `tray <hidden\|shown>` | Hex's tray icon |
| `openWindow [settings\|models\|modes\|history\|meetings]` | open the Hex window |
| `demo <idle\|recording\|transcribing\|stopped\|trayshown>` | show invented data; `demo ""` goes back |

What's planned is in [TODO.md](TODO.md), and what changed is in [CHANGELOG.md](CHANGELOG.md).

## Safety

- Every command runs as an argv list, never through a shell, and every run has a watchdog, so a Hex that stops answering can't block later commands.
- `hex settings set` only ever gets one of eleven known settings, with a value from a fixed list. Model switches only go to installed models, and `hex model use` never downloads.
- A vocabulary term is the only free text, and it goes to `hex` as a single argument. Terms that are empty, longer than 64 characters, contain control, bidi or zero-width characters, or start with `-` are refused.
- Everything Hex prints is bounded and shown as plain text, with control, bidi-override and zero-width characters removed.
- Outside Hex, Omahex changes two things, both only when asked or once as described above: it adds or removes `hex` in the system tray's hidden list (every other entry is written back unchanged, a list it couldn't read is never written, and a list that changed between its reads is left alone; see [Hex's tray icon](#hexs-tray-icon) for the one gap left), and, for Launch at Login where Hex starts through its `hex.service` user unit, it runs `systemctl --user enable` or `disable hex.service` (no password, no `--now`). It only re-enables the unit if it was the one that disabled it.
- No command from a script opens a terminal or asks for a password; only a click opens the log terminal.

`tests/` covers this, including markup-shaped and option-shaped input.

## Develop

```bash
node --test tests/*.test.js
omarchy plugin validate .
omarchy agent look plugin . --set demoState=idle   # or recording, transcribing, stopped, trayshown
```

To run your changes, push them and run `omarchy plugin update augustobr1to.omahex`.

## License

MIT. Omahex is not affiliated with Anomaly, Hex, or Omarchy.
