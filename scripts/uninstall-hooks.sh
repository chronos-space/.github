#!/usr/bin/env bash
# Remove the Chronos guardrails git hooks from this machine, and put back any
# global hooks folder you had before. This also removes what lives next to
# them: the auto-update copy of chronosleb/.github, and gitleaks if
# setup-laptop.sh installed it there.
set -euo pipefail

DEST_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails"
DEST="$DEST_ROOT/hooks"

native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

for pattern in "**/chronosleb/**" "*:chronosleb/**" "**/ChronosLeb/**" "*:ChronosLeb/**" \
  "**/chronos-space/**" "*:chronos-space/**" "**/Chronos-Space/**" "*:Chronos-Space/**" \
  "git@github.com:chronos-space/**" "https://github.com/chronos-space/**" "ssh://git@github.com/chronos-space/**"; do
  git config --global --unset-all "includeIf.hasconfig:remote.*.url:$pattern.path" 2>/dev/null || true
done

previous=$(git config --global --get chronos.guard.previousHooksPath || true)
if [ "$(git config --global --get core.hooksPath || true)" = "$(native_path "$DEST")" ]; then
  if [ -n "$previous" ]; then
    git config --global core.hooksPath "$previous"
  else
    git config --global --unset core.hooksPath
  fi
fi
git config --global --unset chronos.guard.previousHooksPath 2>/dev/null || true

if [ -d "$DEST_ROOT" ]; then chmod -R u+w "$DEST_ROOT"; fi
rm -rf "$DEST_ROOT"
echo "Chronos guardrails hooks removed."
