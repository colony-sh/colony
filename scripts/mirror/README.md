# Mirror

An agent that guesses how you will decide, and a script that grades it. Version 1 only guesses. [Design](../../docs/superpowers/specs/2026-12-28-mirror-agent-design.md).

The Colony app does all of this: Go > Mirror…. By hand:

1. `scripts/mirror/mirror.py sites`, then put an `x` beside each site it may see in `~/.colony/mirror/sites.txt`.
2. `scripts/mirror/mirror.py digest`, then read the files in `~/.colony/mirror/digest/`. That is everything the model will see.
3. `scripts/mirror/install.sh --i-read-the-digest`

Your score is in `~/.colony/mirror/score.md`. It needs a Colony with private runs (`agent new --private`).

**Stop it:** `scripts/mirror/install.sh --off`.
**Delete what it kept:** `rm -r ~/.colony/mirror ~/.colony/agents/mirror/private`.
**Safari:** macOS lets a program read its history only with Full Disk Access.

Tests: `/usr/bin/python3 scripts/mirror/test_mirror.py`
