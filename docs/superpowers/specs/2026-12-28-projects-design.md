# Projects: design

Written 2026-12-28. Status: waiting for Jesse's OK. Nothing is built. Mockup, with made-up data, approved by Jesse the same day: https://claude.ai/artifact/FfUuGL8BWg8J9wZLtZYpki

## Intent

Jesse asked whether Colony has projects, and wants one to group all three: repositories, agents and goals. Today the largest thing Colony knows is one repository, so work, agents and questions about different efforts sit in one list.

## What a project is

A name, goals in your words, repositories, agents and standing directions. Only you create or change one.

- **A repository or an agent is in one project at most.** Adding it to a second moves it.
- **Work has no project of its own.** It follows its repository, so nothing already in the log needs changing, and moving a repository moves its work.
- **An agent's questions follow the agent.** The factory's own agents serve every project and cannot be put in one.
- **What is in no project keeps working as today**, under "No project".
- A project may have no repositories, or no agents.

## What you see

- **Sidebar:** All projects, each project, and No project while something is in none. Each shows how many questions wait.
- **Picking one** narrows the board, the coordinator, the agents and NEEDS YOU, and stays picked when the app restarts. The title bar and the menu bar still count everything, and NEEDS YOU says how many wait in other projects.
- **All projects:** NEEDS YOU is grouped by project, and each card names its project.
- **Project details:** edit everything above, and switch "Find work daily" for each repository, which only the shell can do today.
- **Deleting** a project ends its standing directions. Its repositories, agents and work stay. The app waits 5 seconds before it tells the daemon, so Undo works as it does for dropped work.

## Who is told what

| Reads it | Goals | Project's directions | Directions for every project |
| --- | --- | --- | --- |
| Scout and planner, on work in its repositories | new | new | as today |
| Coordinator | new, of every project | new | as today |
| The project's own agents | new | new | new |
| An agent in no project | no | no | no, as today |
| Builder and verifier | no: the approved plan carries what matters | no | no, as today |

There is still one conversation with the coordinator. A message carries the project you were in, so "what needs me?" means that project. A direction it proposes there is for that project unless you say otherwise.

## Approaches

1. **Events in Colony's log, chosen.** Directions, dashboards and watched repositories already work this way. The app and the daemon see one truth, and history is kept.
2. **A file in a repository, such as `.colonyrc`.** It can be shared through git, but a file in one repository cannot own the others, and a project with only agents has nowhere to live.
3. **Only a filter in the app.** Smallest, but agents would never see the goals.

## In the log and on the socket

| Event | Data |
| --- | --- |
| `ProjectSaved` | `{id?, name, goals, repos, agents}`, the whole project. Without `id` it is new, and its id is this event's number |
| `ProjectRemoved` | `{id}` |
| `DirectionKept`, `ChatPosted` | as today, and `project?` |

Saving a project takes its repositories and agents out of any other, in the same event. The daemon refuses an empty or repeated name, a folder that is not a git repository, an unknown agent and a factory agent.

New methods: `projects`, `save_project`, `remove_project`, `direct` (keep a direction you typed), `watch`, `unwatch`. `say` and `query` take an optional project. The tables behind dashboards gain a `project` column, worked out when a query runs. An app that talks to an older daemon shows no projects.

## Changes by repository

- **`colony-shell`:** the project fold beside the chat's in `factory/`, the briefs in the table above, `facts.rs`, `ade.rs`, and the prompt of a named agent's run in `heartbeat/`. A repository in a project counts as known, so the coordinator can stage work there before any was filed.
- **`colony`:** the sidebar, the project bar and details, the narrowing, NEEDS YOU and the menu bar grouped by project, and projects in ⌘K. `schema.md` binds a factory to a project of one repository; that becomes a project as described here.

The engine goes first. Each repository gets its own pull request.

## Not in this version

- One change that spans two repositories, planned and merged together. Jesse agreed to leave it for later.
- A budget for each project.
- Projects in the shell and on the phone. Questions still reach the phone as today.
- The coordinator creating or changing projects.
- Sharing a project with other people. That is what rooms are for.

## This would be a failure if

- A question that waits for you is hidden because another project is picked.
- Something an agent read can change a project's goals.
- Existing work, agents or directions behave differently before you make a project.

## Done when

1. With no project saved, the scout, planner, coordinator and agents get exactly the text they get today.
2. A project's goals and directions reach each reader in the table, and never another project's planner, scout or agents.
3. Moving a repository moves its work, questions and dashboard numbers.
4. Restarting the daemon and the app keeps every project and the one you picked.
5. With any project picked, the title bar's count equals every question waiting.
6. The app does what the mockup does, checked against a test daemon with its own home folder and a fake model.

## Calls made while writing this

- A project's own agents follow standing directions too. Today only the scout, the planner and the coordinator are given them. Without this, directions in a project with no repositories would do nothing.
- Deleting a project ends its directions, as in the mockup, instead of letting them apply everywhere.
