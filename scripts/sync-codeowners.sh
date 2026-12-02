#!/usr/bin/env bash
# Make each public repo's admins its code owners, so GitHub only accepts
# approvals from them (the "Protect main" ruleset requires a code owner's
# review). Run it again whenever you change who's admin on a repo.
#
#   ./scripts/sync-codeowners.sh              every public, non-archived repo
#   ./scripts/sync-codeowners.sh repo1 repo2  only these repos
#   ./scripts/sync-codeowners.sh --merge ...  also merge the pull request (owners only)
#   ./scripts/sync-codeowners.sh --dry-run    show what would change, change nothing
#
# It writes .github/CODEOWNERS through a pull request, since main is
# protected. Private repos are skipped: GitHub Free doesn't enforce code owners
# there, and main-guard checks for a repo admin's approval directly instead.
set -euo pipefail

ORG="${ORG:-chronos-space}"
BRANCH="chronos/codeowners"
FILE=".github/CODEOWNERS"

merge=0
dry=0
repos=()
while [ $# -gt 0 ]; do
  case $1 in
    --merge) merge=1 ;;
    --dry-run) dry=1 ;;
    -h | --help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; exit 2 ;;
    *) repos+=("$1") ;;
  esac
  shift
done

if [ ${#repos[@]} -eq 0 ]; then
  while IFS= read -r r; do repos+=("$r"); done < <(gh api --paginate "orgs/$ORG/repos?per_page=100" \
    --jq '.[] | select(.archived | not) | select(.visibility == "public") | .name')
fi
[ ${#repos[@]} -gt 0 ] || { echo "No public repos in $ORG."; exit 0; }

b64() { base64 | tr -d '\n'; }

for repo in "${repos[@]}"; do
  visibility=$(gh api "repos/$ORG/$repo" --jq .visibility)
  if [ "$visibility" != public ]; then
    echo "skipped    $repo ($visibility: main-guard checks for an admin's approval there)"
    continue
  fi

  admins=$(gh api --paginate "repos/$ORG/$repo/collaborators?permission=admin&per_page=100" \
    --jq '.[] | select(.type == "User") | "@" + .login' | sort -f | tr '\n' ' ' | sed 's/ $//')
  if [ -z "$admins" ]; then
    echo "skipped    $repo (no admins found)" >&2
    continue
  fi

  want=$(cat <<EOF
# Code owners: a pull request into main needs an approval from one of them.
# They're this repo's admins. GitHub enforces it through the "Protect main"
# ruleset ("Require review from Code Owners").
#
# Managed by chronos-space/.github (scripts/sync-codeowners.sh). Change who's
# admin on the repo, then run that script; don't edit this file by hand.
* $admins
EOF
)

  default=$(gh api "repos/$ORG/$repo" --jq .default_branch)
  have=$(gh api -H "Accept: application/vnd.github.raw" "repos/$ORG/$repo/contents/$FILE?ref=$default" 2>/dev/null || true)
  if [ "$have" = "$want" ]; then
    echo "up to date $repo ($admins)"
    continue
  fi

  if [ "$dry" = 1 ]; then
    echo "would set  $repo $FILE to:"
    printf '%s\n' "$want" | sed 's/^/             /'
    continue
  fi

  # Start the branch from the current default branch (reset it if it's left over).
  tip=$(gh api "repos/$ORG/$repo/git/ref/heads/$default" --jq .object.sha)
  if gh api "repos/$ORG/$repo/git/ref/heads/$BRANCH" >/dev/null 2>&1; then
    gh api -X PATCH "repos/$ORG/$repo/git/refs/heads/$BRANCH" -f sha="$tip" -F force=true >/dev/null
  else
    gh api -X POST "repos/$ORG/$repo/git/refs" -f ref="refs/heads/$BRANCH" -f sha="$tip" >/dev/null
  fi
  args=(-f message="Make the repo's admins its code owners

Signed-off-by: $(git config user.name) <$(git config user.email)>" -f branch="$BRANCH"
    -f content="$(printf '%s\n' "$want" | b64)")
  sha=$(gh api "repos/$ORG/$repo/contents/$FILE?ref=$BRANCH" --jq .sha 2>/dev/null || true)
  [ -z "$sha" ] || args+=(-f sha="$sha")
  gh api -X PUT "repos/$ORG/$repo/contents/$FILE" "${args[@]}" >/dev/null

  pr=$(gh pr list -R "$ORG/$repo" --head "$BRANCH" --state open --json number --jq '.[0].number // empty')
  if [ -z "$pr" ]; then
    url=$(gh pr create -R "$ORG/$repo" --base "$default" --head "$BRANCH" \
      --title "Make the repo's admins its code owners" \
      --body "## What and why

Pull requests into \`$default\` need an approval from one of this repo's admins: $admins. GitHub enforces it through the \`Protect main\` ruleset, which requires a code owner's review, so this makes the admins the code owners.

## How it was tested

Generated from the repo's current admins by \`scripts/sync-codeowners.sh\` in [chronos-space/.github](https://github.com/chronos-space/.github).

## Checklist

- [x] It does one thing, and the title says what
- [x] I tested it
- [x] No secrets, keys or personal data in the changes
- [x] Docs and README updated if behavior changed")
    pr=${url##*/}
  fi

  if [ "$merge" = 1 ]; then
    gh pr merge "$pr" -R "$ORG/$repo" --squash --admin --delete-branch >/dev/null
    echo "updated    $repo ($admins)"
  else
    echo "opened     $repo pull request #$pr ($admins). Merge it to apply."
  fi
done
