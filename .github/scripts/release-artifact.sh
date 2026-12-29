#!/usr/bin/env bash
# Only promote a successful master build of this exact tagged commit.
set -euo pipefail
tag=$GITHUB_REF_NAME
sha=$(git rev-parse HEAD)
[[ $(git rev-parse "refs/tags/$tag^{commit}") == "$sha" ]]
git merge-base --is-ancestor "$sha" origin/master

if [[ $tag =~ ^apk-([0-9]{4}\.[0-9]{2}\.[0-9]{2})\.[1-9][0-9]*$ ]]; then
  day=${BASH_REMATCH[1]}
  [[ $(date -u -d "${day//./-}" +%Y.%m.%d) == "$day" ]]
  workflow=apk.yml
  prefix=apk
  # Do not roll back the live feed after newer package changes on master.
  git diff --exit-code --stat HEAD origin/master -- packages build-apk.sh openwrt.sh \
    tests docs/blackbox-vmagent.yaml .github/workflows/apk.yml
elif [[ $tag =~ ^fw-([0-9]{2}\.[0-9]{2}\.[0-9]+)-[1-9][0-9]*$ ]]; then
  version=${BASH_REMATCH[1]}
  workflow=build.yml
  prefix=flint2-$version
  echo "version=$version" >> "$GITHUB_OUTPUT"
else
  echo "Invalid release tag: $tag" >&2
  exit 1
fi

api="repos/$GITHUB_REPOSITORY/actions"
runs=$(gh api --paginate "$api/workflows/$workflow/runs?branch=master&head_sha=$sha&status=success&per_page=100" |
  jq -sr --arg sha "$sha" --arg repo "$GITHUB_REPOSITORY" '
    [.[].workflow_runs[] | select(.head_sha == $sha and .head_branch == "master"
      and .head_repository.full_name == $repo and .conclusion == "success"
      and (.event == "push" or .event == "workflow_dispatch"))]
    | sort_by(.run_number) | reverse[] | [.id, .run_number, .run_attempt] | @tsv')
while read -r run number attempt; do
  [[ -n $run ]] || break
  name=$prefix-$number-$attempt
  artifact=$(gh api "$api/runs/$run/artifacts?name=$name" |
    jq -r --arg name "$name" '.artifacts[] | select(.name == $name and (.expired | not)) | [.id, .digest] | @tsv')
  [[ -n $artifact ]] || continue
  read -r id digest <<< "$artifact"
  [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]
  echo "Promoting $name from $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$run"
  archive=$RUNNER_TEMP/release.zip
  gh api "$api/artifacts/$id/zip" > "$archive"
  echo "${digest#sha256:}  $archive" | sha256sum -c -
  unzip -q "$archive" -d build
  echo "artifact=$name" >> "$GITHUB_OUTPUT"
  exit 0
done <<< "$runs"
echo "No matching unexpired $workflow artifact for $sha ($tag). Run CI on master first." >&2
exit 1
