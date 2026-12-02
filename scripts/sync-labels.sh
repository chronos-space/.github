#!/usr/bin/env bash
# Give repos the org's standard labels (guardrails/labels.json): type,
# priority, status and source. Issue forms, release notes and AI agents rely
# on them.
#
#   ./scripts/sync-labels.sh              every non-archived repo
#   ./scripts/sync-labels.sh repo1 repo2  only these repos
#
# Creates missing labels and updates colours and descriptions. GitHub's
# default labels that have a standard replacement (bug, enhancement,
# documentation, dependencies, question) are renamed, so issues keep them.
# Other labels are left alone. Safe to re-run.
set -euo pipefail

ORG="${ORG:-chronos-space}"
LABELS="$(cd "$(dirname "$0")/.." && pwd)/guardrails/labels.json"

repos=("$@")
if [ ${#repos[@]} -eq 0 ]; then
  while IFS= read -r r; do repos+=("$r"); done < <(gh api --paginate "orgs/$ORG/repos?per_page=100" \
    --jq '.[] | select(.archived | not) | .name')
fi

for repo in "${repos[@]}"; do
  have=$(gh label list -R "$ORG/$repo" --limit 500 --json name --jq '.[].name')
  created=0 renamed=0 updated=0
  while IFS=$'\t' read -r name color description old; do
    if ! grep -qxF "$name" <<<"$have"; then
      from=
      for o in $(jq -r '.[]' <<<"$old"); do
        if grep -qxF "$o" <<<"$have"; then from=$o; break; fi
      done
      if [ -n "$from" ]; then
        gh label edit "$from" -R "$ORG/$repo" --name "$name" --color "$color" --description "$description" >/dev/null
        renamed=$((renamed + 1))
      else
        gh label create "$name" -R "$ORG/$repo" --color "$color" --description "$description" >/dev/null
        created=$((created + 1))
      fi
    else
      gh label edit "$name" -R "$ORG/$repo" --color "$color" --description "$description" >/dev/null
      updated=$((updated + 1))
    fi
  done < <(jq -r '.[] | [.name, .color, .description, ((.old // []) | tojson)] | @tsv' "$LABELS")
  echo "$repo: $created created, $renamed renamed, $updated checked"
done
