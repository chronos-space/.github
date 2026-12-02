#!/usr/bin/env bash
# Add the guardrails to an existing chronos-space repo, or update them to the
# latest version from chronos-space/project-template. Opens a pull request.
#
#   ./scripts/add-guardrails.sh REPO [REPO...]
#
# Copies the main-guard, pr-approval and secret-scan workflows (always
# replaced with the template's version), plus .gitleaks.toml and
# .gitattributes (only if the repo doesn't have them). The workflows are short:
# they call the shared ones in chronos-space/.github, so later changes to the
# guards reach every repo without running this again.
set -euo pipefail

ORG="${ORG:-chronos-space}"
TEMPLATE="${TEMPLATE:-$ORG/project-template}"
BRANCH=chore/guardrails
WORKFLOWS=(.github/workflows/main-guard.yml .github/workflows/pr-approval.yml .github/workflows/secret-scan.yml)
IF_MISSING=(.gitleaks.toml .gitattributes)

[ $# -gt 0 ] || { sed -n '2,10p' "$0"; exit 2; }

copy_from_template() { # path: write the template's copy of it here
  mkdir -p "$(dirname "$1")"
  gh api -H "Accept: application/vnd.github.raw" "repos/$TEMPLATE/contents/$1" >"$1.tmp"
  mv "$1.tmp" "$1"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for repo in "$@"; do
  echo "== $ORG/$repo"
  info=$(gh api "repos/$ORG/$repo" --jq '[.default_branch, .size] | @tsv')
  default=$(cut -f1 <<<"$info")
  if ! gh api "repos/$ORG/$repo/branches/$default" >/dev/null 2>&1; then
    echo "   skipped: the repo has no commits yet. Push a first commit, then run this again."
    continue
  fi
  if [ "$default" != main ]; then
    echo "   note: the default branch is '$default'; main-guard only watches 'main'."
  fi

  dir="$tmp/$repo"
  gh repo clone "$ORG/$repo" "$dir" -- --quiet
  (
    cd "$dir"
    git switch --quiet -C "$BRANCH"
    for f in "${WORKFLOWS[@]}"; do
      copy_from_template "$f"
    done
    for f in "${IF_MISSING[@]}"; do
      [ -e "$f" ] || copy_from_template "$f"
    done
    git add -A
    if git diff --cached --quiet; then
      echo "   already up to date"
      exit 0
    fi
    git commit --quiet -m "Add Chronos guardrails (main-guard, pr-approval, secret-scan)" \
      -m "Synced from $TEMPLATE by chronos-space/.github scripts/add-guardrails.sh."
    git push --quiet --force-with-lease -u origin "$BRANCH"
    open_pr=$(gh pr list --head "$BRANCH" --state open --json url --jq '.[0].url // empty')
    if [ -n "$open_pr" ]; then
      echo "   updated the open pull request: $open_pr"
    else
      gh pr create --base "$default" --head "$BRANCH" \
        --title "Add Chronos guardrails" \
        --body "Adds (or updates) the org guardrails from \`$TEMPLATE\`:

- \`main-guard\`: undoes pushes to \`main\` that aren't an approved pull request, and opens an issue.
- \`pr-approval\`: shows on each pull request whether it's approved and can be merged.
- \`secret-scan\`: scans every push for secrets with gitleaks.
- \`.gitleaks.toml\` and \`.gitattributes\`: secret-scanning rules and line-ending rules (added only if missing).

The three workflows only call the shared ones in \`$ORG/.github\`, so later improvements reach this repo automatically.

See https://github.com/$ORG/.github/tree/main/guardrails"
    fi
  )
done
