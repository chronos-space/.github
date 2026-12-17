#!/usr/bin/env bash
# Install (or update) the Chronos guardrails git hooks on this machine.
#
#   ./scripts/install-hooks.sh            hooks run only in chronosleb repos
#   ./scripts/install-hooks.sh --global   hooks run in every repo (still only
#                                         enforce rules on chronosleb remotes)
#   ./scripts/install-hooks.sh --update   reinstall, keeping the current mode
#                                         (the daily auto-update runs this)
#
# The hooks stop commits and pushes to main, and commits or pushes that
# contain secrets (using gitleaks). Remove them with ./scripts/uninstall-hooks.sh.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/guardrails/hooks"
DEST_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails"
DEST="$DEST_ROOT/hooks"
INCLUDE_FILE="$DEST_ROOT/gitconfig"
# Remote URLs that switch the hooks on (git wildmatch, case-sensitive):
# https://, ssh://, https://user@ and scp-style URLs on any host or SSH alias.
# The org was called chronos-space until 2026-12-17; clones that still use
# that name reach it through GitHub's redirect, so both names count.
PATTERNS=(
  "**/chronosleb/**"
  "*:chronosleb/**"
  "**/ChronosLeb/**"
  "*:ChronosLeb/**"
  "**/chronos-space/**"
  "*:chronos-space/**"
  "**/Chronos-Space/**"
  "*:Chronos-Space/**"
)
# Patterns written by earlier versions, removed on reinstall.
OLD_PATTERNS=(
  "git@github.com:chronos-space/**"
  "https://github.com/chronos-space/**"
  "ssh://git@github.com/chronos-space/**"
)
# Hooks with no checks of their own. They only pass the event on to the hook
# git would otherwise have run. (push-to-checkout is left out on purpose: its
# mere presence changes how git updates a checked-out branch.)
PASSTHROUGH=(
  applypatch-msg pre-applypatch post-applypatch pre-merge-commit
  prepare-commit-msg commit-msg post-commit pre-rebase post-checkout
  post-merge post-rewrite pre-auto-gc sendemail-validate
  pre-receive update post-receive post-update
)

mode=include
force=0
update=0
for arg in "$@"; do
  case $arg in
    --global) mode=global ;;
    --force) force=1 ;;
    --update) update=1 ;;
    -h | --help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

# Paths as git on this platform expects them (Git Bash on Windows).
native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

version_at_least() { # "X.Y..." major minor
  local major minor
  major=$(printf '%s' "$1" | sed -E 's/^([0-9]+)\.([0-9]+).*/\1/')
  minor=$(printf '%s' "$1" | sed -E 's/^([0-9]+)\.([0-9]+).*/\2/')
  [ "$major" -gt "$2" ] || { [ "$major" -eq "$2" ] && [ "$minor" -ge "$3" ]; }
}

git_version=$(git --version | sed -E 's/^git version ([0-9]+\.[0-9]+).*/\1/')
if [ "$mode" = include ] && ! version_at_least "$git_version" 2 36; then
  echo "Your git ($git_version) is older than 2.36, so the hooks can't be limited"
  echo "to chronosleb repos. Installing them for every repo instead (--global)."
  mode=global
fi

dest_native=$(native_path "$DEST")
current_global=$(git config --global --get core.hooksPath || true)
if [ "$update" = 1 ] && [ "$current_global" = "$dest_native" ]; then mode=global; fi
previous=$(git config --global --get chronos.guard.previousHooksPath || true)
if [ -n "$current_global" ] && [ "$current_global" != "$dest_native" ]; then
  # You already use a global hooks folder. Keep it working: our hooks run
  # its hooks wherever ours take over.
  if [ "$mode" = global ] && [ "$force" != 1 ]; then
    echo "core.hooksPath is already set globally to: $current_global" >&2
    echo "Installing with --global would replace it (its hooks would still run after" >&2
    echo "ours). Re-run with --force if that's fine." >&2
    exit 1
  fi
  previous=$current_global
fi

# 1. Copy the hooks into a new folder, then swap it in, so a git command
#    running meanwhile never sees a half-copied folder. The folder is made
#    read-only, so tools like `git lfs update --force` can't quietly replace
#    the hooks.
remove_dir() { if [ -d "$1" ]; then chmod -R u+w "$1" && rm -rf "$1"; fi; }
# Rename a folder. Windows refuses while a file in it is open (say, a hook
# that's just finishing), so keep trying for a few seconds.
rename_dir() {
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    mv "$1" "$2" 2>/dev/null && return 0
    sleep 1
  done
  mv "$1" "$2"
}
STAGE="$DEST_ROOT/hooks.new"
OLD="$DEST_ROOT/hooks.old"
remove_dir "$STAGE"
remove_dir "$OLD"
mkdir -p "$STAGE"
cp "$SRC/_lib.sh" "$SRC/_update.sh" "$SRC/pre-commit" "$SRC/pre-push" "$STAGE/"
for name in "${PASSTHROUGH[@]}"; do
  cp "$SRC/_passthrough" "$STAGE/$name"
