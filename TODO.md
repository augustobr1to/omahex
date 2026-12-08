# To do

## Confirm on a real machine

- [x] **Real Hex 3.5.2** (2026-12-08): a switch, a choice, vocabulary add and remove, Launch at Login through `hex.service`, the tray hide and show, and a dictation started then cancelled all ran through Omahex against a live Hex, each restored afterwards. `recording` and `idle` were seen live.
- [ ] **Not run live**: switching models (only one installed), paste last, quit and restart, transcribing state, the Hex window and the logs terminal.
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
