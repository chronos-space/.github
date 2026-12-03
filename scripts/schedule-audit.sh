#!/usr/bin/env bash
# Run audit.sh by itself once a week on an owner's laptop (Linux with systemd).
#
#   ./scripts/schedule-audit.sh install     set it up, once
#   ./scripts/schedule-audit.sh status      when it last ran, and the last report
#   ./scripts/schedule-audit.sh run         what the timer runs; add --now to
#                                           audit straight away
#   ./scripts/schedule-audit.sh uninstall
#
# Why a laptop and not GitHub Actions: the report names private repos and
# members without two-factor authentication, and this repo is public, so its
# Actions logs and issues are too. Here it uses your own `gh` login, so there's
# no token to create or renew.
#
# Missed weeks catch up by themselves: a systemd timer checks once a day, and
# at the next boot or wake-up if the laptop was off or asleep. A check does
# nothing unless the last finished audit is a week old, and waits up to 10
# minutes for the network. So the audit runs once a week, on the first day the
# laptop is on and online, and looks back to the previous audit.
#
# You get a desktop notification with the result. With problems, it stays until
# you close it; PLAYBOOK.md section 14 says what to do. Reports are kept in
# ~/.local/state/chronos-audit/ (the latest 12).
set -euo pipefail
# The reports name private repos: keep them readable by you only.
umask 077

REPO=$(cd "$(dirname "$0")/.." && pwd)
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/chronos-audit"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
NAME=chronos-audit
EVERY=$((7 * 86400))

notify() { # urgency title body
  notify-send --app-name="Chronos audit" -u "$1" "$2" "$3" 2>/dev/null || true
}

run() {
  mkdir -p "$STATE"
  chmod 700 "$STATE"
  local now last=0 days
  now=$(date +%s)
  [ -f "$STATE/last-success" ] && last=$(cat "$STATE/last-success")
  # An hour's slack, so the daily timer's random delay can't push it a day late.
  if [ "${1:-}" != --now ] && [ $((now - last)) -lt $((EVERY - 3600)) ]; then
    echo "The last audit was less than a week ago; nothing to do."
    return 0
  fi

  local i
  for i in $(seq 60); do
    if gh api rate_limit --silent 2>/dev/null; then break; fi
    if [ "$i" = 60 ]; then
      echo "Couldn't reach GitHub for 10 minutes; the timer will try again tomorrow." >&2
      return 1
    fi
    sleep 10
  done

  git -C "$REPO" pull --ff-only --quiet 2>/dev/null ||
    echo "Couldn't update $REPO; auditing with the scripts as they are."

  # Look back to the previous audit (and a day more), or 30 days the first time.
  if [ "$last" -gt 0 ]; then days=$(((now - last) / 86400 + 2)); else days=30; fi

  local report problems
  report="$STATE/audit-$(date +%Y-%m-%d-%H%M%S).txt"
  "$REPO/scripts/audit.sh" --days "$days" >"$report" 2>&1 || true
  cp "$report" "$STATE/latest.txt"
  cat "$report"

  problems=$(sed -n 's/^Looked back .*Problems found: \([0-9][0-9]*\)$/\1/p' "$report")
  if [ -z "$problems" ]; then
    notify critical "The weekly audit couldn't finish" "Report: $report"
    return 1
  fi
  echo "$now" >"$STATE/last-success"
  # Keep the latest 12 reports (their names sort by date).
  find "$STATE" -maxdepth 1 -name 'audit-*.txt' | sort -r | tail -n +13 |
    while IFS= read -r old; do rm -f -- "$old"; done

  if [ "$problems" = 0 ]; then
    notify normal "Weekly audit: all good" "Every chronos-space repo follows the rules."
  else
    notify critical "Weekly audit: $problems problem(s)" \
      "Report: $report. What to do: PLAYBOOK.md, section 14 (Weekly check)."
  fi
}

install() {
  if ! command -v systemctl >/dev/null || ! systemctl --user show-environment >/dev/null 2>&1; then
    echo "This needs Linux with systemd. Elsewhere, run ./scripts/audit.sh by hand each week." >&2
    exit 1
  fi
  local tool
  for tool in gh jq git; do
    command -v "$tool" >/dev/null || { echo "Install $tool first." >&2; exit 1; }
  done
  command -v notify-send >/dev/null ||
    { echo "Install notify-send first, for the notifications (Ubuntu and Debian: sudo apt install libnotify-bin)." >&2; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "Log in first: gh auth login" >&2; exit 1; }

  mkdir -p "$UNITS"
  cat >"$UNITS/$NAME.service" <<EOF
[Unit]
Description=Chronos Space weekly audit ($REPO/scripts/audit.sh)
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Environment="PATH=$PATH"
ExecStart=/usr/bin/env bash "$REPO/scripts/schedule-audit.sh" run
EOF
  cat >"$UNITS/$NAME.timer" <<EOF
[Unit]
Description=Check daily whether the Chronos Space weekly audit is due

[Timer]
OnCalendar=daily
RandomizedDelaySec=30min
# Run a missed check at the next boot or wake-up.
Persistent=true

[Install]
WantedBy=timers.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now "$NAME.timer" >/dev/null
  echo "Installed. The first audit runs within a day (or now: $0 run --now)."
  echo "Reports: $STATE"
}

uninstall() {
  systemctl --user disable --now "$NAME.timer" 2>/dev/null || true
  rm -f "$UNITS/$NAME.service" "$UNITS/$NAME.timer"
  systemctl --user daemon-reload 2>/dev/null || true
  echo "Removed the timer. Old reports are still in $STATE."
}

status() {
  systemctl --user list-timers "$NAME.timer" --all 2>/dev/null || true
  if [ -f "$STATE/last-success" ]; then
    echo
    echo "Last finished audit: $(date -d "@$(cat "$STATE/last-success")" 2>/dev/null || cat "$STATE/last-success")"
    echo "Report: $STATE/latest.txt"
  else
    echo "No audit has finished yet."
  fi
}

case "${1:-}" in
  run) shift; run "$@" ;;
  install) install ;;
  uninstall) uninstall ;;
  status) status ;;
  *) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
