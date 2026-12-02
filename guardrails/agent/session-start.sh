#!/usr/bin/env bash
# Chronos guardrails: what an AI agent needs to know at the start of a session.
#
# Claude Code runs this automatically (the SessionStart hook in each repo's
# .claude/settings.json); AGENTS.md tells other agents to run it. It prints the
# state of this computer's guardrails and of the current repo, then the org's
# rules for agents (RULES.md next to this file, which updates itself daily).
set -u

AGENT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$AGENT_DIR")
HOOKS="$ROOT/hooks"
SETUP=https://github.com/chronos-space/.github#for-everyone-one-time-setup

same_dir() { [ -d "$1" ] && [ -d "$2" ] && [ "$(cd "$1" && pwd -P)" = "$(cd "$2" && pwd -P)" ]; }

echo "## Chronos Space guardrails: session check"
echo
if [ -x "$HOOKS/pre-commit" ]; then
  version=$(cut -c1-7 "$ROOT/installed-from" 2>/dev/null || echo unknown)
  echo "- Git hooks: installed (version $version); they update themselves daily."
else
  echo "- Git hooks: NOT installed. Stop and ask the human to run the one-line setup ($SETUP) before you commit anything."
fi

if [ -d "$ROOT/bin" ]; then PATH="$PATH:$(cd "$ROOT/bin" && pwd)"; fi
if command -v gitleaks >/dev/null 2>&1; then
  echo "- Secret scanner (gitleaks): $(gitleaks version 2>/dev/null)."
else
  echo "- Secret scanner (gitleaks): NOT found, so every commit will be blocked. Ask the human to run the setup ($SETUP)."
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  hooks_path=$(git config --get core.hooksPath 2>/dev/null || true)
  if [ -z "$hooks_path" ] || ! same_dir "$hooks_path" "$HOOKS"; then
    echo "- This repo does NOT use the Chronos hooks (core.hooksPath is '${hooks_path:-unset}'). Its GitHub workflows still apply. Don't change core.hooksPath."
  fi
  branch=$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)
  case $branch in
    main | master)
      echo "- You're on '$branch'. Before changing anything, create a branch: git switch -c <type>/<short-name>" ;;
    '') echo "- No branch checked out (detached HEAD). Create a branch before committing." ;;
    *) echo "- Current branch: $branch." ;;
  esac
fi

# Catch up on a missed daily update (the hooks normally start it).
stamp="$ROOT/last-update-check"
now=$(date +%s)
last=$(cat "$stamp" 2>/dev/null || true)
case $last in '' | *[!0-9]*) last=0 ;; esac
if [ -f "$HOOKS/_update.sh" ] && [ $((now - last)) -ge 86400 ] &&
  [ "$(git config --global --get chronos.guard.autoUpdate 2>/dev/null)" != false ]; then
  printf '%s\n' "$now" >"$stamp" 2>/dev/null &&
    (bash "$HOOKS/_update.sh" </dev/null >/dev/null 2>&1 &)
fi

echo
if [ -f "$AGENT_DIR/RULES.md" ]; then
  cat "$AGENT_DIR/RULES.md"
else
  echo "The org rules for agents are at https://github.com/chronos-space/.github/blob/main/guardrails/agent/RULES.md"
fi
