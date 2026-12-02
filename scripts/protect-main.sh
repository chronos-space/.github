#!/usr/bin/env bash
# Apply the "Protect main" ruleset (guardrails/protect-main.json) to public
# repos in the org. GitHub enforces it server-side.
#
#   ./scripts/protect-main.sh              every public, non-archived repo
#   ./scripts/protect-main.sh repo1 repo2  only these repos
#
# Safe to re-run: an existing "Protect main" ruleset is updated in place.
# The ruleset requires a code owner's approval, so also run
# scripts/sync-codeowners.sh to make each repo's admins its code owners.
# On GitHub Free, rulesets can only be enforced on public repos, so private
# repos are skipped (they rely on the main-guard workflow instead).
set -euo pipefail

ORG="${ORG:-chronos-space}"
RULESET_FILE="$(cd "$(dirname "$0")/.." && pwd)/guardrails/protect-main.json"
NAME="$(jq -r .name "$RULESET_FILE")"

if [[ $# -gt 0 ]]; then
  repos=("$@")
else
  repos=()
  while IFS= read -r r; do repos+=("$r"); done < <(gh api --paginate "orgs/$ORG/repos?per_page=100" \
    --jq '.[] | select(.archived | not) | .name')
fi

if [[ ${#repos[@]} -eq 0 ]]; then
  echo "No repos found in $ORG."
  exit 0
fi

for repo in "${repos[@]}"; do
  visibility=$(gh api "repos/$ORG/$repo" --jq .visibility)
  if [[ "$visibility" != "public" ]]; then
    echo "skipped  $repo ($visibility; GitHub Free can't enforce rulesets here)"
    continue
  fi

  existing=$(gh api "repos/$ORG/$repo/rulesets?includes_parents=false" \
    --jq ".[] | select(.name == \"$NAME\") | .id" | head -n1)

  if [[ -n "$existing" ]]; then
    gh api -X PUT "repos/$ORG/$repo/rulesets/$existing" --input "$RULESET_FILE" >/dev/null
    echo "updated  $repo"
  else
    gh api -X POST "repos/$ORG/$repo/rulesets" --input "$RULESET_FILE" >/dev/null
    echo "created  $repo"
  fi
done
