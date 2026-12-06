#!/usr/bin/env bash
# Decide whether the TF2 image needs building: compare the version Steam requires servers to run
# (ISteamApps/UpToDateCheck) with the steam.required_version label on <image>:latest. Branch builds (BRANCH
# set) are manual and always build; all their tags get a "-<sanitized branch>" suffix.
#
# Env:  IMAGE   full image name, e.g. ghcr.io/owner/tf2-srcds (required; lowercased)
#       FORCE   "true" to build without comparing (default false)
#       BRANCH  branch name for a branch build; empty on the default branch
#       SKOPEO  skopeo command (default "skopeo")
#       REGISTRY_USER / REGISTRY_PASSWORD  optional credentials for skopeo
# Out:  build=true|false, version=<n>, suffix=<tag suffix, empty on the default
#       branch>, image=<lowercased IMAGE>, new_version=true|false (Steam's version differs from
#       the one on latest<suffix>, or there is none) in $GITHUB_OUTPUT (or stdout)
set -euo pipefail
: "${IMAGE:?}"
FORCE=${FORCE:-false}; SKOPEO=${SKOPEO:-skopeo}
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

# Unreadable means "not published yet" (or a registry problem, where a rebuild does no harm).
inspect() { $SKOPEO inspect --retry-times 3 --no-tags "${creds[@]}" "docker://$image:$1" 2>/dev/null; }
current="" digest=""
if info=$(inspect "latest$suffix"); then
    current=$(jq -r '.Labels["steam.required_version"] // empty' <<<"$info")
    digest=$(jq -r '.Digest // empty' <<<"$info")
fi

new_version=false
[ "$version" = "$current" ] || new_version=true

build=true
if [ "$FORCE" = true ]; then action="build (forced)"
elif [ -n "$suffix" ]; then action="build (branch)"
elif [ -z "$current" ]; then action="build (no image / no label)"
elif [ "$version" != "$current" ]; then action="build (outdated)"
# A run cancelled mid-push can leave latest moved but not the version tag.
elif [ "$(inspect "$version$suffix" | jq -r '.Digest // empty')" != "$digest" ]; then
    action="build (version tag missing or elsewhere)"
else action="up to date"; build=false
fi
echo ">> steam=$version image=${current:-none} (tag suffix: ${suffix:-none}) -> $action" >&2

printf 'build=%s\nversion=%s\nsuffix=%s\nimage=%s\nnew_version=%s\n' \
    "$build" "$version" "$suffix" "$image" "$new_version" >> "${GITHUB_OUTPUT:-/dev/stdout}"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '| Steam version | image version | action |\n|---|---|---|\n| %s | %s | %s |\n' \
    "$version" "${current:-none}" "$action" >> "$GITHUB_STEP_SUMMARY"
