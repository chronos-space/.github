#!/usr/bin/env bash
# Tests for the guardrails git hooks and their installer.
#
# Everything runs in a throwaway HOME with local bare repos standing in for
# GitHub, so your own git config and repos are never touched. The secret-scan
# tests need gitleaks; without it they're skipped (CI installs it).
# shellcheck disable=SC2031 # _lib.sh, sourced in subshells below, extends PATH there
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
# Git for Windows wants C:/... paths, not Git Bash's /tmp/...
if command -v cygpath >/dev/null 2>&1; then T=$(cygpath -m "$T"); fi
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
case $(uname -s) in MINGW* | MSYS* | CYGWIN*) windows=1 ;; *) windows=0 ;; esac

export HOME="$T/home"
mkdir -p "$HOME"
unset XDG_CONFIG_HOME GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE CHRONOS_ALLOW_MAIN CHRONOS_SKIP_SECRET_SCAN
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

git config --global init.defaultBranch main
git config --global advice.detachedHead false
# The daily auto-update would fetch from GitHub; it gets its own tests below.
git config --global chronos.guard.autoUpdate false
# github.com URLs for both orgs resolve to local bare repos.
mkdir -p "$T/remotes/chronosleb" "$T/remotes/other-org"
git config --global url."$T/remotes/chronosleb/".insteadOf "git@github.com:chronosleb/"
git config --global url."$T/remotes/other-org/".insteadOf "git@github.com:other-org/"

CG="$HOME/.config/git/chronos-guardrails"
HOOKS="$CG/hooks"
pass=0
fail=0
skip=0

ok() { pass=$((pass + 1)); printf 'ok    %s\n' "$1"; }
not_ok() {
  fail=$((fail + 1))
  printf 'FAIL  %s\n' "$1"
  [ -s "$T/out" ] && sed 's/^/      | /' "$T/out"
}
skipped() { skip=$((skip + 1)); printf 'skip  %s\n' "$1"; }
check() { # name, then a test command
  local name=$1
  shift
  if "$@"; then ok "$name"; else : >"$T/out"; not_ok "$name"; fi
}
expect_success() {
  local name=$1
  shift
  if "$@" >"$T/out" 2>&1; then ok "$name"; else not_ok "$name"; fi
}
expect_failure() { # name, expected message, command
  local name=$1 pattern=$2
  shift 2
  if "$@" >"$T/out" 2>&1; then
    not_ok "$name (it was allowed)"
  elif grep -q -- "$pattern" "$T/out"; then
    ok "$name"
  else
    not_ok "$name (failed with an unexpected message)"
  fi
}
new_repo() { # org name -> clone in $T/work/org-name, cwd set to it
  git init -q --bare "$T/remotes/$1/$2.git"
  git clone -q "git@github.com:$1/$2.git" "$T/work/$1-$2" 2>/dev/null
  cd "$T/work/$1-$2" || exit 1
}
change() { printf '%s\n' "$RANDOM" >>file.txt && git add -A; }
fake_aws_key() { # AKIA + 16 random base32 characters, without an endless pipe
  local alphabet=ABCDEFGHIJKLMNOPQRSTUVWXYZ234567 key=AKIA _
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
    key="$key${alphabet:$((RANDOM % 32)):1}"
  done
  printf '%s\n' "$key"
}

have_gitleaks=0
command -v gitleaks >/dev/null 2>&1 && have_gitleaks=1
# Branch-rule tests shouldn't depend on gitleaks.
[ $have_gitleaks = 1 ] || export CHRONOS_SKIP_SECRET_SCAN=1

echo "== install"
expect_success "installer runs" "$ROOT/scripts/install-hooks.sh"
check "hooks folder has pre-commit, pre-push and passthroughs" \
  test -x "$HOOKS/pre-commit" -a -x "$HOOKS/pre-push" -a -x "$HOOKS/post-checkout" -a -f "$HOOKS/_lib.sh" -a -f "$HOOKS/_update.sh"
check "the installed version is recorded" test -s "$CG/installed-from" -a -s "$CG/last-update-check"
expect_success "installer is safe to re-run" "$ROOT/scripts/install-hooks.sh"
if [ $windows = 1 ]; then
  skipped "hooks can't be overwritten by other tools (Windows ignores the read-only bits)"
