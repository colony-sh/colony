# Marketing and content factories: design

Written 2026-12-30. Status: built, on branch `claude/project-thread-j2cyd5` in both repositories. Not yet run on a real model.

## Intent

Jesse asked to "add a marketing factory and a content factory" to the software factory. Jesse has not said what each should produce. The table is the reading this was built on.

| | Content | Marketing |
| --- | --- | --- |
| Makes | One finished piece: an article, a guide, release notes, a script | A campaign: `campaign.md` with goal, audience, message and calendar, and every piece it needs |
| The plan settles | Reader, point, outline, voice, facts | Goal, audience, message, pieces by channel, calendar, voice, facts |
| Goes in | The project's own place for it, else `content/` | The project's own place for it, else `marketing/<name>/` |

## Shape

Both run on the software factory's line. A filing says which factory it is for, and that picks the agents at the stations. States, gates, answers, retries, projects, the coordinator and the phone work as they did.

| Stage | Software | Marketing and content |
| --- | --- | --- |
| Plan | planner | a planner of its own |
| You approve | the spec, checks and scenarios | the same |
| Build | builder | writer. The app calls the stage Write |
| Verify | verifier uses the build | reviewer reads as the audience. The app calls the stage Review |
| You merge | the change | the text, readable and ready to copy |

Each factory has its own three agents, so a campaign and a code change move at the same time and each can be paused alone.

## What it does not take an agent's word for

- **Claims.** The daemon adds a scenario to every plan for writing: look up each fact, figure, name, quote and promise in the request or the project. The reviewer is given your request to look in. One unsupported claim sends the text back.
- **The writer never sees the scenarios**, as the builder does not.
- **Checks are commands**: the files are there, lengths fit the channel, links to files resolve, no placeholder is left.

## Nothing leaves the machine

Merging puts files in your repository. Neither factory publishes, posts, schedules or sends, and the merge question says so. Doing that needs accounts and an approval for each send, so it is a separate design.

## In the log and on the socket

- `WorkFiled` gains `factory`: `marketing` or `content`. Software leaves it out, so old logs and new software events read the same.
- `file` takes `factory`, `work` gives it, and `hello` lists `factories`. An app that finds no list shows no picker, so an older daemon is never sent work it would treat as software.
- `facts.db`'s `work` table gains `factory`, for dashboards.
- Shell: `factory new <title> --factory marketing`.

## Approaches

1. **A field on the filing, chosen.** Different agents on one line.
2. **A line per factory.** Its own states and gates, and a second copy of everything that reads them: board, phone, coordinator, dashboards.
3. **Stations as data**, so that anyone can define a factory. That is what shapes are for, and three examples are a better start for it than one.

## Not in this version

- Publishing, sending or scheduling.
- Pictures and video. A plan lists what it needs under "Missing".
- Finding work: the scout stages software only.
- Measuring how a campaign did.
