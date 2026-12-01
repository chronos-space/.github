#!/usr/bin/env bash
# Create a chronos-space repo with the guardrails already in place.
#
#   ./scripts/new-repo.sh NAME --private [--description "..."] [--clone]
#   ./scripts/new-repo.sh NAME --public  [--description "..."] [--clone]
#
# Every repo starts from chronos-space/project-template, which brings the
# main-guard and secret-scan workflows, gitleaks rules and a safe .gitignore.
# Public repos also get the "Protect main" ruleset, which GitHub enforces.
set -euo pipefail

ORG="${ORG:-chronos-space}"
TEMPLATE="${TEMPLATE:-$ORG/project-template}"
HERE=$(cd "$(dirname "$0")" && pwd)

usage() { sed -n '2,10p' "$0"; exit "${1:-0}"; }

name=
visibility=
description=
clone=0
while [ $# -gt 0 ]; do
  case $1 in
    --private | --public) visibility=${1#--} ;;
    --description) [ $# -ge 2 ] || usage 2; description=$2; shift ;;
    --clone) clone=1 ;;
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

if [ "$visibility" = public ]; then
  "$HERE/protect-main.sh" "$name"
  rule="GitHub blocks pushes to main (Protect main ruleset)"
else
  rule="the main-guard workflow undoes direct pushes to main"
fi

echo
echo "Created https://github.com/$ORG/$name ($visibility)"
echo "  - $rule"
echo "  - every push is scanned for secrets (secret-scan workflow)"

if [ "$clone" = 1 ]; then
  gh repo clone "$ORG/$name"
fi
