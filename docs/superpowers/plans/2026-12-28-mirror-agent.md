# Mirror agent, version 1: implementation plan

> Executed in one session with superpowers:executing-plans.

**Goal:** each morning a Colony agent named `mirror` locks its guesses about your day, and a script grades yesterday's.

**Architecture:** `colony-shell` gains private runs: the log gets a hash, the answer goes to a file. `scripts/mirror/mirror.py` lists sites, writes the digest and grades. launchd runs grade, digest, agent, in that order.

**Tech Stack:** Rust (`colony-exec`); Python 3.9 stdlib (`/usr/bin/python3`); bash; launchd.

**Spec:** `docs/superpowers/specs/2026-12-28-mirror-agent-design.md`

## Global constraints

- Stdlib only, `/usr/bin/python3` 3.9: no `match`, `from __future__ import annotations`.
- 14 days; titles 120 characters; first messages 300 characters; the newest 200 pages, repeat visits merged. A run sees 16 KB per command.
- `~/.colony/mirror` is mode 0700 and its files 0600. History databases are read from a temporary copy that is deleted.
- `mirror.py` prints counts and paths, never a site, a title or a message.
- Agent: `agent new mirror --private --image run --every 30d --run-tokens 150000 --in ~/.colony/mirror/digest`, no `--allow-host`.

## Review focus

1. The browser is open and its database locked: read a copy. (`test_reads_a_locked_database`)
2. macOS refuses Safari's file, or a file is damaged: say so, go on with the others. (`test_unreadable_browser_is_named_and_skipped`)
3. A page title holds line breaks or instructions: one quoted line. (`test_title_is_one_quoted_line`)
4. `example.com` is ticked and `mail.example.com` is not: only the first is read. (`test_only_exact_ticked_sites`)
5. The model answers with something other than the JSON asked for: that run is not graded, and nothing fails. (`test_garbled_run_is_not_graded`)

### Task 1: Private runs (`colony-shell`, F098)

**Files:** create `crates/colony-exec/src/heartbeat/private.rs`; modify `heartbeat/mod.rs` (`run_beat`, `close_sandbox`), `sandbox.rs` (staged files readable by the container's user, their parent closed to other accounts), `agents.rs` (`AgentSpec.private: bool`, flag `--private`, which takes no value); test in `private.rs` and `tests/scripts/bash-compat/71_private_runs.bats`.

**Produces:** `private::seal(dir: &Path, run: u64, outcome: Result<HeartbeatRun, HeartbeatError>) -> Result<HeartbeatRun, HeartbeatError>`. Writes `~/.colony/agents/<name>/private/run-<n>.txt`, mode 0600, holding the model's exact answer. The returned run has no findings, no tool input or output, no diff, no refused host's name, and `raw_output` = `HEADLINE: Private run: the answer is kept on this Mac\nSHA256: <hex>\nBYTES: <n>`. A failure is sealed the same way. If the file cannot be written the run fails and says only that.

- [x] Unit tests: text, findings, tool input and output absent from the sealed run; hash matches the file; mode 0600; an error's text is sealed; an unwritable directory fails without the text.
- [x] Implement; `cargo test -p colony-exec --lib private`.
- [x] End to end: an agent with `--private` reads a file holding a canary word and answers with it; the canary is in the model's requests and in no table of the database.

### Task 2: Sites and digest (`scripts/mirror/mirror.py`)

**Produces:** `mirror.py sites` writes `sites.txt` (`[ ] example.com  12`), keeping earlier ticks; `mirror.py digest` writes `reading.md`, `commits.md`, `questions.md`, `conversations.md` in `digest/`.

- [x] Tests 1 to 4 above, plus epochs for Chromium (µs since 1601) and Safari (s since 2001), open and answered questions, commits by you only, wrapped first messages skipped.
- [x] Implement; `/usr/bin/python3 -m unittest discover scripts/mirror`.

### Task 3: Grading

**Produces:** `mirror.py score` writes `score.md`. The model's answer holds `{"answers": [{"ask", "guess"}], "next_work": {"repo"}}`.

- [x] Tests: right and wrong against the baseline; a guess logged after your answer does not count; a changed file does not count; a day without commits is not graded; test 5.
- [x] Implement.

### Task 4: Charter, schedule, install

**Files:** `charter.md`, `run.sh`, `sh.colony.mirror.plist`, `install.sh`, `README.md`.

- [x] `install.sh` refuses unless `sites.txt` has a tick, a digest exists, and `--i-read-the-digest` is given.
- [x] Whole path on made-up data with a fake model. Installing on the Mac needs the new daemon and waits for Jesse.
