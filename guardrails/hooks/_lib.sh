# shellcheck shell=bash
# Shared helpers for the Chronos guardrails git hooks.
#
# Installed by scripts/install-hooks.sh and sourced by every hook in this
# folder. Kept compatible with bash 3.2 (macOS) and Git Bash (Windows).

# Remote URLs that the guardrails apply to (extended regex, case-insensitive).
# Override with: git config --global chronos.guard.scope '<regex>'
CHRONOS_DEFAULT_SCOPE='github\.com[:/]chronos-space/'

# Branches that only change through pull requests.
# Override with: git config --global chronos.guard.protected 'main release'
CHRONOS_DEFAULT_PROTECTED='main master'

chronos_say() { printf '[chronos-guard] %s\n' "$*" >&2; }

# Print a message box and stop the git command.
chronos_block() {
  {
    printf '\n[chronos-guard] BLOCKED: %s\n' "$1"
    shift
    for line in "$@"; do printf '    %s\n' "$line"; done
    printf '\n'
  } >&2
  exit 1
}

chronos_scope() {
  git config --get chronos.guard.scope 2>/dev/null || printf '%s' "$CHRONOS_DEFAULT_SCOPE"
}

# True if the URL belongs to a guarded org.
chronos_url_in_scope() {
  [ -n "$1" ] || return 1
  printf '%s\n' "$1" | grep -Eiq -- "$(chronos_scope)"
}

# URLs of one remote (or all remotes): both as configured and after any
# url.<base>.insteadOf rewrite.
chronos_remote_urls() {
  local remote
  if [ -n "${1:-}" ]; then
    git config --get-all "remote.$1.url" 2>/dev/null
    git config --get-all "remote.$1.pushurl" 2>/dev/null
    git remote get-url --all "$1" 2>/dev/null
    git remote get-url --push --all "$1" 2>/dev/null
  else
    git remote 2>/dev/null | while read -r remote; do
      [ -n "$remote" ] && chronos_remote_urls "$remote"
    done
  fi
}

# True if any remote of the current repo points at a guarded org.
chronos_repo_in_scope() {
  chronos_remote_urls | grep -Eiq -- "$(chronos_scope)"
}

# True if the remote we're pushing to is guarded. $1 is the remote name (or a
# URL when pushing to a URL directly), $2 the URL git passes to the hook.
chronos_remote_in_scope() {
  chronos_url_in_scope "$2" && return 0
  chronos_url_in_scope "$1" && return 0
  chronos_remote_urls "$1" | grep -Eiq -- "$(chronos_scope)"
}

chronos_is_protected() {
  local b list
  list=$(git config --get chronos.guard.protected 2>/dev/null || printf '%s' "$CHRONOS_DEFAULT_PROTECTED")
  for b in $list; do
    [ "$b" = "$1" ] && return 0
  done
  return 1
}

# True for git's all-zero object id (branch doesn't exist / is being deleted).
chronos_is_zero() {
  case "$1" in
    '' | *[!0]*) return 1 ;;
    *) return 0 ;;
  esac
}

# Returns 0 if gitleaks can run, 1 if the scan should be skipped.
# Blocks (exits) if gitleaks is missing and no skip was requested.
chronos_have_gitleaks() {
  if [ "${CHRONOS_SKIP_SECRET_SCAN:-}" = 1 ]; then
    chronos_say "secret scan skipped (CHRONOS_SKIP_SECRET_SCAN=1)"
    return 1
  fi
  command -v gitleaks >/dev/null 2>&1 && return 0
  chronos_block "gitleaks isn't installed, so this can't be checked for secrets." \
    "Install it once:" \
    "  macOS:   brew install gitleaks" \
    "  Windows: scoop install gitleaks   (or: choco install gitleaks)" \
    "  Linux:   download from https://github.com/gitleaks/gitleaks/releases" \
    "To skip the check just this once: CHRONOS_SKIP_SECRET_SCAN=1 git ..."
}

chronos_secret_found() {
  chronos_block "$1" \
    "Remove the secret before it leaves your machine:" \
    "  - Move it to an environment variable or an ignored file such as .env" \
    "  - Already committed? Fix the file, then 'git commit --amend' (last commit)" \
    "    or 'git rebase -i' (older commits)." \
    "False positive? Add the Fingerprint shown above to a .gitleaksignore file."
}

# Scan what's staged for the next commit.
chronos_scan_staged() {
  chronos_have_gitleaks || return 0
  gitleaks git --pre-commit --staged --redact --no-banner --verbose \
    --log-level error --exit-code 3 . </dev/null
  case $? in
    0) return 0 ;;
    3) chronos_secret_found "gitleaks found what looks like a secret in this commit (details above)." ;;
    *) chronos_block "gitleaks failed to run (see the error above)." \
         "To skip the check just this once: CHRONOS_SKIP_SECRET_SCAN=1 git commit ..." ;;
  esac
}

# Scan commits selected by git-log options, e.g. "abc..def".
chronos_scan_commits() {
  chronos_have_gitleaks || return 0
  gitleaks git --log-opts="$1" --redact --no-banner --verbose \
    --log-level error --exit-code 3 . </dev/null
  case $? in
    0) return 0 ;;
    3) chronos_secret_found "gitleaks found what looks like a secret in the commits you're pushing (details above)." ;;
    *) chronos_block "gitleaks failed to run (see the error above)." \
         "To skip the check just this once: CHRONOS_SKIP_SECRET_SCAN=1 git push ..." ;;
  esac
}

# The repo's own hook (.git/hooks/NAME). Git skips it while core.hooksPath
# points at our folder, so we run it ourselves.
chronos_local_hook() {
  local dir
  dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || {
    dir=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
    case $dir in
      /* | [A-Za-z]:*) ;;
      *) dir="$(pwd)/$dir" ;;
    esac
  }
  [ -f "$dir/hooks/$1" ] && [ -x "$dir/hooks/$1" ] || return 1
  printf '%s\n' "$dir/hooks/$1"
}

# True if this repo stores files with Git LFS, whose hooks we must keep running.
chronos_uses_lfs() {
  command -v git-lfs >/dev/null 2>&1 || return 1
  [ -f .gitattributes ] && grep -q 'filter=lfs' .gitattributes
}

# Hand over to the repo's own hook (or Git LFS) and exit with its status.
chronos_chain() {
  local name=$1 hook
  shift
  if hook=$(chronos_local_hook "$name"); then
    exec "$hook" "$@"
  fi
  case $name in
    post-checkout | post-commit | post-merge)
      if chronos_uses_lfs; then exec git lfs "$name" "$@"; fi ;;
  esac
  exit 0
}

# Same as chronos_chain, for hooks that read stdin (pre-push).
chronos_chain_stdin() {
  local input=$1 name=$2 hook
  shift 2
  if hook=$(chronos_local_hook "$name"); then
    if [ -n "$input" ]; then
      printf '%s\n' "$input" | "$hook" "$@"
    else
      "$hook" "$@" </dev/null
    fi
    exit $?
  fi
  if [ "$name" = pre-push ] && chronos_uses_lfs; then
    printf '%s\n' "$input" | git lfs pre-push "$@"
    exit $?
  fi
  exit 0
}
