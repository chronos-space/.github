#!/usr/bin/env bash
# Add the org guardrails to an existing chronos-space repo, or bring them up
# to date with chronos-space/project-template. Opens a pull request.
#
#   ./scripts/add-guardrails.sh REPO [REPO...]
#
# Always replaced with the template's version:
#   - the main-guard, pr-approval and secret-scan workflows. They're short:
#     they call the shared ones in chronos-space/.github, so later changes to
#     the guards reach every repo without running this again;
#   - the org-rules block in AGENTS.md (between the chronos:org-rules
#     markers). The rest of AGENTS.md is the repo's own.
# Added only if the repo doesn't have them yet:
#   AGENTS.md, CLAUDE.md, .claude/settings.json (the Claude Code guard hooks),
#   .gitleaks.toml, .gitattributes, .editorconfig, docs/adr/, and
#   .github/release.yml (release-note sections).
# It also gives the repo the org's standard labels (sync-labels.sh).
set -euo pipefail

ORG="${ORG:-chronos-space}"
TEMPLATE="${TEMPLATE:-$ORG/project-template}"
HERE=$(cd "$(dirname "$0")" && pwd)
BRANCH=chore/guardrails
WORKFLOWS=(.github/workflows/main-guard.yml .github/workflows/pr-approval.yml .github/workflows/secret-scan.yml)
IF_MISSING=(AGENTS.md CLAUDE.md .claude/settings.json .gitleaks.toml .gitattributes .editorconfig
  docs/adr/README.md docs/adr/0000-template.md .github/release.yml)
START='<!-- chronos:org-rules:start'
END='<!-- chronos:org-rules:end -->'

[ $# -gt 0 ] || { sed -n '2,19p' "$0"; exit 2; }

copy_from_template() { # path: write the template's copy of it here
  mkdir -p "$(dirname "$1")"
  gh api -H "Accept: application/vnd.github.raw" "repos/$TEMPLATE/contents/$1" >"$1.tmp"
  mv "$1.tmp" "$1"
}

# Put the template's org-rules block into an existing AGENTS.md: replace the
# old block, or add it after the first heading if there's none yet.
update_agents_block() { # template AGENTS.md, repo AGENTS.md
  local block
  block=$(mktemp)
  awk -v s="$START" -v e="$END" 'index($0, s) == 1 {on = 1} on {print} on && index($0, e) == 1 {exit}' "$1" >"$block"
  if grep -q "^$START" "$2"; then
    awk -v s="$START" -v e="$END" -v f="$block" '
      index($0, s) == 1 { while ((getline line < f) > 0) print line; skip = 1; next }
      skip && index($0, e) == 1 { skip = 0; next }
      !skip { print }' "$2" >"$2.tmp"
  else
    awk -v f="$block" '
      { print }
      !done && /^# / { print ""; while ((getline line < f) > 0) print line; done = 1 }
      END { if (!done) { print ""; while ((getline line < f) > 0) print line } }' "$2" >"$2.tmp"
  fi
  mv "$2.tmp" "$2"
  rm -f "$block"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh api -H "Accept: application/vnd.github.raw" "repos/$TEMPLATE/contents/AGENTS.md" >"$tmp/AGENTS.template.md"

for repo in "$@"; do
  echo "== $ORG/$repo"
  default=$(gh api "repos/$ORG/$repo" --jq .default_branch)
  if ! gh api "repos/$ORG/$repo/branches/$default" >/dev/null 2>&1; then
    echo "   skipped: the repo has no commits yet. Push a first commit, then run this again."
    continue
  fi
  if [ "$default" != main ]; then
    echo "   note: the default branch is '$default'; main-guard only watches 'main'."
  fi
  "$HERE/sync-labels.sh" "$repo" | sed 's/^/   labels: /'

  dir="$tmp/$repo"
  gh repo clone "$ORG/$repo" "$dir" -- --quiet
  (
    cd "$dir"
    git switch --quiet -C "$BRANCH"
    for f in "${WORKFLOWS[@]}"; do
      copy_from_template "$f"
    done
    if [ -e AGENTS.md ]; then update_agents_block "$tmp/AGENTS.template.md" AGENTS.md; fi
    for f in "${IF_MISSING[@]}"; do
      [ -e "$f" ] || copy_from_template "$f"
    done
    git add -A
    if git diff --cached --quiet; then
      echo "   already up to date"
      exit 0
    fi
    # shellcheck disable=SC2016 # backticks for markdown, not a command
    changed=$(git diff --cached --name-only | sed 's/^/- `/; s/$/`/')
    git commit --quiet -m "Add or update the Chronos guardrails" \
      -m "Synced from $TEMPLATE by chronos-space/.github scripts/add-guardrails.sh."
    git push --quiet --force-with-lease -u origin "$BRANCH"
    body="## What and why

Adds or updates the Chronos Space guardrails from \`$TEMPLATE\`:

- \`main-guard\` undoes pushes to \`main\` that aren't a ready pull request (template filled in, approved), and opens an issue.
- \`pr-approval\` shows on each pull request whether it's ready to merge.
- \`secret-scan\` scans every push for secrets with gitleaks.
- \`AGENTS.md\`, \`CLAUDE.md\` and \`.claude/settings.json\` give AI agents the org's rules and stop them from getting around the guards.

The three workflows only call the shared ones in \`$ORG/.github\`, so later improvements reach this repo automatically. Files the repo already had were left alone, except the workflows and the org-rules block in \`AGENTS.md\`.

Files in this pull request:

$changed

## How it was tested

These files are the same in every chronos-space repo. They're tested in \`$ORG/.github\` (CI on Linux, macOS and Windows) and live in \`$ORG/guardrails-sandbox\`. Opened by \`scripts/add-guardrails.sh\`.

## Checklist

- [x] It does one thing, and the title says what
- [x] I tested it
- [x] No secrets, keys or personal data in the changes
- [x] Docs and README updated if behavior changed"
    open_pr=$(gh pr list --head "$BRANCH" --state open --json number --jq '.[0].number // empty')
    if [ -n "$open_pr" ]; then
      gh pr edit "$open_pr" --body "$body" >/dev/null
      echo "   updated the open pull request #$open_pr"
    else
      gh pr create --base "$default" --head "$BRANCH" --title "Add or update the Chronos guardrails" \
        --label "type: security" --body "$body"
    fi
  )
done
