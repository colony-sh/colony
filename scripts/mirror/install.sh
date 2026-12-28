#!/bin/bash
# Switch the mirror on: make its agent and run it each morning at 06:50. Safe to run again.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$HOME/.colony/mirror"
colony="${MIRROR_COLONY:-$HOME/.colony/soak/bin/colony}"

grep -qE '^\s*\[\s*[xX]\s*\]' "$root/sites.txt" 2>/dev/null ||
    { echo "Tick at least one site first: $here/mirror.py sites, then edit $root/sites.txt"; exit 1; }
[ -f "$root/digest/reading.md" ] || { echo "Write the first digest: $here/mirror.py digest"; exit 1; }
[ "${1:-}" = --i-read-the-digest ] ||
    { echo "Read the files in $root/digest: a model will see them. Then: $0 --i-read-the-digest"; exit 1; }
"$colony" -c 'agent help' | grep -q -- --private ||
    { echo "$colony has no private runs, so what the mirror reads would stay in the log. Update it first."; exit 1; }

if ! "$colony" -c 'agent list' | awk '{print $1}' | grep -qx mirror; then
    charter="$(sed "s/'/’/g" "$here/charter.md")"
    # No --allow-host: its container reaches nothing. launchd fires it, so its own beat is rare.
    # ponytail: launchd is the clock until the engine can fire at a time of day.
    "$colony" -c "agent new mirror --private --image run --every 30d --run-tokens 150000 --in '$root/digest' --charter '$charter'"
fi

mkdir -p "$root/bin" "$HOME/Library/LaunchAgents"
cp "$here/mirror.py" "$here/run.sh" "$root/bin/"
plist="$HOME/Library/LaunchAgents/sh.colony.mirror.plist"
sed "s|@HOME@|$HOME|" "$here/sh.colony.mirror.plist" > "$plist"
if [ -z "${MIRROR_NO_LAUNCHD:-}" ]; then
    launchctl bootout "gui/$(id -u)/sh.colony.mirror" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$plist"
fi
echo "The mirror guesses each morning at 06:50. Scores: $root/score.md"
