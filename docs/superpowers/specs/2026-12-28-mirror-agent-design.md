# Mirror agent: design

Approved by Jesse on 2026-12-28. The full text, with the reasoning and the alternatives, is the [design doc](https://claude.ai/artifact/J5o1bk3BbKXE5UdvAatTKw). This is what the code is held to.

## Intent

A Colony agent that learns how you decide from what you work on and read. It guesses privately first, and earns the right to act one kind of decision at a time: shadow, then propose, then act.

## Version 1: shadow only

It guesses how you will answer the questions other agents ask, and which project you will commit to today. It cannot act: there is no code for it.

- **Sources, all approved:** browsing history; commits and Colony's log; the first 300 characters of the first message in each Claude Code conversation. 14 days of each.
- **Browsing history:** title, site, time and time spent, for the exact sites you ticked. No addresses. Sites you did not tick never enter the digest.
- **A digest, not the sources:** a script on the Mac writes it. The agent sees only the digest.
- **You read the first digest before a model does.** Installing the agent is a separate step.
- **No hosts:** the run's container reaches nothing.
- **Nothing private in the log:** the log is append-only, so it gets a hash and a size, never the text. The answer is kept in a file only you can read.
- **Locked:** the hash is logged before your answer is, so a guess cannot be changed afterwards.
- **Graded by code**, beside a baseline: always guessing your most common answer, or your busiest project.

## Always yours, at every level

Merging, sending or publishing, spending, deleting, granting access, and the mirror's own sources and levels.

## Approaches

1. **A Colony agent fed by a digest (chosen).** Uses the agents, asks and log that exist. Guesses once a day at first.
2. An agent that reads the browser and files directly. A web page's text could steer an agent that holds private data and can use the Mac.
3. Fine-tuning on your history. One item could not be deleted again.

## Later

Proposing, follow-ups from reading, the opt-in questionnaire, lessons you keep or drop, replaying old questions, acting. In that order, if the scores earn it.
