#!/usr/bin/env bash
# Apply the org's branch rules to public repos in the org. GitHub enforces
# them server-side.
#
#   ./scripts/protect-main.sh                  every public, non-archived repo
#   ./scripts/protect-main.sh repo1 repo2      only these repos
#   ./scripts/protect-main.sh --dry-run [...]  show what it would apply, change nothing
#
# Each repo gets (see scripts/lib/rules.sh):
#   "Protect main"         guardrails/protect-main.json, on main: a pull
#                          request approved by a code owner, and the checks
#   "Protect development"  guardrails/protect-development.json, on development
#                          where the repo has that branch: a pull request and
#                          the checks, no approval needed
#   plus the repo's own required checks from guardrails/repo-checks.json, on
#   both. The DCO check is required only where the repo has the DCO workflow.
#
# After changing any of those files, run it again with no arguments: it
# brings every repo up to date. Safe to re-run: existing rulesets are updated
# in place. scripts/audit.sh reports any repo that differs.
#
# The main ruleset requires a code owner's approval, so also run
# scripts/sync-codeowners.sh to make each repo's admins its code owners.
# On GitHub Free, rulesets can only be enforced on public repos, so private
# repos are skipped (they rely on the main-guard workflow instead).
set -euo pipefail

ORG="${ORG:-chronos-space}"
# shellcheck source=lib/rules.sh
source "$(dirname "$0")/lib/rules.sh"

dry_run=
if [[ "${1:-}" == --dry-run ]]; then
  dry_run=1
  shift
fi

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
  read -r visibility default < <(gh api "repos/$ORG/$repo" --jq '"\(.visibility) \(.default_branch)"')
  if [[ "$visibility" != "public" ]]; then
    echo "skipped  $repo ($visibility; GitHub Free can't enforce rulesets here)"
    continue
  fi
  dco=$(has_dco "$repo" "$default")

  for file in "${RULESETS[@]}"; do
    branch=$(ruleset_branch "$file")
    if [[ -n "$branch" ]] && ! has_branch "$repo" "$branch"; then
      continue
    fi
    want=$(expected_ruleset "$file" "$repo" "$dco")
    name=$(jq -r .name <<<"$want")
    checks=$(checks_of "$want")
    current=$(current_ruleset "$repo" "$name")

    if [[ -n "$current" ]] && same_ruleset "$current" "$want"; then
      echo "ok       $repo: $name (checks: ${checks:-none})"
      continue
    fi
    action=created
    [[ -n "$current" ]] && action=updated
    if [[ -n "$dry_run" ]]; then
      echo "would be $action  $repo: $name (checks: ${checks:-none})"
      continue
    fi
    if [[ -n "$current" ]]; then
      gh api -X PUT "repos/$ORG/$repo/rulesets/$(jq -r .id <<<"$current")" --input - <<<"$want" >/dev/null
    else
      gh api -X POST "repos/$ORG/$repo/rulesets" --input - <<<"$want" >/dev/null
    fi
    echo "$action  $repo: $name (checks: ${checks:-none})"
  done
done
