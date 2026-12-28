# Factory coordinator: how it fits the engine

Written 2026-12-28. Status: built, engine and Mac app. The phone view does not have it yet. Where this text and the code differ, the list at the end says how.

## Intent

Jesse's words: an easily reached, prominent screen "which is a chat with the 'factory coordinator' to give high level directions or get updates you ask for or custom dashboards built on the fly".

## Shape

`factory-coordinator` is one more station agent in `colonyd`. Its work is your messages instead of code. It is not a second orchestrator: the line still decides what moves, and the coordinator only reads it and proposes changes to it.

```
you say something ──▶ ChatPosted ──▶ daemon starts a run
                                       │  /work holds a copy of the factory's state
                                       ▼
                          coordinator reads, writes .factory/reply.json
                                       │
                          daemon checks it, then posts
              ┌────────────────────────┼─────────────────────┐
            words                  proposals              a dashboard
                               (you tap to do them)    (queries, not numbers)
```

This is how the scout already works: a job in a container, a JSON file handed back, and a daemon that checks every line of it before anything counts.

## A turn

1. The app or phone sends `say {text}`. The daemon logs it. Messages sent while a run is going are taken together by the next one.
2. The daemon writes a snapshot into the run's directory: `state.json` (all work, stations, watches, open questions, directions), one folder per open piece of work with its plan, diff, history and reports, and `facts.db`, a small SQLite file for counting things.
3. The run gets the last 30 messages and your new one. It looks through the snapshot with the shell, as every station does. The run image has Python, which reads SQLite, but no `sqlite3` command.
4. It writes `.factory/reply.json`: `{say, proposals?, dashboard?}`.

**Speed.** In the test runs of 2026-12-28 a run took 3 to 4 seconds with a fake model that answers at once, about 1.6 of them to start the container. The model's own time comes on top. Output is recorded when a run ends, so the first version cannot show words as they are written. The screen needs a "reading the factory" state.

## Directions

| You say | What happens |
| --- | --- |
| "Add a --json flag to the status command" | It stages the work. Staged work already waits for `start`, so this needs no extra tap |
| "Look for work in colony-shell now" | The scout looks. Only in a repository you already watch |
| "Start the two CI fixes and drop the README one" | One card lists the three actions. You tap once, and the log records them as yours |
| "This week, only bugs" | A proposed direction you keep or drop, as agent notes work today. A kept one goes into the scout's and planner's briefs until you remove it |
| "Do the CLI work first" | A card with the new order. The line takes the oldest item first today, so this needs a new event |

**Rule: it does alone only what costs little and is easy to undo; the rest is a card you tap.** The coordinator reads issue text, diffs and logs that other people can write, so text in them could try to steer it. The daemon cannot tell a steered reply from an honest one, but a tap from you can.

**It never answers the plan gate or the merge gate, and never proposes to.** It puts the real gate card in the chat, with its evidence, and you answer that. This keeps "no agent that merges" true.

## Dashboards

A dashboard is a list of blocks: `number`, `table`, `bars`, `line` or `work` (cards from the board). Each block holds a title and a query, never a figure the model typed.

- The daemon runs the query itself over `facts.db`: read-only, one `SELECT`, with a time and row limit. A block whose query fails shows the reason.
- So the numbers come from the log, stay live after the chat moves on, and cannot be invented. A query can still count the wrong thing, so each block can show its query.
- The app draws the blocks in SwiftUI and the phone in HTML. No page or script from the model ever runs.
- Keep one and it gets a name and a place on the screen. Ask to change it and the coordinator edits the saved one.

`facts.db` has three tables: `work` (one row each), `steps` (each move, with the time spent and whether it failed) and `runs` (agent, work, tokens, seconds, outcome). Nothing joins a run to its work in the log today except their order, so `WorkStarted` should also record the run.

## In the log and on the socket

| Event | Data |
| --- | --- |
| `ChatPosted` | `{from, text, proposals?, dashboard?}`, about `colony://local/data/chat/<n>` |
| `ProposalAnswered` | `{do}`, and then each action's own event |
| `DirectionKept`, `DirectionDropped` | `{text, repo?}` |
| `WorkRanked` | `{order}` |
| `DashboardSaved`, `DashboardRemoved` | `{name, blocks}` |

ADE methods: `chat`, `say`, `decide`, `dashboards`, `query`. The phone viewport needs the same, and today it only answers asks, so typing to the coordinator from a phone is new there.

## Limits

- One conversation per machine. A new topic is just the next message.
- Tokens: 200,000 a turn and 2 million a day to start with.
- It speaks when spoken to. Unasked updates already arrive as asks and reports.

## Answered by Jesse, 2026-12-28

1. It stages work without a tap. Anything else is one card that lists the exact actions.
2. Plans and merges are approved one by one, each on its own card.

## What was built differently

- A message's number is its event in the log, so chat events have no address. The other events are `DirectionEnded`, `DashboardKept` and the same names as above.
- A dashboard comes with the chat, so there is no `dashboards` method. `end_direction`, `keep_dashboard` and `remove_dashboard` are methods.
- Blocks are `number`, `bars` and `table`. There is no `line` or `work` block: the board shows work.
- A run's work is worked out from the order of the log, not recorded in `WorkStarted`.
- A turn has 300,000 tokens and 40 tool calls. A day has the limit every station has.
