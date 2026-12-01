#!/usr/bin/env bash
# Install (or update) the Chronos guardrails git hooks on this machine.
#
#   ./scripts/install-hooks.sh            hooks run only in chronos-space repos
#   ./scripts/install-hooks.sh --global   hooks run in every repo (still only
#                                         enforce rules on chronos-space remotes)
#
# The hooks stop commits and pushes to main, and commits or pushes that
# contain secrets (using gitleaks). Remove them with ./scripts/uninstall-hooks.sh.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/guardrails/hooks"
DEST_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails"
DEST="$DEST_ROOT/hooks"
INCLUDE_FILE="$DEST_ROOT/gitconfig"
ORG=chronos-space
PATTERNS=(
  "git@github.com:$ORG/**"
  "https://github.com/$ORG/**"
  "ssh://git@github.com/$ORG/**"
)
PASSTHROUGH=(
  applypatch-msg pre-applypatch post-applypatch pre-merge-commit
  prepare-commit-msg commit-msg post-commit pre-rebase post-checkout
  post-merge post-rewrite pre-auto-gc push-to-checkout sendemail-validate
)

mode=include
force=0
for arg in "$@"; do
  case $arg in
    --global) mode=global ;;
    --force) force=1 ;;
    -h | --help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

# Paths as git on this platform expects them (Git Bash on Windows).
native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

# Conditional includes on remote URLs need git 2.36 or newer.
git_supports_include() {
  local major minor
  major=$(git --version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1/')
  minor=$(git --version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\2/')
  [ "$major" -gt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -ge 36 ]; }
}

if [ "$mode" = include ] && ! git_supports_include; then
  echo "Your git ($(git --version)) is older than 2.36, so the hooks can't be limited"
  echo "to chronos-space repos. Installing them for every repo instead (--global)."
  mode=global
fi

current_global=$(git config --global --get core.hooksPath || true)
dest_native=$(native_path "$DEST")
if [ "$mode" = global ] && [ -n "$current_global" ] && [ "$current_global" != "$dest_native" ] && [ "$force" != 1 ]; then
  echo "core.hooksPath is already set globally to: $current_global" >&2
  echo "Installing would replace it. Re-run with --force if that's fine." >&2
  exit 1
fi

# 1. Copy the hooks.
mkdir -p "$DEST"
rm -f "$DEST"/*
cp "$SRC/_lib.sh" "$SRC/pre-commit" "$SRC/pre-push" "$DEST/"
for name in "${PASSTHROUGH[@]}"; do
  cp "$SRC/_passthrough" "$DEST/$name"
done
chmod +x "$DEST"/*

# 2. Point git at them.
include_native=$(native_path "$INCLUDE_FILE")
for pattern in "${PATTERNS[@]}"; do
  git config --global --unset-all "includeIf.hasconfig:remote.*.url:$pattern.path" 2>/dev/null || true
done
if [ "$current_global" = "$dest_native" ]; then
  git config --global --unset core.hooksPath
fi

if [ "$mode" = include ]; then
  printf '# Written by chronos-space/.github scripts/install-hooks.sh\n[core]\n\thooksPath = %s\n' "$dest_native" >"$INCLUDE_FILE"
  for pattern in "${PATTERNS[@]}"; do
    git config --global "includeIf.hasconfig:remote.*.url:$pattern.path" "$include_native"
  done
  scope_note="repos with a github.com/$ORG remote"
else
  rm -f "$INCLUDE_FILE"
  git config --global core.hooksPath "$dest_native"
  scope_note="every repo (rules only apply to $ORG remotes)"
fi

echo "Chronos guardrails hooks installed in $DEST"
echo "They run in: $scope_note"
echo
if command -v gitleaks >/dev/null 2>&1; then
  echo "gitleaks: $(gitleaks version 2>/dev/null || echo found)"
else
  echo "gitleaks is NOT installed yet. Until it is, commits and pushes in"
  echo "$ORG repos will be blocked. Install it once:"
  echo "  macOS:   brew install gitleaks"
  echo "  Windows: scoop install gitleaks   (or: choco install gitleaks)"
  echo "  Linux:   download from https://github.com/gitleaks/gitleaks/releases"
fi
