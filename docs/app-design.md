# Colony ADE app: design

Written 2026-12-08. The first slice in `colony-sh/colony-shell` is merged (F082 to F095), so the app starts here.

## Intent

The primary goal is that the app feels fluid. You type in a terminal, an agent reports, an ask shows up, you answer it, and you open the evidence. None of that should make you wait, look at a spinner or lose your place.

Version 1 puts what you have today in one window: the `colony` shell, your named agents, their reports, and the asks waiting for you. The terminal and the phone viewport keep working as they are.

## What fluid means here

Each target is measured, not guessed:

| Moment | Target |
| --- | --- |
| Any frame | Under 8.3 ms, so 120 Hz holds on a ProMotion display |
| Keystroke to its echo on screen | The first frame after the shell's output arrives |
| Cold start to a usable terminal | Under 300 ms |
| Switching panes or focus | No socket round trip. Everything on screen is already in memory |
| A new event in the daemon | On screen within 250 ms. The socket polls every 200 ms today (see Follow-ups) |
| Answering an ask | The card changes on the same frame as the keypress. The `AskAnswered` event confirms it |
| Animations | 150 ms or less, and interruptible. A new input cancels the current animation, it never queues behind it. SwiftUI and Core Animation animations behave this way by default |

Rules that follow from those targets:

- The main thread never waits on the socket or the disk. The terminal's I/O and rendering run on libghostty's own threads.
- No modal dialogs. An ask is answered where it is shown.
- Everything can be done from the keyboard. The mouse works too, but is never required.
- Nothing shows a spinner for under 100 ms. Above that, show stale data marked as stale, not an empty pane.

## Goals

1. One window with a terminal running `colony`, and the agents and reports beside it.
2. A live feed: reports, beats and asks appear as the daemon logs them, without a refresh.
3. Answer asks and keep or drop proposed notes from the keyboard.
4. Open any evidence address (`colony://local/...`) in a pane: text, JSON or a diff.
5. Asks reach you outside the window. A macOS notification has a reply action, and a menu bar item shows how many asks are waiting.
6. The app still works as a plain terminal when `colonyd` is not running, and says how to start it.

## Non-goals for version 1

These are all in `decisions.md`, but none of them ships in version 1:

- Shapes, instances and tabs as instances
- Lanes, claims and versioned writes. The shell has no shared session yet
- Rooms, packages, the marketplace and isolates
- Agents adding UI components
- Other machines over SSH
- Creating or editing agents in the app. Use `colony` in the terminal pane
- An iPhone app. The phone keeps the web viewport. The SwiftUI panels are written so they could move to iOS later

## Anti-goals

The app fails, even if every feature works, if any of these is true:

- It feels slower than Ghostty or Terminal.app for plain shell work.
- It needs the daemon to open.
- It keeps its own copy of agent state that can disagree with the log.

## Constraints

- **Languages.** The app is Swift. The engine (`colony-shell`) stays Rust plus bash. Ask before adding another language.
- **Terminal.** The full libghostty (GhosttyKit), pinned to one Ghostty commit. Its embedding API is not stable yet: only libghostty-vt is at 1.0, and the full API is used mainly by Ghostty's own macOS app. One Swift file wraps it, so an upgrade touches only that file.
- **Daemon connection.** The ADE socket (F093) is the only connection to the daemon. The app does not open the SQLite log.
- **Network.** Local-first: the app contacts no host.
- **Platform.** macOS only, macOS 15 or later (my call: `@Observable` needs 14, and 15 leaves room).

## Approaches considered

| Approach | Fluidity | Cost | Verdict |
| --- | --- | --- | --- |
| **Swift: an AppKit window, a GhosttyKit terminal surface, SwiftUI side panels** | Ghostty's own Metal renderer, input handling and font shaping. Animations from Core Animation and SwiftUI | An unstable embedding API, pinned. Xcode, plus Zig to build GhosttyKit. macOS only | **Chosen** |
| Rust with GPUI, plus libghostty-vt | GPU-rendered, but we write the terminal grid renderer ourselves, and that renderer is where frames get missed | The official `gpui` crate is stale and the forks are community-run. No native notifications or menu bar item | Rejected |
| Tauri or another web view | A DOM terminal and DOM transitions miss the frame budget | Low | Rejected |

There is prior art for the chosen approach. Ghostty.app is Swift on GhosttyKit, and Forge and Toastty embed it the same way.

## Layout

```
┌─────────────────────────────────────────────────────────────────┐
│ colony  ● colonyd           2 asks waiting   ⌘K                │
├───────────────┬─────────────────────────────┬───────────────────┤
│ AGENTS        │ TERMINAL                    │ FEED              │
│ lead-miner-2  │ ~/src $ colony agent list   │ ● lead-miner-2    │
│  sleeping     │ lead-miner-2  sleeping ...  │   3 drafts ready  │
│  next 16:47   │ ~/src $ █                   │   [ask 1] send?   │
│               │                             │   y / n / open    │
│               │                             │ ○ beat 22 missed  │
│               ├─────────────────────────────┤                   │
│               │ OPEN: colony://local/agent/ │                   │
│               │ lead-miner-2/run/21/output  │                   │
└───────────────┴─────────────────────────────┴───────────────────┘
menu bar: ◆ 2
```

- The terminal is the centre and takes focus at launch.
- The feed puts what needs you first: open asks, then proposed notes, then reports, newest first. This is the viewport's order.
- Evidence opens in a split under the terminal and closes with Esc.
- ⇧⌘A moves keyboard focus to the asks. ↑↓ or j/k pick an ask, 1–9 answer it, and Esc goes back to the terminal. After an answer, the next ask is selected.
- ⌘K opens one command bar: jump to an agent, open an address, answer the focused ask.
- Each side panel collapses with one key. Collapsing animates the width, and the terminal reflows once, at the end.
- The menu bar item shows the number of waiting asks. Clicking it shows those asks, and you can answer them from there.

