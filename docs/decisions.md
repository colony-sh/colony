# Colony decisions

Recorded 2026-11-10 from the design session. Each line is a decision the owner made or confirmed.

## Name and foundation
- The name is Colony, reviving the existing project. The command is `colony` and addresses are `colony://`.
- It is built on the existing Colony shell, which runs, is bash compatible and has the tuple space.
- Rust, plus bash. libghostty for programs that emit terminal escape sequences.
- Bash is the language. Extensions are builtins such as `claim`, `wait`, `agent`, `heartbeat`, `container`, not new syntax.

## Shell
- One session is shared by a person and agents. Each actor has its own lane.
- Control is concurrent, not turn-based.
- File writes are optimistic and carry a base version. Claims with leases cover only what cannot be merged.
- A person preempts an agent. An agent never preempts a person.
- Every state change is one event in a totally ordered log per session.

## Environment
- Everything has an address: sessions, lanes, jobs, outputs, claims, events, worktrees, agents, runs, viewports, shapes, records, packages, rooms, containers.
- Each machine runs a daemon that owns its sessions, claims and logs. Other machines attach over SSH.
- Worktree management is built in. An agent lane starts in its own worktree, and merging back needs approval.
- Containers are first class: the sandbox for programs Colony does not control. Writes land in a layer that is committed or discarded.
- Isolates are the sandbox for code Colony hosts: component logic, package scripts, record triggers, heartbeat gates. They reach out only through bindings.

## Agents
- Heartbeats are first class and mean scheduled wake-ups for agents. The liveness signal is a separate thing called a pulse.
- Named persistent agents carry out tasks on their own. They persist as a charter, notes and a log, with a fresh context each run.
- Agents send reports to an addressable viewport. Reports carry evidence as addresses, and asks that park the run.
- Agents can add UI components.

## Platform
- Colony is both a software factory and an app platform that takes whatever shape the data and workflows need.
- A data layer of collections and records sits beside files.
- A shape is a named arrangement of viewports, data, agents and commands.
- Everything is shareable in a marketplace, as packages that declare what they need.
- Shared rooms hold members, roles, data and apps. They are a separate implementation from Bellman rooms.
- The goal is an everything app.

## How it gets built
- Five stages: shell kernel, named agents, data and shapes, packages, rooms.
- The first release is a thin slice through stages 1 and 2: one named agent, end to end. The lead miner is that agent.
- See `/colony/first-slice-kickoff.md`.

## Added 2026-11-11
- The agent loop for the first slice is `colony-agent`, already in the repository. The existing heartbeat scheduler is extended, and `colony-events` grows into the daemon.
- A shape opens as an instance, bound to a project or a room. Several instances of one shape can be open at once, each as a tab in the app: for example two software factories on different projects beside a CRM. A tab is only a view, and closing it stops nothing. Not part of the first slice.

## 2026-11-11: two repos

- `colony-sh/colony` is the ADE repo. It starts with the design documents and a README, and no code.
- `colony-sh/colony-shell` stays the engine. The first slice is built there, start to finish. Nothing moves between the repos during the slice.
- The shell's command stays `colony`. The daemon is `colonyd`.

## 2026-12-08: the ADE app

- The app is Swift: an AppKit window with SwiftUI panels, macOS only for now. Rust plus bash stays the language of the engine (`colony-shell`). This replaces "Rust, plus bash" above for the app only.
- The terminal is the full libghostty (GhosttyKit), pinned to one Ghostty commit and wrapped in one Swift file.
- The app talks to `colonyd` only through the ADE socket (F093).
- The primary goal for the app is that it feels fluid. See `docs/app-design.md`.

## 2026-12-28: dismissing asks and cards

The owner asked to be able to dismiss them. How it works, below, was chosen while building it and is open to change.

- Anything that waits on a person can be dismissed, whatever became of the agent that asked. A dismissal is its own event, never an answer.
- A parked run whose asks are all dismissed ends without a model call, and the agent's next run is told which questions were dismissed. If it got an answer to another ask it goes on, and is told which one was dismissed.
- A dismissed question about factory work leaves the list of what needs you. The work stays at its gate on the board and still takes an answer there. Drop is what ends the work.
- A failed run needs you until you dismiss it.

## 2026-12-30: marketing and content factories

The owner asked for both. What each makes, below, was chosen while building them and is open to change.

- A factory is a kind of work on the one line, not a line of its own: same stages, gates and answers, other agents.
- Content makes one finished piece. Marketing makes a campaign: its plan and every piece it needs.
- What they write ends as files in the repository. Neither publishes or sends anything.

## 2026-12-30: mail

The owner asked for an email client. How it works, below, was chosen while building it and is open to change.

- It is a screen in the app, and the daemon does the syncing and sending. The app still contacts no host.
- Mail never enters the log. It has a private database of its own.
- No agent or model is given mail. That would be a decision of its own.
