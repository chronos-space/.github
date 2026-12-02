#!/usr/bin/env bash
# Chronos guardrails: stop AI agents from getting around the guardrails.
#
# Claude Code runs this before every shell command (the PreToolUse hook in
# each repo's .claude/settings.json), with the tool call as JSON on stdin.
# Exit code 2 blocks the command and shows the agent the reason. The git hooks
# and GitHub workflows still enforce the same rules; this stops an agent from
# trying, and tells it what to do instead.
set -u

input=$(cat)

block() {
  printf '[chronos-guard] Blocked: %s\n%s\nThe org rules: https://github.com/chronos-space/.github/blob/main/guardrails/agent/RULES.md\n' "$1" "$2" >&2
  exit 2
}
has() { printf '%s' "$input" | grep -Eq -- "$1"; }

GUARD_FILES='\.github/workflows/(main-guard|pr-approval|secret-scan|dco|scorecard)\.yml'

# File edits: only the guard workflows are off limits.
if has '"tool_name" *: *"(Edit|Write|MultiEdit|NotebookEdit)"'; then
  has "\"file_path\" *: *\"[^\"]*$GUARD_FILES\"" &&
    block "the guard workflows are managed by chronos-space/.github." \
      "Don't edit them. If one seems wrong, open an issue in chronos-space/.github."
  exit 0
fi

# Everything else below is about shell commands.
has '"tool_name" *: *"Bash"' || exit 0

# A segment of one shell command: no ; & | in between.
seg='[^;&|]*'

has "--no-verify" &&
  block "--no-verify skips the git hooks that keep secrets and direct commits out of main." \
    "Fix what the hook complains about, or stop and tell the human what it said."

has "CHRONOS_(ALLOW_MAIN|SKIP_SECRET_SCAN)" &&
  block "the CHRONOS_* overrides are for humans, in rare cases, not for agents." \
    "Work on a branch, and fix whatever the secret scan found. Ask the human if you're stuck."

if has "(core\\.hooksPath|chronos\\.guard\\.|uninstall-hooks)" && ! has "config$seg(--get|--list|-l )"; then
  block "changing how the git hooks are set up is off limits for agents." \
    "If the hooks seem broken, tell the human; they can re-run the setup."
fi

has "gh${seg} pr${seg} merge${seg}--admin" &&
  block "gh pr merge --admin skips the approval rules." \
    "Ask a repo admin to review and approve the pull request."

has "git${seg} push${seg}([ :+]|refs/heads/)(main|master)([ \"';|&)]|\\\\|\$)" &&
  block "pushing to main. Main only changes through approved pull requests." \
    "Push your branch instead (git push -u origin <branch>) and open a pull request (gh pr create)."

has "gh${seg} repo${seg} (edit|delete|rename|archive)|gh${seg} api${seg}(rulesets|/protection|/actions/permissions|/collaborators|/teams|/private-vulnerability-reporting|/code-security)${seg}(-X|--method) *(PUT|PATCH|POST|DELETE)|gh${seg} api${seg}(-X|--method) *(PUT|PATCH|POST|DELETE)${seg}(rulesets|/protection|/actions/permissions|/collaborators|/teams|/private-vulnerability-reporting|/code-security)" &&
  block "changing repo settings, permissions or protection rules is for the org's owners." \
    "Describe the change you think is needed and ask the human."

has "$GUARD_FILES" &&
  has "(>|tee |sed -i|perl -i|rm |mv |cp |git${seg} rm)" &&
  block "the guard workflows are managed by chronos-space/.github." \
    "Don't edit, move or delete them. If one seems wrong, open an issue in chronos-space/.github."

exit 0
