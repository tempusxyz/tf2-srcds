#!/usr/bin/env bash
# Keep two game versions per branch in the package: the current one (tagged latest<SUFFIX> and
# <VERSION><SUFFIX>) and the most recently published other one with a version tag. Other images
# of the same branch are deleted, including what a forced rebuild of the same game version
# replaced (left with only its date tag, which must not count as "previous").
#
# An image belongs to the branch only if all its tags are latest, <version> or <date>-<time>
# followed by exactly SUFFIX (empty on the default branch). Anything else (other branches'
# images, untagged ones, unknown tags) is never touched, and nothing is deleted unless the current
# image is found.
#
# Env: IMAGE (full image name; its last part is the package), VERSION (game version just pushed),
#      SUFFIX (tag suffix from plan.sh, may be empty), OWNER, GH_TOKEN (for gh),
#      DRY_RUN ("true" to only print)
set -euo pipefail
: "${IMAGE:?}" "${VERSION:?}" "${OWNER:?}"
SUFFIX=${SUFFIX-}
owner_type=$(gh api "/users/$OWNER" --jq .type)
scope=users; [ "$owner_type" = Organization ] && scope=orgs
base="/$scope/$OWNER/packages/container/${IMAGE##*/}/versions"

# The listing can lag slightly behind the push. Each image of this branch as {id, created_at,
# tags, bases}, where bases are its tags without SUFFIX.
for attempt in 1 2 3 4 5; do
    all=$(gh api --paginate "$base?per_page=100" | jq -s --arg s "$SUFFIX" '
        [(add // [])[]
         | .metadata.container.tags as $tags
         | select(($tags | length) > 0 and all($tags[]; endswith($s)))
         | {id, created_at, tags: $tags, bases: [$tags[] | .[0:length - ($s | length)]]}
         | select(all(.bases[]; test("^(latest|[0-9]+|[0-9]{8}-[0-9]{6})$")))]')
    current=$(jq -r --arg v "$VERSION" '
        [.[] | select(.bases | index("latest") and index($v)) | .id] | first // empty' <<<"$all")
    [ -z "$current" ] || break
    [ "$attempt" = 5 ] || sleep "${RETRY_DELAY:-10}"
done
[ -n "$current" ] || { echo "!! no image tagged latest$SUFFIX and $VERSION$SUFFIX; deleting nothing" >&2; exit 1; }

previous=$(jq -r --argjson current "$current" '
    [.[] | select(.id != $current and any(.bases[]; test("^[0-9]+$")))]
    | sort_by(.created_at) | last | .id // empty' <<<"$all")
echo ">> keeping current $current ($VERSION$SUFFIX), previous ${previous:-none}"

jq -r --arg current "$current" --arg previous "$previous" '
    .[] | select((.id | tostring) as $id | $id != $current and $id != $previous)
        | "\(.id) \(.tags | join(","))"' <<<"$all" |
while read -r id tags; do
    echo ">> deleting $id ($tags)"
    [ "${DRY_RUN:-false}" = true ] || gh api -X DELETE "$base/$id" </dev/null
done
