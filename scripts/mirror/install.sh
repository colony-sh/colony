#!/bin/bash
# Switch the mirror on: make its agent and run it each morning at 06:50. Safe to run again.
# With --off, switch it off: no more digests or runs until it is switched on again.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$HOME/.colony/mirror"
colony="${MIRROR_COLONY:-$HOME/.colony/soak/bin/colony}"

plist="$HOME/Library/LaunchAgents/sh.colony.mirror.plist"
state() { "$colony" -c 'agent list' | awk '$1 == "mirror" { print $2 }'; }

if [ "${1:-}" = --off ]; then
    if [ -z "${MIRROR_NO_LAUNCHD:-}" ]; then
        launchctl bootout "gui/$(id -u)/sh.colony.mirror" 2>/dev/null || true
        for _ in 1 2 3 4 5; do
            launchctl print "gui/$(id -u)/sh.colony.mirror" >/dev/null 2>&1 || break
            sleep 1
        done
        ! launchctl print "gui/$(id -u)/sh.colony.mirror" >/dev/null 2>&1 ||
            { echo "The morning job would not stop, so the mirror is still on."; exit 1; }
    fi
    now="$(state)" || { echo "Colony did not answer, so its agent is not paused. Try again."; exit 1; }
    case "$now" in ""|paused|retired) ;; *) "$colony" -c 'agent pause mirror' ;; esac
    # Last, so a failure above still shows as on.
    rm -f "$plist"
    echo "The mirror is off. What it kept is still in $root"
    exit 0
fi

grep -qE '^\s*\[\s*[xX]\s*\]' "$root/sites.txt" 2>/dev/null ||
    { echo "Tick at least one site first: $here/mirror.py sites, then edit $root/sites.txt"; exit 1; }
[ -f "$root/digest/reading.md" ] || { echo "Write the first digest: $here/mirror.py digest"; exit 1; }
[ "${1:-}" = --i-read-the-digest ] ||
    { echo "Read the files in $root/digest: a model will see them. Then: $0 --i-read-the-digest"; exit 1; }
# Not grep -q: it stops reading at once, and a tool still writing then counts as failed.
"$colony" -c 'agent help' | grep -- --private >/dev/null ||
    { echo "$colony has no private runs, so what the mirror reads would stay in the log. Update it first."; exit 1; }

# An agent already named mirror must be the private one: no log, no hosts, only the digest.
now="$(state)"
if [ -n "$now" ]; then
    made="$(/usr/bin/sqlite3 "file:$HOME/.config/colony/tuple-space.db?mode=ro" "SELECT json_extract(data, '$.private') || ' ' || json_extract(data, '$.grants') || ' ' || json_extract(data, '$.image') || ' ' || json_extract(data, '$.workdir') FROM events WHERE kind = 'AgentCreated' AND subject = 'colony://local/agent/mirror' ORDER BY seq DESC LIMIT 1")"
    [ "$made" = "1 [] localhost/colony-run:latest $root/digest" ] ||
        { echo "An agent named mirror exists but is not the private one this makes, so it stays off."; exit 1; }
fi

case "$now" in
paused) "$colony" -c 'agent resume mirror' ;;
retired) echo "The mirror agent was retired, which is for good, so it cannot be switched on."; exit 1 ;;
"")
    charter="$(sed "s/'/’/g" "$here/charter.md")"
    # No --allow-host: its container reaches nothing. launchd fires it, so its own beat is rare.
    # ponytail: launchd is the clock until the engine can fire at a time of day.
    "$colony" -c "agent new mirror --private --image run --every 30d --run-tokens 150000 --in '$root/digest' --charter '$charter'"
    ;;
esac

mkdir -p "$root/bin" "$HOME/Library/LaunchAgents"
cp "$here/mirror.py" "$here/run.sh" "$root/bin/"
sed "s|@HOME@|$HOME|" "$here/sh.colony.mirror.plist" > "$plist"
if [ -z "${MIRROR_NO_LAUNCHD:-}" ]; then
    launchctl bootout "gui/$(id -u)/sh.colony.mirror" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$plist"
fi
echo "The mirror guesses each morning at 06:50. Scores: $root/score.md"
