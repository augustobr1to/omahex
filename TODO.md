# To do

## Confirm on a real machine

- [ ] **Every write**: settings, model switch, vocabulary, Launch at Login, dictation and quit/restart were checked against `hex … --help` and demo data only, not run against a live Hex.
- [ ] **Capture states**: only `idle` was seen live; the names for recording and transcribing are matched loosely. Check them during a real dictation.
- [ ] **Vocabulary entry shape**: the list was empty when this was written; check the JSON of a real entry.
- [ ] **Tray id**: Hex's tray item registers as `hex` on the machine this was built on; confirm on others.

## Features

- [ ] **Microphone picker**: `hex devices` lists ALSA plugins rather than microphones; find a clean list before offering one.
- [ ] **Shortcut editing**: record a new shortcut from the panel.
- [ ] **Meetings**: start and stop a meeting recording, and list recent ones.
- [ ] **History**: the last few dictations, with copy (only when the user turns it on).
- [ ] **Labs**: a short list of the Linux Labs features worth having as switches.
- [ ] **More languages**: only English and Portuguese ship; Omarchy runs in 50.

## Project

- [ ] **QML tests**: `tests/` covers `Model.js`, the translations and the manifest. Add offscreen tests for the panel and the keyboard handling.
- [ ] **Shared service**: with several monitors, each bar runs its own polling; share one.
