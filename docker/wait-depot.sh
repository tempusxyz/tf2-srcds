#!/usr/bin/env bash
# Steam can announce a TF2 version a while before the server's files are updated. When plan.sh found
# that to be the case (WAIT=true), wait until Steam serves another build than CURRENT_BUILD.
#
# Env:  WAIT           "true" to wait; otherwise ready right away
#       CURRENT_BUILD  build ID of the published image, which Steam still served
#       INTERVAL       seconds between checks (default 60)
#       MAX_WAIT       seconds after which to give up (default 1800)
#       STEAM_BUILD    command that prints Steam's build ID (default steam-build.sh)
# Out:  ready=true|false in $GITHUB_OUTPUT (or stdout). Giving up isn't an error: nothing is built
#       and the next run starts over.
set -euo pipefail
out=${GITHUB_OUTPUT:-/dev/stdout}
[ "${WAIT:-}" = true ] || { echo "ready=true" >> "$out"; exit 0; }
: "${CURRENT_BUILD:?}"
STEAM_BUILD=${STEAM_BUILD:-bash "$(cd "$(dirname "$0")" && pwd)/steam-build.sh"}
INTERVAL=${INTERVAL:-60}; MAX_WAIT=${MAX_WAIT:-1800}

while [ "$SECONDS" -lt "$MAX_WAIT" ]; do
    sleep "$INTERVAL"
    # A failed check counts as no change.
    build=$(eval "$STEAM_BUILD") || build=""
    echo ">> ${SECONDS}s: Steam serves build ${build:-unknown} (published image: $CURRENT_BUILD)" >&2
    if [ -n "$build" ] && [ "$build" != "$CURRENT_BUILD" ]; then
        echo "ready=true" >> "$out"
        exit 0
    fi
done
echo "::warning::Steam announced a new TF2 version but still serves build $CURRENT_BUILD after $((MAX_WAIT / 60)) minutes; the next run tries again"
echo "ready=false" >> "$out"