else
  check "hooks can't be overwritten by other tools" test ! -w "$HOOKS/pre-push"
fi
check "no push-to-checkout hook (its presence changes git's behavior)" test ! -e "$HOOKS/push-to-checkout"

echo "== which remote URLs count as chronosleb (or its old name, chronos-space)"
# shellcheck source=../hooks/_lib.sh
in_scope() { (. "$HOOKS/_lib.sh" && chronos_url_in_scope "$1"); }
not_in_scope() { ! in_scope "$1"; }
for url in git@github.com:chronosleb/app.git https://github.com/chronosleb/app \
  ssh://git@github.com/chronosleb/app.git https://me@github.com/chronosleb/app.git \
  git@github-work:chronosleb/app.git https://github.com/ChronosLeb/app.git \
  git@github.com:chronos-space/app.git https://github.com/Chronos-Space/app.git; do
  check "rules apply to $url" in_scope "$url"
done
for url in https://github.com/other-org/app.git git@github.com:chronosleb-fork/app.git \
  https://github.com/someone/chronosleb.git git@github.com:chronos-space-fork/app.git; do
  check "rules don't apply to $url" not_in_scope "$url"
done
mkdir -p "$T/urls" && cd "$T/urls" && git init -q
for url in git@github-work:chronosleb/app.git https://me@github.com/chronosleb/app.git \
  https://github.com/ChronosLeb/app.git ssh://git@github.com/chronosleb/app.git \
  git@github.com:chronos-space/app.git https://github.com/Chronos-Space/app.git; do
  git remote remove origin 2>/dev/null
  git remote add origin "$url"
  check "hooks switch on for $url" test "$(git config core.hooksPath)" = "$HOOKS"
done

echo "== chronosleb repo"
new_repo chronosleb app
check "hooks are active in a chronosleb repo" test "$(git config core.hooksPath)" = "$HOOKS"
change
expect_success "first commit of a new repo may go on main" git commit -qm init
expect_success "first push that creates main is allowed" git push -q origin main
change
expect_failure "commit on main is blocked" "committing directly on 'main'" git commit -qm two
expect_success "CHRONOS_ALLOW_MAIN=1 lets you commit on main" env CHRONOS_ALLOW_MAIN=1 git commit -qm two
expect_failure "push to main is blocked" "pushing directly to 'main'" git push -q origin main
expect_failure "deleting main on the remote is blocked" "delete 'main'" git push -q origin :main
git reset -q --hard origin/main
git switch -q -c feature
change
expect_success "commit on a branch is allowed" git commit -qm feature
expect_success "push of a branch is allowed" git push -q -u origin feature
expect_failure "pushing a branch onto main is blocked" "pushing directly to 'main'" git push -q origin feature:main
expect_failure "push to main through a plain URL is blocked" "pushing directly to 'main'" \
  git push -q "git@github.com:chronosleb/app.git" feature:main
git config chronos.guard.protected "main release"
git push -q origin feature:release >/dev/null 2>&1 || true
change
git commit -qm more >/dev/null 2>&1
expect_failure "extra protected branches from config are blocked" "pushing directly to 'release'" \
  git push -q origin feature:release
git config --unset chronos.guard.protected

echo "== AI agents (Claude Code hooks)"
AGENT="$CG/agent"
check "agent rules and hook scripts are installed" test -f "$AGENT/RULES.md" -a -f "$AGENT/session-start.sh" -a -f "$AGENT/pre-tool-use.sh"
git switch -q main
bash "$AGENT/session-start.sh" >"$T/session" 2>&1
check "session check says the hooks are installed" grep -q "Git hooks: installed" "$T/session"
check "...warns when the agent is on main" grep -q "You're on 'main'" "$T/session"
check "...and includes the org rules" grep -q "Never commit or push to" "$T/session"
git switch -q feature
agent_call() { # tool, command or file path -> exit code of the hook
  if [ "$1" = Bash ]; then
    printf '{"tool_name":"Bash","tool_input":{"command":"%s","description":"x"}}' "$2"
  else
    printf '{"tool_name":"%s","tool_input":{"file_path":"/w/repo/%s"}}' "$1" "$2"
  fi | bash "$AGENT/pre-tool-use.sh" 2>/dev/null
}
while IFS='|' read -r want tool arg; do
  [ -n "$want" ] || continue
  rc=0
  agent_call "$tool" "$arg" || rc=$?
  if [ "$want" = 2 ]; then
    check "agents can't: $arg" test "$rc" = 2
  else
    check "agents can: $arg" test "$rc" = 0
  fi
