# shellcheck shell=bash
# Shared by protect-main.sh (applies the rulesets) and audit.sh (checks them).
# Source it from bash after setting ORG.
#
# Every public repo gets the same base rulesets, from guardrails/:
#   protect-main.json         main (and the default branch): strict
#   protect-development.json  development, where the repo has one: lighter
# On top, guardrails/repo-checks.json adds a repo's own required checks (its
# CI job, for example) to both. A repo can only add requirements, never drop
# the base ones. The one exception: the DCO check is left out where the repo
# has no DCO workflow, since it would never report there.

GUARDRAILS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/guardrails"
RULESETS=(protect-main protect-development)
DCO_CHECK="dco / commits are signed off"

# Does the repo have this branch?
has_branch() { # repo branch
  gh api "repos/$ORG/$1/branches/$2" --silent 2>/dev/null
}

# Does the repo run the DCO check? (Added by open-source.sh.)
has_dco() { # repo default-branch -> yes or no
  if gh api "repos/$ORG/$1/contents/.github/workflows/dco.yml?ref=$2" --silent 2>/dev/null; then
    echo yes
  else
    echo no
  fi
}

# Which branch a ruleset file is for, if the repo needs that branch to exist.
ruleset_branch() { # ruleset-file-name -> branch, or nothing
  case $1 in
    protect-development) echo development ;;
  esac
}

# The ruleset a repo should have: the base file, plus its own checks, minus
# the DCO check where it has no DCO workflow.
expected_ruleset() { # ruleset-file-name repo has-dco
  jq --arg repo "$2" --arg dco "$3" --arg dco_check "$DCO_CHECK" \
    --slurpfile extra "$GUARDRAILS/repo-checks.json" '
    ($extra[0][$repo].checks // []) as $add
    | .rules |= map(
        if .type == "required_status_checks" then
          .parameters.required_status_checks |= (
            map(select($dco == "yes" or .context != $dco_check))
            + ($add | map({context: .}))
            | unique_by(.context))
        else . end)
    # A required-checks rule with no checks left is dropped.
    | .rules |= map(select(.type != "required_status_checks"
        or (.parameters.required_status_checks | length) > 0))
  ' "$GUARDRAILS/$1.json"
}

# The repo's ruleset with this name, as GitHub has it, or nothing.
current_ruleset() { # repo name
  local id
  id=$(gh api "repos/$ORG/$1/rulesets?includes_parents=false" \
    --jq ".[] | select(.name == \"$2\") | .id" | head -n1)
  [ -n "$id" ] || return 0
  gh api "repos/$ORG/$1/rulesets/$id"
}

# Does a ruleset from GitHub match the expected one? GitHub adds defaults and
# ids, so only what the expected ruleset sets is compared.
same_ruleset() { # actual-json expected-json
  jq -n -e --argjson a "$1" --argjson e "$2" '
    def params_of($t): [$e.rules[] | select(.type == $t) | (.parameters // {}) | keys[]];
    def norm:
      { name, enforcement,
        include: (.conditions.ref_name.include // [] | sort),
        exclude: (.conditions.ref_name.exclude // [] | sort),
        # GitHub returns the org-admin role with no actor_id.
        bypass: ([.bypass_actors[]?
                  | {actor_id: (if .actor_type == "OrganizationAdmin" then null else .actor_id end),
                     actor_type, bypass_mode}]
                 | sort_by(.actor_type, .actor_id)),
        rules: ([.rules[] | .type as $t | (.parameters // {}) as $p
          | { type: $t,
              parameters: (if $t == "required_status_checks"
                then { strict: $p.strict_required_status_checks_policy,
                       checks: ([$p.required_status_checks[]?.context] | sort) }
                else ($p | with_entries(select(.key as $k | params_of($t) | index($k))))
                end) }]
          | sort_by(.type)) };
    ($a | norm) == ($e | norm)
  ' >/dev/null
}

# The required checks of a ruleset, for messages.
checks_of() { # ruleset-json
  jq -r '[.rules[] | select(.type == "required_status_checks")
    | .parameters.required_status_checks[].context] | join(", ")' <<<"$1"
}
