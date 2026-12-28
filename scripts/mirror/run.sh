#!/bin/bash
# One morning: grade the last guesses, write today's digest, lock new guesses.
# launchd runs this. It always exits 0, so launchd does not retry it.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
colony="${MIRROR_COLONY:-$HOME/.colony/soak/bin/colony}"
{
    date '+== %Y-%m-%d %H:%M'
    /usr/bin/python3 "$here/mirror.py" score
    # No digest, no guesses: never let the agent read yesterday's as today's.
    if /usr/bin/python3 "$here/mirror.py" digest; then
        "$colony" -c 'agent run mirror'
    fi
    if [ "$(date +%u)" = 1 ]; then
        osascript -e 'display notification "Your weekly score is in ~/.colony/mirror/score.md" with title "Mirror"'
    fi
} >> "$HOME/.colony/mirror/run.log" 2>&1
exit 0
