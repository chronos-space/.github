#!/usr/bin/env bash
# Check every chronos-space repo against the guardrails, read-only.
#
#   ./scripts/audit.sh            look back 30 days for direct pushes
#   ./scripts/audit.sh --days 90
#
# For each repo it reports:
#   rule     public repos: are the "Protect main" ruleset (and "Protect
#            development", where the repo has that branch) exactly what
#            protect-main.sh applies (ok, MISSING or DIFFERS: run
#            protect-main.sh), and does .github/CODEOWNERS list exactly the
#            repo's admins?
#   guard    are main-guard, pr-approval and secret-scan present, unchanged
#            from the template, and enabled? (Someone with write access could
#            delete or edit them; this is how you'd notice.)
#   agents   AGENTS.md has the org-rules block, the same as the template's
#   labels   how many of the org's standard labels (guardrails/labels.json) are missing
#   direct   commits on main in the period that didn't come from a pull request
#   issues   open issues opened by the guard workflows
# Then it shows how many of the free plan's Actions minutes the private repos
# have used this month (public repos are free). Every product has a $0
# budget, so if the minutes run out, workflows stop until the 1st instead of
# costing money. Reading usage needs an org owner's token.
set -euo pipefail

ORG="${ORG:-chronos-space}"
# shellcheck source=lib/rules.sh
source "$(dirname "$0")/lib/rules.sh"
TEMPLATE="${TEMPLATE:-$ORG/project-template}"
days=30
[ "${1:-}" = --days ] && days=${2:?number of days}
since=$(date -u -d "-$days days" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$days"d +%Y-%m-%dT%H:%M:%SZ)
WORKFLOWS=(main-guard pr-approval secret-scan)

raw() { gh api -H "Accept: application/vnd.github.raw" "$1" 2>/dev/null; }
hash_of() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-16; }

fingerprint() { # api path -> short hash of the file, or nothing if missing
  local content
  content=$(raw "$1") || return 0
  if [ -n "$content" ]; then printf '%s\n' "$content" | hash_of; fi
}

expected=()
for wf in "${WORKFLOWS[@]}"; do
  fp=$(fingerprint "repos/$TEMPLATE/contents/.github/workflows/$wf.yml")
  if [ -z "$fp" ]; then
    echo "Couldn't read .github/workflows/$wf.yml from $TEMPLATE. Is gh logged in?" >&2
    exit 2
  fi
  expected+=("$fp")
done

# The org-rules block every AGENTS.md should carry, and the standard labels.
block() { awk 'index($0, "<!-- chronos:org-rules:start") == 1 {on = 1} on {print} on && index($0, "<!-- chronos:org-rules:end -->") == 1 {exit}'; }
template_agents=$(raw "repos/$TEMPLATE/contents/AGENTS.md") || template_agents=""
expected_block=$(printf '%s\n' "$template_agents" | block | hash_of)
std_labels=$(jq -r '.[].name' "$(cd "$(dirname "$0")/.." && pwd)/guardrails/labels.json")

# Free Actions minutes a month on the Free plan, for private repos.
FREE_MINUTES=${FREE_MINUTES:-2000}
private_repos=()

