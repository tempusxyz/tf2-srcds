#!/usr/bin/env bash
# Download the TF2 dedicated server with steamcmd and delete its maps.
# Runs inside the "download" stage of the Dockerfile.
#
# Env: REQUIRED_VERSION (optional; if set, must equal ServerVersion in tf/steam.inf).
set -euo pipefail
APP_ID=232250
DIR=/srv/srcds
MANIFEST="$DIR/steamapps/appmanifest_$APP_ID.acf"

# A fresh steamcmd's first run updates itself and then fails ("Missing configuration").
steamcmd +login anonymous +quit >/dev/null 2>&1 || true

# steamcmd's exit status is unreliable, so retry until the manifest says "fully installed" (4).
for attempt in 1 2 3 4 5; do
    steamcmd +force_install_dir "$DIR" +login anonymous +app_update "$APP_ID" validate +quit || true
    if grep -Eq '"StateFlags"[[:space:]]+"4"' "$MANIFEST" 2>/dev/null; then
        break
    fi
    if [ "$attempt" = 5 ]; then
        echo "!! steamcmd did not finish installing app $APP_ID" >&2
        exit 1
    fi
    echo ">> steamcmd attempt $attempt incomplete, retrying"
    sleep 15
done

BUILD_ID=$(sed -nE 's/^[[:space:]]*"buildid"[[:space:]]+"([0-9]+)".*/\1/p' "$MANIFEST" | head -1)
echo ">> installed app $APP_ID buildid $BUILD_ID: $(du -sh "$DIR" | cut -f1)"

# Empty every top-level */maps dir (subdirectories such as graphs/ or soundcache/ are left alone);
# users of the image add their own maps.
shopt -s nullglob
for maps in "$DIR"/*/maps; do
    find "$maps" -maxdepth 1 -type f -delete
done

# Steam bookkeeping that isn't needed to run the server.
rm -rf "$DIR/steamapps/downloading" "$DIR/steamapps/temp" "$DIR/steamapps/shadercache"

# Version as the engine reports it (what ISteamApps/UpToDateCheck compares against).
VERSION=$(sed -nE 's/^ServerVersion=([0-9]+).*/\1/p' "$DIR/tf/steam.inf" | head -1)
echo ">> steam.inf version: ${VERSION:-unknown}; after pruning: $(du -sh "$DIR" | cut -f1)"
[ -n "$VERSION" ] || { echo "!! no ServerVersion in tf/steam.inf" >&2; exit 1; }

# The image is tagged with REQUIRED_VERSION, so never publish a different one. Steam can announce
# a version shortly before (or after) the depot has it; the next run then retries.
if [ -n "${REQUIRED_VERSION:-}" ] && [ "$VERSION" != "$REQUIRED_VERSION" ]; then
    echo "!! downloaded version '$VERSION' != required version '$REQUIRED_VERSION'" >&2
    exit 1
fi

printf 'APP_ID=%s\nBUILD_ID=%s\nVERSION=%s\n' \
    "$APP_ID" "$BUILD_ID" "$VERSION" > "$DIR/.srcds-image"
