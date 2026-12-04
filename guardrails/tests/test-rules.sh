#!/usr/bin/env bash
# Tests scripts/lib/rules.sh offline: builds the expected rulesets from
# guardrails/ and compares them, with no GitHub calls.
set -euo pipefail
ORG=chronos-space
# shellcheck source=../../scripts/lib/rules.sh
source "$(dirname "$0")/../../scripts/lib/rules.sh"

fail=0
t() { # name command...: passes when the command succeeds
  local name=$1
  shift
  if "$@"; then echo "ok    $name"; else echo "FAIL  $name"; fail=1; fi
}
t_not() { # name command...: passes when the command fails
  local name=$1
  shift
  if ! "$@"; then echo "ok    $name"; else echo "FAIL  $name"; fail=1; fi
}
count() { jq "[.rules[] | select(.type == \"$2\")] | length" <<<"$1"; }
approvals() { jq '[.rules[] | select(.type == "pull_request")][0].parameters.required_approving_review_count' <<<"$1"; }

web_main=$(expected_ruleset protect-main chronos-website yes)
web_dev=$(expected_ruleset protect-development chronos-website yes)
tpl_main=$(expected_ruleset protect-main project-template no)
tpl_dev=$(expected_ruleset protect-development project-template no)
brand_main=$(expected_ruleset protect-main brand yes)

t "website main: approval, check, dco" test "$(checks_of "$web_main")" = "approval, check, $DCO_CHECK"
t "website development: check, dco" test "$(checks_of "$web_dev")" = "check, $DCO_CHECK"
t "template main: approval only (no DCO workflow)" test "$(checks_of "$tpl_main")" = approval
t "template development: no checks rule left" test "$(count "$tpl_dev" required_status_checks)" = 0
t "brand main: approval, dco (no extras)" test "$(checks_of "$brand_main")" = "approval, $DCO_CHECK"
t "main needs a code owner's approval" test "$(approvals "$web_main")" = 1
t "development needs no approvals" test "$(approvals "$web_dev")" = 0

# What GitHub returns: ids, extra defaults, checks and rules in another order.
github=$(jq '. + {id: 7, source: "chronos-space/chronos-website", source_type: "Repository"}
  | .bypass_actors[0].actor_id = null
  | .rules |= map(if .type == "pull_request"
      then .parameters += {allowed_merge_methods: ["merge"], automatic_copilot_code_review_enabled: false}
      else . end)
  | .rules |= map(if .type == "required_status_checks"
      then .parameters.required_status_checks |= (reverse | map(. + {integration_id: 15368}))
      else . end)
  | .rules |= reverse' <<<"$web_main")
t "same ruleset despite GitHub's extras" same_ruleset "$github" "$web_main"

change() { jq "$1" <<<"$github"; }
t_not "a missing check differs" same_ruleset "$(change '.rules |= map(if .type == "required_status_checks" then .parameters.required_status_checks |= map(select(.context != "check")) else . end)')" "$web_main"
t_not "code owner review off differs" same_ruleset "$(change '.rules |= map(if .type == "pull_request" then .parameters.require_code_owner_review = false else . end)')" "$web_main"
t_not "a disabled ruleset differs" same_ruleset "$(change '.enforcement = "disabled"')" "$web_main"
t_not "force pushes allowed differs" same_ruleset "$(change '.rules |= map(select(.type != "non_fast_forward"))')" "$web_main"
t_not "a bypass for everyone differs" same_ruleset "$(change '.bypass_actors += [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: "always"}]')" "$web_main"
t_not "main's rules are not development's" same_ruleset "$github" "$web_dev"

exit $fail