## How it works

### Daemon connection

The protocol is in `colony-shell/crates/colony-exec/src/ade.rs`, protocol 1. It is newline-delimited JSON over `~/.colony/events/ade.sock`. Requests are `{id, method, params}`. Replies are `{id, result}` or `{id, error}`.

- **The client.** An `actor ADEClient` over a POSIX Unix socket. Each connection reads through its own `FileHandle.readabilityHandler`. Not `FileHandle.bytes`: it serves every handle from one shared blocking reader, so an idle subscribe stream would starve the request connection. The client publishes snapshots to an `@Observable` store on the main actor.
- **Two connections.** A `subscribe` request takes over its connection, so the app keeps one connection for requests (`hello`, `agents`, `feed`, `open`, `answer`) and one for the event stream.
- **Startup.** Subscribe first and note the returned `after` seq. Then request `agents` and `feed`. Starting in that order means no event falls into the gap between the snapshot and the stream.
- **Live updates.** When an event arrives, re-request `agents` and `feed`. Both are local SQLite reads. The state shown is always the daemon's, so it cannot drift from the log. `ponytail:` this refetches everything on every event. Switch to applying events to the state in place only if refetch time shows up in the frame budget.
- **Reconnects.** Retry with a backoff capped at 2 s. While disconnected, keep showing the last state and mark it stale.
- **Answering.** Show the answer at once, send `answer`, and keep it pending until the matching `AskAnswered` event arrives. On an error, put the ask back and show the error on its card. Notification replies take the same path.

### Terminal

- `TerminalPane.swift` is the only file that imports GhosttyKit (through `libghostty-spm`'s `GhosttyTerminal` product, pinned to an exact version). It hosts one Ghostty surface, an `NSView` backed by Metal, the way Ghostty.app's own surface view does.
- The surface runs `colony` from `PATH`, or `$SHELL` when `colony` is missing.
- libghostty owns the PTY, parsing, rendering, input, selection and scrollback. The app owns placement and focus only.
- `TERM` is `xterm-256color`, not `xterm-ghostty`. Restricted system binaries such as `/usr/bin/top` ignore `TERMINFO`, and ssh hosts don't have Ghostty's entry, so programs would fail with "Error opening terminal".

### Threads

- **Main actor:** AppKit, SwiftUI and the store.
- **`ADEClient` actor:** both daemon connections.
- **libghostty:** its own I/O and render threads.

The main actor only receives finished values and never blocks.

### Notifications

When a new ask arrives and the app is not frontmost, post a `UNUserNotificationCenter` notification. It has one action per answer option, or a text reply when the ask is free text. Answering from the notification goes through the same `answer` path, so the log records actor `ade`. The daemon's own report-noise rule still applies: only asks interrupt, never routine reports.

## Code layout

An XcodeGen spec (`app/project.yml`). The generated `Colony.xcodeproj` is not committed. Adding a file only means putting it in a folder.

```
cd app && xcodegen generate
xcodebuild -project Colony.xcodeproj -scheme Colony -derivedDataPath build build
xcodebuild test -project Colony.xcodeproj -scheme Colony -derivedDataPath build
open build/Build/Products/Debug/Colony.app
```

Quit any running Colony before `xcodebuild test`. The tests are hosted in the app, and a running copy blocks the run.

```
app/project.yml
app/Colony/ColonyApp.swift          app entry, window, menu bar item
app/Colony/Daemon/ADEClient.swift   socket: requests, subscribe, reconnect
app/Colony/Daemon/Store.swift       @Observable agents, feed, connection state
app/Colony/Terminal/TerminalPane.swift  the GhosttyKit surface (only GhosttyKit import)
app/Colony/Panels/AgentsView.swift
app/Colony/Panels/FeedView.swift    asks, notes, reports (lazy list)
app/Colony/Panels/OpenView.swift    evidence pane
app/Colony/Notifications.swift
```

## Milestones

Stop and show the result after each one:

1. **Window.** AppKit window, the three-column layout with placeholders, and a debug frame-time readout. The header shows a `hello` from the socket.
2. **Terminal.** A GhosttyKit surface runs `colony` in the centre pane. Check it against the 8.3 ms and cold-start targets with `cat` on a large file and with `htop`.
3. **Agents and feed.** Live from the socket, with the subscribe-first startup.
4. **Asks and notes.** Answer from the keyboard, with the optimistic update and rollback. Add the notification reply action and the menu bar count.
5. **Open.** Evidence addresses open in the split. ⌘K opens the command bar.

Version 1 is done when the lead miner's daily asks can be handled entirely in the app for a week, and no frame over the budget is noticeable in normal use.

## Left to the builder

- **GhosttyKit source.** Try the `libghostty-spm` Swift package first, because it needs no Zig. If it lags behind Ghostty or breaks, vendor Ghostty at a pinned commit and build `GhosttyKit.xcframework` with Zig, as Forge does. Settle this before milestone 2.
- **Ghostty config.** My call: version 1 does not read your `~/.config/ghostty/config`, so the app looks the same on every machine. It ships with one dark theme and the system monospace font.
- **Signing.** Local development signing with a fixed bundle id (`sh.colony.ade`), which notifications need. Distribution signing comes later.

## Follow-ups in colony-shell

Nothing in version 1 needs these. Each is a small change to the daemon:

- `subscribe` polls the log every 200 ms. Waking on each append, or polling every 25 ms, would bring live updates under one frame budget.
- `hello` could return the newest seq, so startup would need one round trip fewer.
- `agents` and `feed` replies could carry the seq they were read at. Then the app could apply events in place instead of refetching.