problems=0
printf '%-28s %-8s %-22s %-40s %-8s %-8s %-8s %s\n' REPO VIS RULE GUARD AGENTS LABELS DIRECT ISSUES
while IFS=$'\t' read -r repo vis default; do
  [ "$vis" = public ] || private_repos+=("$repo")

  rule=-
  if [ "$vis" = public ]; then
    # Each ruleset as protect-main.sh would apply it: ok, MISSING or DIFFERS.
    rule=
    dco=$(has_dco "$repo" "$default")
    for file in "${RULESETS[@]}"; do
      branch=$(ruleset_branch "$file")
      if [ -n "$branch" ] && ! has_branch "$repo" "$branch"; then continue; fi
      want=$(expected_ruleset "$file" "$repo" "$dco")
      current=$(current_ruleset "$repo" "$(jq -r .name <<<"$want")")
      if [ -z "$current" ]; then
        s=MISSING
      elif same_ruleset "$current" "$want"; then
        s=ok
      else
        s=DIFFERS
      fi
      [ "$s" = ok ] || problems=$((problems + 1))
      rule+="${branch:-main}:$s "
    done
    if [ "${rule%% *}" = main:ok ]; then
      admins=$(gh api --paginate "repos/$ORG/$repo/collaborators?permission=admin&per_page=100" \
        --jq '.[] | select(.type == "User") | "@" + .login' | sort -f | tr '\n' ' ')
      owners=$(raw "repos/$ORG/$repo/contents/.github/CODEOWNERS?ref=$default" |
        sed -n 's/^\* //p' | tr ' ' '\n' | grep . | sort -f | tr '\n' ' ' || true)
      if [ "$admins" != "$owners" ]; then rule+="CODEOWNERS "; problems=$((problems + 1)); fi
    fi
    rule=${rule% }
  fi

  guard=
  if [ "$repo" != .github ]; then
    states=$(gh api "repos/$ORG/$repo/actions/workflows" --jq '.workflows[] | "\(.path)\t\(.state)"' 2>/dev/null || true)
    i=0
    for wf in "${WORKFLOWS[@]}"; do
      path=".github/workflows/$wf.yml"
      actual=$(fingerprint "repos/$ORG/$repo/contents/$path?ref=$default")
      if [ -z "$actual" ]; then
        s=missing
      elif [ "$actual" != "${expected[$i]}" ]; then
        s=changed
      elif grep -qxF "$path"$'\t'active <<<"$states"; then
        s=ok
      else
        s=disabled
      fi
      [ "$s" = ok ] || problems=$((problems + 1))
      guard+="${wf%%-*}:$s "
      i=$((i + 1))
    done
  else
    guard=-
  fi

  agents=-
  if [ "$repo" != .github ]; then
    content=$(raw "repos/$ORG/$repo/contents/AGENTS.md?ref=$default") || content=""
    if [ -z "$content" ]; then
      agents=missing
    elif [ "$(printf '%s\n' "$content" | block | hash_of)" != "$expected_block" ]; then
      agents=old
    else
      agents=ok
    fi
    [ "$agents" = ok ] || problems=$((problems + 1))
  fi

  have_labels=$(gh label list -R "$ORG/$repo" --limit 500 --json name --jq '.[].name' 2>/dev/null || true)
  missing_labels=$(grep -cvxF -f <(printf '%s\n' "$have_labels") <<<"$std_labels" || true)
  if [ "$missing_labels" = 0 ]; then labels=ok; else labels="$missing_labels-miss"; problems=$((problems + 1)); fi

  # Commits on main with no pull request behind them (root commits excluded).
  direct=0
  shas=$(gh api "repos/$ORG/$repo/commits?sha=$default&since=$since&per_page=100" \
    --jq '.[] | select((.parents | length) > 0) | .sha' 2>/dev/null || true)
  for sha in $shas; do
    prs=$(gh api "repos/$ORG/$repo/commits/$sha/pulls" --jq 'length' 2>/dev/null || echo 0)
    [ "$prs" = 0 ] && direct=$((direct + 1))
  done
  [ "$direct" = 0 ] || problems=$((problems + 1))

  issues=$(gh api "repos/$ORG/$repo/issues?state=open&per_page=100" \
    --jq '[.[] | select(.pull_request == null and .user.login == "github-actions[bot]")] | length' 2>/dev/null || echo "?")

  printf '%-28s %-8s %-22s %-40s %-8s %-8s %-8s %s\n' "$repo" "$vis" "$rule" "$guard" "$agents" "$labels" "$direct" "$issues"
done < <(gh api --paginate "orgs/$ORG/repos?per_page=100" \
  --jq '.[] | select(.archived | not) | [.name, .visibility, .default_branch] | @tsv')

# Members who haven't turned on two-factor authentication. Once the org
# requires it, GitHub removes them instead, and this stays empty.
echo
if no2fa=$(gh api --paginate "orgs/$ORG/members?filter=2fa_disabled&per_page=100" --jq '.[].login' 2>/dev/null); then
  if [ -n "$no2fa" ]; then
    echo "Members without two-factor authentication: $(tr '\n' ' ' <<<"$no2fa")"
    problems=$((problems + 1))
  else
    echo "Two-factor authentication: every member has it on."
  fi
else
  echo "Two-factor authentication: couldn't check (it needs an org owner's token)."
fi

# Actions minutes used this month by private repos. Windows minutes count
# double and macOS minutes ten times against the free minutes.
year=$(date -u +%Y)
month=$((10#$(date -u +%m)))
if usage=$(gh api "organizations/$ORG/settings/billing/usage?year=$year&month=$month" 2>/dev/null); then
  private_json=$(printf '%s\n' ${private_repos[@]+"${private_repos[@]}"} | jq -R 'select(length > 0)' | jq -s .)
  used=$(jq --argjson private "$private_json" '
    [.usageItems[]
      | select(.product == "actions" and .unitType == "Minutes")
      | select(.repositoryName as $r | $private | index($r))
      | .quantity * (if (.sku | test("macOS")) then 10 elif (.sku | test("Windows")) then 2 else 1 end)]
    | add // 0 | ceil' <<<"$usage")
  by_repo=$(jq -r --argjson private "$private_json" '
    [.usageItems[]
      | select(.product == "actions" and .unitType == "Minutes")
      | select(.repositoryName as $r | $private | index($r))]
    | group_by(.repositoryName)
    | map("\(.[0].repositoryName) \(map(.quantity) | add | ceil)") | join(", ")' <<<"$usage")
  percent=$((used * 100 / FREE_MINUTES))
  echo
  echo "Actions minutes this month (private repos): $used of $FREE_MINUTES free ($percent%)${by_repo:+: $by_repo}"
  if [ "$percent" -ge 90 ]; then
    echo "  Nearly out. At 100% the workflows stop until the 1st (budgets are \$0, so nothing is charged)."
    problems=$((problems + 1))
  elif [ "$percent" -ge 75 ]; then
    echo "  Over 75%: check which repo is using them (above), and whether its CI runs more often than it needs to."
  fi
else
  echo
  echo "Actions minutes: couldn't read the billing usage (it needs an org owner's token)."
fi

echo
echo "Looked back $days days. Problems found: $problems"
[ "$problems" -eq 0 ]
