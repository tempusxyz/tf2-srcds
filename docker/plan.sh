#!/usr/bin/env bash
# Decide whether the TF2 image needs building. It does when Steam requires servers to run a newer
# version (ISteamApps/UpToDateCheck) than <image>:latest has, or serves another build of the server
# than the one in it (an update without a new version, or a rollback). Both are read from the
# image's labels: steam.required_version, the version it contains, and steam.build_id. Branch
# builds (BRANCH set) are manual and always build; all their tags get a "-<sanitized branch>" suffix.
#
# Env:  IMAGE   full image name, e.g. ghcr.io/owner/tf2-srcds (required; lowercased)
#       FORCE   "true" to build without comparing (default false)
#       BRANCH  branch name for a branch build; empty on the default branch
#       SKOPEO  skopeo command (default "skopeo")
#       STEAM_BUILD  command that prints Steam's build ID (default steam-build.sh)
#       REGISTRY_USER / REGISTRY_PASSWORD  optional credentials for skopeo
# Out:  in $GITHUB_OUTPUT (or stdout):
#       build=true|false
#       version=<the version Steam requires; the download can turn out newer>
#       suffix=<tag suffix, empty on the default branch>
#       image=<lowercased IMAGE>
#       current_version=, current_build=<what latest<suffix> contains, empty if unknown>
#       wait=true|false (Steam requires a newer version, but still serves the build in
#       latest<suffix>: see wait-depot.sh)
set -euo pipefail
: "${IMAGE:?}"
FORCE=${FORCE:-false}; SKOPEO=${SKOPEO:-skopeo}
STEAM_BUILD=${STEAM_BUILD:-bash "$(cd "$(dirname "$0")" && pwd)/steam-build.sh"}
image=$(printf '%s' "$IMAGE" | tr '[:upper:]' '[:lower:]')

creds=()
if [ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_PASSWORD:-}" ]; then
    creds=(--creds "$REGISTRY_USER:$REGISTRY_PASSWORD")
fi

# Tags allow [A-Za-z0-9_.-], up to 128 characters. A leading digit gets a "b" prefix, because
# <version>-<digits> could be mistaken for a <date>-<time> tag (cleanup.sh tells them apart).
suffix=""
if [ -n "${BRANCH:-}" ]; then
    branch=$(printf '%s' "$BRANCH" | LC_ALL=C tr -c 'A-Za-z0-9_.-' '-' | cut -c1-100)
    case "$branch" in [0-9]*) branch="b$branch" ;; esac
    suffix="-$branch"
fi

version=$(curl -fsS --retry 5 --retry-all-errors \
    "https://api.steampowered.com/ISteamApps/UpToDateCheck/v1?appid=440&version=0" \
    | jq -er '.response.required_version') \
    || { echo "!! could not get the TF2 version from Steam" >&2; exit 1; }
[[ "$version" =~ ^[0-9]+$ ]] || { echo "!! unexpected Steam version '$version'" >&2; exit 1; }

# Without it only the versions are compared.
steam_build=$(eval "$STEAM_BUILD") || steam_build=""

# Unreadable means "not published yet" (or a registry problem, where a rebuild does no harm).
inspect() { $SKOPEO inspect --retry-times 3 --no-tags "${creds[@]}" "docker://$image:$1" 2>/dev/null; }
current="" current_build="" digest=""
if info=$(inspect "latest$suffix"); then
    current=$(jq -r '.Labels["steam.required_version"] // empty' <<<"$info")
    current_build=$(jq -r '.Labels["steam.build_id"] // empty' <<<"$info")
    digest=$(jq -r '.Digest // empty' <<<"$info")
fi

[[ "$current" =~ ^[0-9]+$ ]] || current=""
[[ "$current_build" =~ ^[0-9]+$ ]] || current_build=""

wait=false
if [ -n "$current" ] && [ "$version" -gt "$current" ] \
        && [ -n "$current_build" ] && [ "$steam_build" = "$current_build" ]; then
    wait=true
fi

build=true
if [ "$FORCE" = true ]; then action="build (forced)"
elif [ -n "$suffix" ]; then action="build (branch)"
elif [ -z "$current" ]; then action="build (no image / no label)"
elif [ "$version" -gt "$current" ]; then action="build (outdated)"
elif [ -n "$steam_build" ] && [ -n "$current_build" ] && [ "$steam_build" != "$current_build" ]; then
    action="build (new build)"
# A run cancelled mid-push can leave latest moved but not the version tag.
elif [ "$(inspect "$current$suffix" | jq -r '.Digest // empty')" != "$digest" ]; then
    action="build (version tag missing or elsewhere)"
else action="up to date"; build=false
fi
[ "$wait" = false ] || action+=", once Steam serves it"
echo ">> steam=$version (build ${steam_build:-unknown}) image=${current:-none} (build ${current_build:-unknown}) (tag suffix: ${suffix:-none}) -> $action" >&2

printf 'build=%s\nversion=%s\nsuffix=%s\nimage=%s\ncurrent_version=%s\ncurrent_build=%s\nwait=%s\n' \
    "$build" "$version" "$suffix" "$image" "$current" "$current_build" "$wait" >> "${GITHUB_OUTPUT:-/dev/stdout}"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '| Steam version (build) | image version (build) | action |\n|---|---|---|\n| %s (%s) | %s (%s) | %s |\n' \
    "$version" "${steam_build:-unknown}" "${current:-none}" "${current_build:-unknown}" "$action" >> "$GITHUB_STEP_SUMMARY"