done
chmod 555 "$STAGE"/*
if [ -d "$DEST" ] && ! rename_dir "$DEST" "$OLD"; then
  remove_dir "$STAGE"
  echo "Couldn't replace $DEST (is a git command using it?). Try again in a moment." >&2
  exit 1
fi
if ! rename_dir "$STAGE" "$DEST"; then
  rename_dir "$OLD" "$DEST" 2>/dev/null || true
  echo "Couldn't install the new hooks into $DEST." >&2
  exit 1
fi
chmod 555 "$DEST"
remove_dir "$OLD"

# The rules for AI agents and the Claude Code hook scripts that each repo's
# .claude/settings.json points to (see guardrails/agent/).
AGENT="$DEST_ROOT/agent"
remove_dir "$AGENT.new"
mkdir -p "$AGENT.new"
cp "$ROOT/guardrails/agent/RULES.md" "$ROOT/guardrails/agent/session-start.sh" \
  "$ROOT/guardrails/agent/pre-tool-use.sh" "$AGENT.new/"
chmod 755 "$AGENT.new"/*.sh
remove_dir "$AGENT.old"
if [ -d "$AGENT" ]; then rename_dir "$AGENT" "$AGENT.old"; fi
rename_dir "$AGENT.new" "$AGENT"
remove_dir "$AGENT.old"

# Remember which version this is, and start the daily update clock (see
# hooks/_update.sh).
git -C "$ROOT" rev-parse HEAD >"$DEST_ROOT/installed-from" 2>/dev/null || echo unknown >"$DEST_ROOT/installed-from"
date +%s >"$DEST_ROOT/last-update-check"

# 2. Point git at them.
include_native=$(native_path "$INCLUDE_FILE")
for pattern in "${PATTERNS[@]}" "${OLD_PATTERNS[@]}"; do
  git config --global --unset-all "includeIf.hasconfig:remote.*.url:$pattern.path" 2>/dev/null || true
done
if [ -n "$previous" ]; then
  git config --global chronos.guard.previousHooksPath "$previous"
else
  git config --global --unset chronos.guard.previousHooksPath 2>/dev/null || true
fi

if [ "$mode" = include ]; then
  # Our include overrides core.hooksPath only in chronosleb repos; put back
  # a global hooks folder we replaced earlier in --global mode.
  if [ "$current_global" = "$dest_native" ]; then
    if [ -n "$previous" ]; then
      git config --global core.hooksPath "$previous"
    else
      git config --global --unset core.hooksPath
    fi
  fi
  printf '# Written by chronosleb/.github scripts/install-hooks.sh\n[core]\n\thooksPath = %s\n' "$dest_native" >"$INCLUDE_FILE"
  for pattern in "${PATTERNS[@]}"; do
    git config --global "includeIf.hasconfig:remote.*.url:$pattern.path" "$include_native"
  done
  scope_note="repos with a chronosleb remote"
else
  rm -f "$INCLUDE_FILE"
  git config --global core.hooksPath "$dest_native"
  scope_note="every repo (rules only apply to chronosleb remotes)"
fi

echo "Chronos guardrails hooks installed in $DEST"
echo "They run in: $scope_note"
if [ "$(git config --global --get chronos.guard.autoUpdate || true)" = false ]; then
  echo "Daily auto-update: off (git config --global chronos.guard.autoUpdate false)"
else
  echo "Daily auto-update: on, from chronosleb/.github"
fi
if [ -n "$previous" ]; then
  echo "Your existing global hooks ($previous) still run after ours."
fi
echo
# gitleaks from setup-laptop.sh lives next to the hooks (see hooks/_lib.sh).
if [ -d "$DEST_ROOT/bin" ]; then PATH="$PATH:$(cd "$DEST_ROOT/bin" && pwd)"; fi
if command -v gitleaks >/dev/null 2>&1; then
  gl_version=$(gitleaks version 2>/dev/null | sed -E 's/^v//')
  if version_at_least "${gl_version:-0.0}" 8 19; then
    echo "gitleaks: $gl_version"
  else
    echo "gitleaks ${gl_version:-(unknown version)} is too old: version 8.19 or newer is needed."
    echo "Until you upgrade it, commits and pushes in chronosleb repos will be blocked."
  fi
else
  echo "gitleaks is NOT installed yet. Until it is, commits and pushes in"
  echo "chronosleb repos will be blocked. Install it once:"
  echo "  macOS:   brew install gitleaks"
  echo "  Windows: scoop install gitleaks   (or: choco install gitleaks)"
  echo "  Linux:   download from https://github.com/gitleaks/gitleaks/releases"
fi