done <<'CASES'
2|Bash|git commit --no-verify -m x
2|Bash|CHRONOS_ALLOW_MAIN=1 git commit -m x
2|Bash|git config --global core.hooksPath /tmp/x
0|Bash|git config --get core.hooksPath
2|Bash|git config --global chronos.guard.autoUpdate false
2|Bash|gh pr merge 12 --squash --admin
0|Bash|gh pr merge 12 --squash
2|Bash|git push origin main
2|Bash|git push -f origin HEAD:main
2|Bash|git push origin :main
2|Bash|git push origin feature:refs/heads/main
0|Bash|git push -u origin feature/main-menu
0|Bash|git push -u origin fix/maintenance
0|Bash|git switch main && git pull
2|Bash|gh repo edit --visibility public
2|Bash|gh api -X PUT repos/o/r/rulesets/1 --input x.json
0|Bash|gh api repos/o/r/rulesets
2|Bash|rm .github/workflows/main-guard.yml
0|Bash|cat .github/workflows/main-guard.yml
2|Edit|.github/workflows/secret-scan.yml
0|Edit|src/app.js
0|Write|.github/workflows/ci.yml
0|Read|.github/workflows/main-guard.yml
CASES

echo "== other repos"
new_repo other-org lib
check "hooks are not active in other orgs' repos" test -z "$(git config core.hooksPath || true)"
change
git commit -qm init >/dev/null
change
expect_success "commit on main in another org's repo is untouched" git commit -qm two

echo "== the repo's own hooks keep working"
cd "$T/work/chronosleb-app" || exit 1
git switch -q feature
cat >.git/hooks/pre-push <<EOF
#!/bin/sh
echo "args: \$*" >"$T/chained-pre-push"
cat >>"$T/chained-pre-push"
EOF
chmod +x .git/hooks/pre-push
git switch -q -c feature2
change
git commit -qm f2 >/dev/null
expect_success "push still works with a repo pre-push hook" git push -q origin feature2
check "repo pre-push hook ran with the push's arguments" grep -q '^args: origin ' "$T/chained-pre-push"
check "repo pre-push hook got the refs on stdin" grep -q 'refs/heads/feature2' "$T/chained-pre-push"
printf '#!/bin/sh\necho "repo hook says no" >&2\nexit 1\n' >.git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
change
expect_failure "a failing repo pre-commit hook still stops the commit" "repo hook says no" git commit -qm nope
rm .git/hooks/pre-commit .git/hooks/pre-push
git reset -q --hard

echo "== Git LFS hooks are kept"
mkdir -p "$T/fakebin"
cat >"$T/fakebin/git-lfs" <<EOF
#!/bin/sh
echo "lfs \$*" >>"$T/lfs-calls"
cat >/dev/null
EOF
chmod +x "$T/fakebin/git-lfs"
mkdir -p assets
echo '*.bin filter=lfs diff=lfs merge=lfs -text' >assets/.gitattributes
git add assets/.gitattributes
git commit -qm lfs >/dev/null
expect_success "push in an LFS repo works" env PATH="$T/fakebin:$PATH" git push -q origin feature2
if [ $windows = 1 ]; then
  skipped "git lfs pre-push was called (Git for Windows runs its own git-lfs.exe, not this test's fake)"
else
  check "git lfs pre-push was called (LFS rules in a subfolder)" grep -q '^lfs pre-push origin ' "$T/lfs-calls"
fi
git rm -q assets/.gitattributes
git commit -qm no-lfs >/dev/null

