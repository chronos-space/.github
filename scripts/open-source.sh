#!/usr/bin/env bash
# Give a public chronos-space repo everything an open-source project needs.
#
#   ./scripts/open-source.sh REPO [--merge]
#
# The repo must already be public. Scan its whole history for secrets before
# you make it public: every past commit becomes visible.
#
# It does, in order:
#   1. settings: Discussions on, merged branches deleted, private
#      vulnerability reporting on, and the "Chronos public repos" code security
#      configuration (secret scanning with push protection, Dependabot alerts
#      and security updates, CodeQL code scanning);
#   2. the org's standard labels (sync-labels.sh);
#   3. a pull request adding what's missing: LICENSE (Apache-2.0), the
#      sign-off check (dco.yml), OpenSSF Scorecard (scorecard.yml) and
#      .github/dependabot.yml for the ecosystems it finds. --merge merges it
#      straight away with the owners' bypass;
#   4. the "Protect main" ruleset (protect-main.sh), which requires an
#      approval from a code owner and the approval and dco checks;
#   5. the repo's admins as its code owners (sync-codeowners.sh).
# Safe to re-run.
set -euo pipefail

ORG="${ORG:-chronos-space}"
HERE=$(cd "$(dirname "$0")" && pwd)
OSS="$(dirname "$HERE")/oss"
BRANCH=chore/open-source
CONFIG_NAME="Chronos public repos"

repo=
merge=0
while [ $# -gt 0 ]; do
  case $1 in
    --merge) merge=1 ;;
    -h | --help) sed -n '2,23p' "$0"; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; exit 2 ;;
    *) [ -z "$repo" ] || { echo "One repo at a time." >&2; exit 2; }; repo=$1 ;;
  esac
  shift
done
[ -n "$repo" ] || { sed -n '2,23p' "$0"; exit 2; }

info=$(gh api "repos/$ORG/$repo" --jq '[.visibility, .default_branch, .id] | @tsv')
IFS=$'\t' read -r visibility default repo_id <<<"$info"
if [ "$visibility" != public ]; then
  echo "$ORG/$repo is $visibility. Scan its history first, then make it public:" >&2
  echo "  gh repo clone $ORG/$repo /tmp/check && gitleaks git /tmp/check" >&2
  echo "  (repo Settings > Danger Zone > Change visibility), then run this again." >&2
  exit 1
fi

echo "== 1. Settings"
gh api -X PATCH "repos/$ORG/$repo" -F has_discussions=true -F delete_branch_on_merge=true >/dev/null
gh api -X PUT "repos/$ORG/$repo/private-vulnerability-reporting" >/dev/null
config_id=$(gh api "orgs/$ORG/code-security/configurations" --jq ".[] | select(.name == \"$CONFIG_NAME\") | .id")
if [ -n "$config_id" ]; then
  gh api -X POST "orgs/$ORG/code-security/configurations/$config_id/attach" \
    -f scope=selected -F "selected_repository_ids[]=$repo_id" >/dev/null
  echo "   Discussions, private vulnerability reporting, \"$CONFIG_NAME\" security configuration"
else
  echo "   Discussions and private vulnerability reporting. No \"$CONFIG_NAME\" configuration found: set up code security by hand." >&2
fi

echo "== 2. Labels"
"$HERE/sync-labels.sh" "$repo" | sed 's/^/   /'

echo "== 3. Files"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh repo clone "$ORG/$repo" "$tmp/repo" -- --quiet
cd "$tmp/repo"
git switch --quiet -C "$BRANCH"
[ -e LICENSE ] || [ -e LICENSE.md ] || [ -e LICENSE.txt ] || cp "$OSS/LICENSE" LICENSE
mkdir -p .github/workflows
for wf in dco scorecard; do
  [ -e ".github/workflows/$wf.yml" ] || cp "$OSS/workflows/$wf.yml" ".github/workflows/$wf.yml"
done
if [ ! -e .github/dependabot.yml ]; then
  {
    echo "# Weekly dependency updates, grouped per ecosystem. Add any ecosystem the"
    echo "# project starts using: https://docs.github.com/code-security/dependabot"
    echo "version: 2"
    echo "updates:"
    add() { # ecosystem
      printf '  - package-ecosystem: %s\n    directory: /\n    schedule:\n      interval: weekly\n' "$1"
      printf '    labels: ["type: dependencies"]\n    groups:\n      %s:\n        patterns: ["*"]\n' "$1"
    }
    add github-actions
    [ -e package.json ] && add npm
    { [ -e requirements.txt ] || [ -e pyproject.toml ] || [ -e setup.py ]; } && add pip
    [ -e Cargo.toml ] && add cargo
    [ -e go.mod ] && add gomod
    [ -e Gemfile ] && add bundler
    [ -e composer.json ] && add composer
    [ -e Dockerfile ] && add docker
    true
  } >.github/dependabot.yml
fi
git add -A
if git diff --cached --quiet; then
  echo "   nothing missing"
else
  # shellcheck disable=SC2016 # backticks for markdown
  changed=$(git diff --cached --name-only | sed 's/^/- `/; s/$/`/')
  git commit --quiet -s -m "Add open-source essentials" \
    -m "Added by chronos-space/.github scripts/open-source.sh."
  git push --quiet --force-with-lease -u origin "$BRANCH"
  body="## What and why

Adds what this repo needs as an open-source project, where it was missing:

$changed

- \`LICENSE\`: Apache-2.0, the org's default for code.
- \`dco.yml\`: checks that every commit in a pull request is signed off (\`git commit -s\`).
- \`scorecard.yml\`: OpenSSF Scorecard rates the repo's security practices and publishes the score.
- \`.github/dependabot.yml\`: weekly, grouped dependency updates for the ecosystems found in the repo.

## How it was tested

The same files run in chronos-space/.github. Opened by \`scripts/open-source.sh\`.

## Checklist

- [x] It does one thing, and the title says what
- [x] I tested it
- [x] No secrets, keys or personal data in the changes
- [x] Docs and README updated if behavior changed"
  pr=$(gh pr list --head "$BRANCH" --state open --json number --jq '.[0].number // empty')
  if [ -n "$pr" ]; then
    gh pr edit "$pr" --body "$body" >/dev/null
  else
    url=$(gh pr create --base "$default" --head "$BRANCH" --title "Add open-source essentials" \
      --label "type: security" --body "$body")
    pr=${url##*/}
  fi
  if [ "$merge" = 1 ]; then
    gh pr merge "$pr" --squash --admin --delete-branch >/dev/null
    echo "   merged pull request #$pr"
  else
    echo "   opened pull request #$pr. Merge it (as an owner you can merge it right away)."
  fi
fi
cd - >/dev/null

echo "== 4. Protect main"
"$HERE/protect-main.sh" "$repo" | sed 's/^/   /'

echo "== 5. Code owners"
if [ "$merge" = 1 ]; then
  "$HERE/sync-codeowners.sh" --merge "$repo" | sed 's/^/   /'
else
  "$HERE/sync-codeowners.sh" "$repo" | sed 's/^/   /'
fi

echo
echo "Done: https://github.com/$ORG/$repo"
