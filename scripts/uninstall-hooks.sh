#!/usr/bin/env bash
# Remove the Chronos guardrails git hooks from this machine.
set -euo pipefail

DEST_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails"
DEST="$DEST_ROOT/hooks"
ORG=chronos-space

native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

for pattern in "git@github.com:$ORG/**" "https://github.com/$ORG/**" "ssh://git@github.com/$ORG/**"; do
  git config --global --unset-all "includeIf.hasconfig:remote.*.url:$pattern.path" 2>/dev/null || true
done
if [ "$(git config --global --get core.hooksPath || true)" = "$(native_path "$DEST")" ]; then
  git config --global --unset core.hooksPath
fi
rm -rf "$DEST_ROOT"
echo "Chronos guardrails hooks removed."