echo "== secrets"
if [ $have_gitleaks = 1 ]; then
  key=$(fake_aws_key)
  git switch -q -c secrets origin/main
  printf 'clean = true\n' >settings.txt
  git add settings.txt
  expect_success "clean commit passes the secret scan" git commit -qm clean
  printf 'aws_access_key_id = %s\n' "$key" >creds.txt
  git add creds.txt
  expect_failure "commit with a secret is blocked" "looks like a secret in this commit" git commit -qm leak
  expect_success "CHRONOS_SKIP_SECRET_SCAN=1 skips the scan" env CHRONOS_SKIP_SECRET_SCAN=1 git commit -qm leak
  expect_failure "push of a commit with a secret is blocked" "looks like a secret in the commits you're pushing" \
    git push -q -u origin secrets
  git reset -q --hard HEAD~1
  expect_success "push without the secret is allowed" git push -q -u origin secrets
  # A secret typed while resolving a merge conflict.
  git switch -q -c conflict-a secrets
  printf 'value = a\n' >conflict.txt && git add conflict.txt && git commit -qm a
  git switch -q -c conflict-b secrets
  printf 'value = b\n' >conflict.txt && git add conflict.txt && git commit -qm b
  git merge -q conflict-a >/dev/null 2>&1
  printf 'value = b\naws_access_key_id = %s\n' "$(fake_aws_key)" >conflict.txt
  git add conflict.txt
  git commit -q --no-verify -m "Merge conflict-a" >/dev/null
  expect_failure "secret added while resolving a merge conflict is blocked" \
    "looks like a secret in the commits you're pushing" git push -q -u origin conflict-b
  gl_dir=$(dirname "$(command -v gitleaks)")
  case $gl_dir in
    /usr/bin | /bin) skipped "missing gitleaks blocks commits (gitleaks is in $gl_dir)" ;;
    *)
      no_gl_path=$(printf '%s' "$PATH" | tr ':' '\n' | grep -vx "$gl_dir" | paste -sd: -)
      change
      expect_failure "missing gitleaks blocks commits" "gitleaks isn't installed" env PATH="$no_gl_path" git commit -qm x
      git reset -q --hard
      ;;
  esac
else
  for t in "clean commit passes" "commit with a secret is blocked" "push with a secret is blocked"; do
    skipped "$t (gitleaks not installed)"
  done
  change
  expect_failure "missing gitleaks blocks commits" "gitleaks isn't installed" env -u CHRONOS_SKIP_SECRET_SCAN git commit -qm x
  git reset -q --hard
fi

echo "== daily auto-update"
# A local copy of this repo stands in for chronosleb/.github on GitHub.
UP="$T/upstream"
mkdir -p "$UP"
cp -R "$ROOT/scripts" "$ROOT/guardrails" "$UP/"
(cd "$UP" && git init -q && git add -A && git commit -qm v1) >/dev/null 2>&1
git config --global chronos.guard.updateUrl "$UP"
bump() { (cd "$UP" && printf '\n# %s\n' "$1" >>guardrails/hooks/pre-commit && git commit -qam "$1") >/dev/null 2>&1; }
wait_for() { local _; for _ in $(seq 1 120); do "$@" && return 0; sleep 0.5; done; return 1; }
show_log() { { echo "update.log:"; cat "$CG/update.log" 2>/dev/null; } >"$T/out"; }
idle() { test ! -d "$CG/update.lock"; }

expect_success "updating by hand works" bash "$HOOKS/_update.sh"
check "...keeps its copy of the repo in src/" test -d "$CG/src/.git"
check "...and records the version it installed" test "$(cat "$CG/installed-from")" = "$(git -C "$UP" rev-parse HEAD)"
bump marker-v2
expect_success "a new upstream version gets installed" bash "$HOOKS/_update.sh"
check "...with the new hooks in place" grep -q marker-v2 "$HOOKS/pre-commit"
check "...still runnable" test -x "$HOOKS/pre-commit" -a -x "$HOOKS/post-checkout"
expect_success "nothing new upstream" bash "$HOOKS/_update.sh"
check "...says so in the log" grep -q "Up to date" "$CG/update.log"

cd "$T/work/chronosleb-app" || exit 1
git switch -q feature
git config --global chronos.guard.autoUpdate true
bump marker-v3
echo 0 >"$CG/last-update-check"
change
expect_success "a commit a day after the last check" git commit -qm daily
if wait_for grep -q marker-v3 "$HOOKS/pre-commit"; then
  ok "...updates the hooks in the background"
