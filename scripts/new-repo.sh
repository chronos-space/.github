#!/usr/bin/env bash
# Create a chronos-space repo with the guardrails already in place.
#
#   ./scripts/new-repo.sh NAME --private [--team SLUG]... [--description "..."] [--clone]
#   ./scripts/new-repo.sh NAME --public  [--team SLUG]... [--description "..."] [--clone]
#
# Every repo starts from chronos-space/project-template, which brings the
# main-guard, pr-approval and secret-scan workflows, gitleaks rules and a safe
# .gitignore, plus AGENTS.md and the Claude Code guard hooks. Every repo gets
# the org's standard labels. Public repos also get everything open-source.sh
# sets up: the "Protect main" ruleset, which GitHub enforces, with the repo's
# admins as code owners, a license, the sign-off check, Scorecard and
# Dependabot. --team gives that org team write access (repeat it).
set -euo pipefail

ORG="${ORG:-chronos-space}"
TEMPLATE="${TEMPLATE:-$ORG/project-template}"
HERE=$(cd "$(dirname "$0")" && pwd)

usage() { sed -n '2,13p' "$0"; exit "${1:-0}"; }

name=
visibility=
description=
clone=0
teams=()
while [ $# -gt 0 ]; do
  case $1 in
    --private | --public) visibility=${1#--} ;;
    --description) [ $# -ge 2 ] || usage 2; description=$2; shift ;;
    --clone) clone=1 ;;
    --team) [ $# -ge 2 ] || usage 2; teams+=("$2"); shift ;;
    -h | --help) usage 0 ;;
    -*) echo "Unknown option: $1" >&2; usage 2 ;;
    *) [ -z "$name" ] || usage 2; name=$1 ;;
  esac
  shift
done

if [ -z "$name" ] || [ -z "$visibility" ]; then
  echo "Give a repo name and either --private or --public." >&2
  usage 2
fi

# Check the teams first, so a typo doesn't leave a half-set-up repo.
for team in ${teams[@]+"${teams[@]}"}; do
  gh api "orgs/$ORG/teams/$team" >/dev/null 2>&1 ||
    { echo "There's no team '$team' in $ORG (use its slug, as in github.com/orgs/$ORG/teams/SLUG)." >&2; exit 1; }
done

args=("$ORG/$name" "--$visibility" --template "$TEMPLATE")
[ -n "$description" ] && args+=(--description "$description")
gh repo create "${args[@]}"

# GitHub copies the template in the background; wait for main to appear.
for _ in $(seq 1 30); do
  gh api "repos/$ORG/$name/branches/main" >/dev/null 2>&1 && break
  sleep 2
done
gh api "repos/$ORG/$name/branches/main" >/dev/null ||
  { echo "main didn't appear on $ORG/$name. Check the repo on GitHub." >&2; exit 1; }

# Tidy up merged branches automatically.
gh api -X PATCH "repos/$ORG/$name" -F delete_branch_on_merge=true >/dev/null

for team in ${teams[@]+"${teams[@]}"}; do
  gh api -X PUT "orgs/$ORG/teams/$team/repos/$ORG/$name" -f permission=push >/dev/null
done

"$HERE/sync-labels.sh" "$name" >/dev/null

if [ "$visibility" = public ]; then
  "$HERE/open-source.sh" "$name" --merge
  rule="GitHub only lets ready pull requests, approved by a repo admin, into main (Protect main ruleset + CODEOWNERS), plus the open-source essentials (open-source.sh)"
else
  rule="main-guard undoes direct pushes and unapproved merges on main"
fi

echo
echo "Created https://github.com/$ORG/$name ($visibility)"
echo "  - $rule"
echo "  - every push is scanned for secrets (secret-scan workflow)"
for team in ${teams[@]+"${teams[@]}"}; do
  echo "  - team '$team' has write access"
done

if [ "$clone" = 1 ]; then
  gh repo clone "$ORG/$name"
fi
