# Software factory in Colony: design

Written 2026-12-28. Marketing and content use this line too: see `2026-12-30-marketing-content-factories-design.md`. Status: built on branches (`colony/f097-factory` in `colony-shell`, `claude/project-thread-3sycwr` here), not merged, and not yet run on a real model.

## Intent

You file a piece of work against a repository, or a scout finds it and stages it for you. Named agents plan it, build it and verify it. You decide twice: whether the plan is right, and whether the result merges. Everything in between is decided from evidence, not from an agent's account of its own work.

`decisions.md` already says "Colony is both a software factory and an app platform", and `schema.md` says "the software factory is one shape". This is the first version of that shape, on the parts of Colony that exist today.

## What exists

| Piece | Where | Used for |
| --- | --- | --- |
| Colony Shell | `colony-shell` | the `factory` builtin, and the shell every station's commands run in |
| `colonyd` | `colony-shell`, `colony-events` | owns the event log, the named agents, the asks and the containers. It will own the line |
| Harness Application | this repo, `app/` | the board, filing work, answering gates |
| The first factory | `colony-sh/factory`, 2026-12-21 | the source of the rules below. It is Node, with its own log, asks and sandbox, and does not use `colonyd` |

The first factory's README says its types "match the schema sketch so that it can move there". This design is that move, for the part of its line that changes a repository.

## What other factories do

Read on 2026-12-28, from each project's README or spec.