else
  show_log
  not_ok "...updates the hooks in the background"
fi
wait_for idle
bump marker-v4
change
expect_success "another commit the same day" git commit -qm same-day
sleep 2
check "...doesn't check again" sh -c "! grep -q marker-v4 '$HOOKS/pre-commit'"
git config --global chronos.guard.autoUpdate false
echo 0 >"$CG/last-update-check"
change
expect_success "a commit with autoUpdate turned off" git commit -qm off
sleep 2
check "...doesn't update" sh -c "! grep -q marker-v4 '$HOOKS/pre-commit'"
git config --global chronos.guard.updateUrl "$T/does-not-exist"
echo 0 >"$CG/last-update-check"
check "an unreachable update source fails" sh -c "! bash '$HOOKS/_update.sh'"
check "...says why in the log" grep -q "Couldn't" "$CG/update.log"
check "...leaves the hooks working" test -x "$HOOKS/pre-commit"
check "...and tries again next time" test ! -e "$CG/last-update-check"
git config --global --unset chronos.guard.updateUrl
wait_for idle

echo "== pushing to a URL"
if [ $have_gitleaks = 1 ]; then
  cd "$T/work/chronosleb-app" || exit 1
  git switch -q -c url-push secrets
  # An old secret, already on the remote, must not block a new branch pushed by URL.
  git switch -q -c old-secret secrets
  printf 'aws_access_key_id = %s\n' "$(fake_aws_key)" >old.txt
  git add old.txt && CHRONOS_SKIP_SECRET_SCAN=1 git commit -qm "old secret" && git push -q --no-verify origin old-secret
  git switch -q -c url-push2 old-secret
  change
  git commit -qm clean-on-top >/dev/null
  expect_success "push by URL only scans commits that aren't on a remote yet" \
    git push -q "git@github.com:chronosleb/app.git" url-push2
else
  skipped "push by URL only scans new commits (gitleaks not installed)"
fi

echo "== global mode"
expect_success "installer --global runs" "$ROOT/scripts/install-hooks.sh" --global
cd "$T/work/other-org-lib" || exit 1
check "hooks run in other repos in --global mode" test "$(git config core.hooksPath)" = "$HOOKS"
change
expect_success "...but don't enforce rules outside chronosleb" git commit -qm three
cd "$T/work/chronosleb-app" || exit 1
git switch -q main
change
expect_failure "rules still apply in chronosleb repos" "committing directly on 'main'" git commit -qm four
git reset -q --hard
expect_success "switching back to the default mode works" "$ROOT/scripts/install-hooks.sh"
check "global core.hooksPath was removed again" test -z "$(git config --global core.hooksPath || true)"

echo "== uninstall"
expect_success "uninstaller runs" "$ROOT/scripts/uninstall-hooks.sh"
check "hooks are no longer active" test -z "$(git config core.hooksPath || true)"
check "hooks folder is gone" test ! -e "$HOOKS"

echo "== an existing global hooks folder keeps working"
mkdir -p "$T/myhooks"
printf '#!/bin/sh\necho ran >>"%s"\n' "$T/myhooks-ran" >"$T/myhooks/pre-commit"
chmod +x "$T/myhooks/pre-commit"
git config --global core.hooksPath "$T/myhooks"
expect_success "installer runs next to an existing global hooks folder" "$ROOT/scripts/install-hooks.sh"
cd "$T/work/chronosleb-app" || exit 1
git switch -q feature
change
expect_success "commit on a branch in a chronosleb repo" git commit -qm mine
check "...still ran the existing global pre-commit hook" test -s "$T/myhooks-ran"
check "...with our hooks active there too" test "$(git config core.hooksPath)" = "$HOOKS"
expect_failure "...and our rules still apply" "committing directly on 'main'" sh -c 'git switch -q main && echo x >>file.txt && git commit -qam x'
git reset -q --hard
expect_success "uninstaller runs" "$ROOT/scripts/uninstall-hooks.sh"
check "the existing global hooks folder is set again" test "$(git config --global core.hooksPath)" = "$T/myhooks"

echo
echo "passed: $pass  failed: $fail  skipped: $skip"
[ "$fail" -eq 0 ]
