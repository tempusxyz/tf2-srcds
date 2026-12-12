#!/usr/bin/env bash
# Print the build ID of the TF2 server (app 232250) that Steam currently serves on its public
# branch, without downloading it. Every call uses a fresh steamcmd container, so the answer never
# comes from steamcmd's cache. Fails if there is no usable answer.
#
# Env: STEAMCMD_IMAGE (default: the Dockerfile's BASE)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
image=${STEAMCMD_IMAGE:-$(sed -n 's/^ARG BASE=//p' "$here/Dockerfile")}

# steamcmd is a 32-bit program, and Docker's default seccomp profile (since 29.4) blocks the socketcall
# those use for networking, hence unconfined (builds don't have that restriction). --init so that
# the timeout's signal stops the container. steamcmd's first run updates itself and then fails, and its
# exit status is unreliable, so only the output counts.
info=$(timeout -k 10 120 docker run --rm --init --security-opt seccomp=unconfined \
    --entrypoint bash "$image" -c '
    steamcmd +login anonymous +quit >/dev/null 2>&1
    steamcmd +login anonymous +app_info_update 1 +app_info_print 232250 +quit' 2>&1 </dev/null) || true
# "branches" { "public" { "buildid" "<n>"
build=$(awk '$1 == "\"branches\"" { b = 1 } b && $1 == "\"public\"" { p = 1 }
             p && $1 == "\"buildid\"" && !done { gsub(/"/, "", $2); print $2; done = 1 }' <<<"$info")
[[ "$build" =~ ^[0-9]+$ ]] || {
    echo "!! could not get the TF2 server's build ID from Steam; the end of steamcmd's output:" >&2
    tail -n 15 <<<"$info" >&2
    exit 1
}
echo "$build"
