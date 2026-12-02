#!/usr/bin/env bash
# Chronos guardrails: update these hooks from chronos-space/.github.
#
# The hooks start this in the background at most once a day (see
# chronos_maybe_update in _lib.sh), so everyone gets new versions without
# doing anything. It keeps a shallow copy of chronos-space/.github in
# ../src and reinstalls the hooks when that copy has moved on. Its last run is
# logged in ../update.log.
#
# Run it by hand to update right away:
#   bash ~/.config/git/chronos-guardrails/hooks/_update.sh
#
# Settings (git config --global):
#   chronos.guard.autoUpdate false   turn the daily update off
#   chronos.guard.updateUrl URL      where to update from (tests use this)
#   chronos.guard.updateBranch NAME  default: main
set -u

# Run from a copy: installing replaces this folder, and Windows can't replace
# a folder while a script inside it is still open.
if [ -z "${CHRONOS_UPDATER_COPY:-}" ]; then
  root=$(cd "$(dirname "$0")/.." && pwd)
  copy=$(mktemp "${TMPDIR:-/tmp}/chronos-update.XXXXXX") || exit 1
  cp "$0" "$copy" || exit 1
  CHRONOS_UPDATER_COPY=$copy CHRONOS_ROOT=$root exec bash "$copy" "$@"
fi
trap 'rm -f "$CHRONOS_UPDATER_COPY"' EXIT

ROOT=$CHRONOS_ROOT
SRC="$ROOT/src"
LOCK="$ROOT/update.lock"
STAMP="$ROOT/last-update-check"

# Leave the repo the hook ran in alone: drop GIT_DIR, GIT_INDEX_FILE and the
# like, and run git with no hooks of its own.
# shellcheck disable=SC2046 # one variable name per word
unset $(git rev-parse --local-env-vars 2>/dev/null)
cd "$ROOT" || exit 1
g() { git -c core.hooksPath=/dev/null -c advice.detachedHead=false "$@"; }

URL=$(git config --global --get chronos.guard.updateUrl 2>/dev/null || echo https://github.com/chronos-space/.github.git)
BRANCH=$(git config --global --get chronos.guard.updateBranch 2>/dev/null || echo main)

# One update at a time. A lock older than an hour is left over from a crash.
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null
    mkdir "$LOCK" 2>/dev/null || exit 0
  else
    exit 0
  fi
fi
trap 'rmdir "$LOCK" 2>/dev/null; rm -f "$CHRONOS_UPDATER_COPY"' EXIT

retry_soon() { # forget today's check, so the next commit tries again
  rm -f "$STAMP"
  exit 1
}

{
  echo "== $(date -u '+%Y-%m-%d %H:%M:%S') UTC, from $URL ($BRANCH)"
  if [ -d "$SRC/.git" ]; then
    if ! { g -C "$SRC" remote set-url origin "$URL" &&
      g -C "$SRC" fetch --quiet --depth 1 origin "$BRANCH" &&
      g -C "$SRC" reset --quiet --hard FETCH_HEAD &&
      g -C "$SRC" clean --quiet -fdx; }; then
      echo "Couldn't fetch the latest version."
      retry_soon
    fi
  else
    rm -rf "$SRC"
    g clone --quiet --depth 1 --branch "$BRANCH" "$URL" "$SRC" || { echo "Couldn't download the guardrails."; retry_soon; }
  fi

  new=$(g -C "$SRC" rev-parse HEAD)
  old=$(cat "$ROOT/installed-from" 2>/dev/null || true)
  if [ "$new" = "$old" ]; then
    echo "Up to date ($new)."
    exit 0
  fi
  if [ ! -x "$SRC/scripts/install-hooks.sh" ] && [ ! -f "$SRC/scripts/install-hooks.sh" ]; then
    echo "The downloaded copy has no scripts/install-hooks.sh. Leaving the hooks as they are."
    exit 1
  fi
  echo "Updating ${old:-(unknown)} -> $new"
  bash "$SRC/scripts/install-hooks.sh" --update || { echo "Install failed; will retry."; retry_soon; }
} >"$ROOT/update.log" 2>&1
