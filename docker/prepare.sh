#!/usr/bin/env bash
# Download the TF2 dedicated server with steamcmd and delete its maps.
# Runs inside the "download" stage of the Dockerfile.
#
# Env: REQUIRED_VERSION (optional; the oldest acceptable ServerVersion in tf/steam.inf),
#      RETRY_FOR (seconds to keep updating an older one, default 480), RETRY_INTERVAL (default 60).
set -euo pipefail
APP_ID=232250
DIR=/srv/srcds
RETRY_FOR=${RETRY_FOR:-480}; RETRY_INTERVAL=${RETRY_INTERVAL:-60}
MANIFEST="$DIR/steamapps/appmanifest_$APP_ID.acf"

# A fresh steamcmd's first run updates itself and then fails ("Missing configuration").
steamcmd +login anonymous +quit >/dev/null 2>&1 || true

# steamcmd's exit status is unreliable, so retry until the manifest says "fully installed" (4).
install() {
    local attempt
    for attempt in 1 2 3 4 5; do
        steamcmd +force_install_dir "$DIR" +login anonymous +app_info_update 1 \
            +app_update "$APP_ID" validate +quit || true
        if grep -Eq '"StateFlags"[[:space:]]+"4"' "$MANIFEST" 2>/dev/null; then
            return
        fi
        [ "$attempt" = 5 ] || { echo ">> steamcmd attempt $attempt incomplete, retrying"; sleep 15; }
    done
    echo "!! steamcmd did not finish installing app $APP_ID" >&2
    exit 1
}

# Steam can announce a version before it serves the files. wait-depot.sh normally waits for that
# before the build; this covers what it can't see, e.g. an intermediate build. Updating the
# existing install only downloads what changed. A newer version than announced is fine.
install
deadline=$((SECONDS + RETRY_FOR))
while true; do
    BUILD_ID=$(sed -nE 's/^[[:space:]]*"buildid"[[:space:]]+"([0-9]+)".*/\1/p' "$MANIFEST" | head -1)
    # Version as the engine reports it (what ISteamApps/UpToDateCheck compares against).
    VERSION=$(sed -nE 's/^ServerVersion=([0-9]+).*/\1/p' "$DIR/tf/steam.inf" | head -1)
    echo ">> installed app $APP_ID buildid $BUILD_ID, version ${VERSION:-unknown}: $(du -sh "$DIR" | cut -f1)"
    [ -n "$VERSION" ] || { echo "!! no ServerVersion in tf/steam.inf" >&2; exit 1; }
    [ -n "$BUILD_ID" ] || { echo "!! no buildid in $MANIFEST" >&2; exit 1; }
    [ -n "${REQUIRED_VERSION:-}" ] && [ "$VERSION" -lt "$REQUIRED_VERSION" ] || break
    if [ "$SECONDS" -ge "$deadline" ]; then
        echo "!! downloaded version $VERSION is older than the required $REQUIRED_VERSION" >&2
        exit 1
    fi
    echo ">> version $VERSION is older than the required $REQUIRED_VERSION, trying again in ${RETRY_INTERVAL}s"
    sleep "$RETRY_INTERVAL"
    install
done

# Empty every top-level */maps dir (subdirectories such as graphs/ or soundcache/ are left alone);
# users of the image add their own maps.
shopt -s nullglob
for maps in "$DIR"/*/maps; do
    find "$maps" -maxdepth 1 -type f -delete
done

# Steam bookkeeping that isn't needed to run the server.
rm -rf "$DIR/steamapps/downloading" "$DIR/steamapps/temp" "$DIR/steamapps/shadercache"
echo ">> after pruning: $(du -sh "$DIR" | cut -f1)"

# Read by the workflow, which tags and labels the image with what was really downloaded.
printf 'APP_ID=%s\nBUILD_ID=%s\nVERSION=%s\n' \
    "$APP_ID" "$BUILD_ID" "$VERSION" > "$DIR/.srcds-image"