| Project | What it does | Taken | Left |
| --- | --- | --- | --- |
| [StrongDM Attractor](https://github.com/strongdm/attractor) | A pipeline as a graph; nodes are agent tasks, tools or human gates; checkpoints after each node | Gates and tool steps are stages of the line, not things an agent decides to do | The graph language. One line is enough until a second one exists |
| [OctopusGarden](https://github.com/foundatron/octopusgarden) | Spec plus holdout scenarios; the builder never sees the scenarios; a judge scores them; failures go back | Holdout scenarios and feedback that describes the failure | A 0 to 100 score. Every scenario must pass |
| [OpenAI Symphony](https://github.com/openai/symphony) | A daemon polls a tracker, claims an issue, runs an agent in its own workspace, retries, reconciles | One authority changes state; claims are released after a restart; bounded retries | The outside tracker. The log is the tracker |
| [Gas Town](https://github.com/gastownhall/gastown) | Many named workers, a git-backed ledger, a merge queue (the Refinery) that runs gates before main moves | Named workers; checks run on the merged result before main moves | Watchdog agents. The daemon already knows when a run dies |
| [AWS dark factory](https://github.com/awslabs/open-agentic-platform/blob/main/docs/dark-factory/README.md) | Issue to pull request in micro-VMs, a holdout gate, a person approves results | You approve from evidence, and the merge is still yours | Kubernetes |

Two things most of them share and Colony did not have: the work item as a record with a state, and a gate that is cheap to answer. Colony already had what many of them lack: one ordered log, runs boxed in containers with only granted hosts reachable, and asks that reach a phone.

## Goals

1. `factory new "title" --brief notes.md` in a repository files an item. Nothing else is needed until the plan gate.
2. Both gates are ordinary Colony asks: the app, the phone viewport and the shell can all answer them.
3. No agent can write to your repository, read the holdout scenarios it should not see, or mark its own work as passing.
4. Items move at the same time, one per station.
5. Restarting the daemon loses nothing.

## Non-goals for this version

- Packaging, payment links and shipping. The first factory has those stations, and it keeps working for that. They can follow as more stations here.
- A floor shared between machines. The first factory does this through a git remote.
- Editing the line as data. The stations are built in; `Shape` arrives with the platform stage.
- Writing to GitHub: no pull requests, no comments, no closed issues. The scout only reads it, and the merge is local.

## Anti-goals

- A second place where asks or agent state live.
- An agent that merges.

## Approaches

1. **Inside `colonyd` (chosen).** The line is a fold over the same log, stations are named agents, gates are asks. About 1,000 lines of Rust. The app and the phone get the gates with no change.
2. **Keep the Node factory and add a Colony executor to it.** Smaller. But there would be two logs and two sets of asks, gates would not reach the phone or the app, and the stack would gain a third language, which `decisions.md` rules out for the engine.
3. **A new standalone orchestrator over the ADE socket.** The app could show it, but the line would stop when it stopped, and its state would sit outside the log.

## The line

```
 factory watch ── scout ──▶ [ staged ]   start · revise · drop
                                │
 factory new ───────────────────┤
     ┌──────────────────────────┘
   plan ──── planner writes a spec, checks and holdout scenarios
     │
 [ plan gate ]   approve · revise · drop
     │
   build ─── builder changes a copy; the daemon applies its diff, commits, runs the checks
     │  ▲
     │  └──── a failed check or scenario comes back here with feedback
   verify ── verifier acts out every scenario on a clean copy
     │
 [ merge gate ]  merge · revise · drop
     │
   merged        base merged in, checks run again, base fast-forwarded
```

An item that uses up its attempts goes to `stuck` and asks: retry, revise or drop. `revise` asks a second question, "What should change?", which takes any text, and sends the item back to the planner with your words, so the spec and the scenarios always match what you last asked for.

### The scout

`factory watch` in a repository has `factory-scout` look through it once a day (`--every 6h` changes that, `factory scout` looks now). It reads three places: open GitHub issues, workflows whose newest finished run on the base branch failed, and TODO and FIXME comments.

- **Staged work waits for you.** Nothing is planned, and nothing more is spent on it, until you answer `start`. At most 5 finds a look, and the scout rests while 10 wait in a repository.
- **The scout has no GitHub login.** The daemon runs your `gh`, only to read, and hands over the text. An issue can be written by anyone, so its text is quoted and named as information, and the scout's container can reach no host you have not granted.
- **A find needs a real source**: an issue or run the daemon handed over, or a comment that is in the file. The daemon checks, and leaves out the rest.
- **Nothing is staged twice**, including what you dropped. A workflow that keeps failing is not staged again while work on it is open.

### Stations

Each station is a named agent: `factory-planner`, `factory-builder`, `factory-verifier`. They appear in the agents list, have budgets, post reports, and can be paused like any other. They have no heartbeat: they wake when the line has work for them.

| Station | Sees | Hands back |
| --- | --- | --- |
| planner | the repository, the brief, your feedback | `.factory/spec.md`, `.factory/checks` (one command a line), `.factory/scenarios.md` (three or more) |
| builder | the repository at the branch head, the spec, the checks, feedback | changes to the code |
| verifier | the built code, the spec, the scenarios | one `SCENARIO n: PASS` or `FAIL` line each, with what it saw |

### Why skipping code review is safe enough to offer

- **The builder never sees the scenarios.** They are in the log on your Mac; its container has the code and its brief. Feedback from a failed scenario is what the verifier saw, never the scenario.
- **The daemon runs the checks itself**, in a fresh container, on the commit. The check list is fixed when you approve the plan.
- **The verifier gets a clean export of the commit**, and the daemon reads its verdict line by line. A missing line is a failed run, not a pass.
- **No station touches your repository.** A station's container gets a copy without secrets. Its result is a patch. The daemon refuses a patch that touches `.git` or `.factory`, applies it in a worktree on branch `factory/<n>`, and makes the commit with git hooks off.
- **Main moves only by fast-forward, after you say so**, to a commit on which the checks passed with main already merged in. If your checkout has changes in the way, git refuses and the item asks again.

## In the log

| Event | About | Data |
| --- | --- | --- |
| `WorkFiled` | the item | `{title, brief, repo, base, image, grants, source?}`; with a source it starts at `staged` |
| `WorkStarted` | the item | `{state, agent}` a station or a step took it |
| `WorkMoved` | the item | `{from, to, why, failed?, feedback?, commit?, note?, then?}` |
| `WorkReleased` | the item | `{why}` the daemon stopped mid-step; the attempt does not count |
| `PlanRecorded` | the item's plan | `{spec, checks, scenarios, content}` |
| `DiffRecorded` | the item's diff | as for a run |
| `ReportPosted` | the item | as for a run; a gate is a report with one ask |
| `AskAnswered` | the ask | as today |
| `RepoWatched`, `RepoUnwatched`, `ScoutRequested`, `ScoutStarted`, `ScoutEnded` | none | `{repo, …}` |

New addresses: `colony://local/data/work/3`, and under it `/ask/1`, `/plan` and `/diff`. `data/work` follows the `Data(CollectionName, RecordId)` scope in `schema.md`.

An item's state is the fold of its events, as an agent's is. Only the daemon writes `WorkMoved`.

## Changes by repository

**`colony-shell`** (feature F097)

- `colony-tuple/address.rs`: the new addresses.
- `colony-exec/factory/`: the fold, the steps, the scout, the builtin, the station charters.
- `colony-exec/heartbeat`: run a named agent on a job (a directory and a brief) instead of its checklist.
- `colony-exec/sandbox.rs`: a job's diff comes from git, so ignored build output stays out of it and binary files stay in.
- `colony-exec/ade.rs`: `work` lists items, `file` files one. `feed`, `answer` and `open` learn the new addresses.
- `colony-events`: steps every item that can move, one per station.

**`colony`** (this repo)

- A `FACTORY` section under the agents: what waits for you first, then what a station is on, then the rest. Click one to see its question, plan, diff and history. The + files new work. Watching a repository is in the shell only.

## Known limits

- One item per station at a time. Raise it by giving a station more than one agent.
- The run image has git, Rust, Python and C tools but no Node. A Node project needs its own image: `factory new <title> --image <image>`. Later work in the same repository uses it too.
- No host is reachable until granted: `factory new <title> --allow-host crates.io --allow-host static.crates.io`. Later work in the same repository has them too.
- The factory's commits are not signed: the daemon has nobody to unlock your key. A repository that requires signed commits needs you to sign the merge.
- A station cannot stop to ask you something mid-run. The planner puts open questions in the spec, and you answer them at the gate with `revise`.

## Done when

1. An item filed in a scratch repository reaches `merged` with two answers from a person, and main has the change.
2. A builder that fails a check, and one that fails a scenario, both come back with feedback and then pass.
3. The builder's prompt never contains a scenario.
4. Killing the daemon mid-build and starting it again finishes the item.
5. The app shows the board live and files an item.
6. The scout stages a find from each of its three places, leaves out one with no real source, and nothing is planned until `start`.
