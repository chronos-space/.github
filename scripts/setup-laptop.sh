#!/usr/bin/env bash
# Set up this computer for Chronos Space work. Run it once; the hooks keep
# themselves up to date after that. Safe to run again.
#
#   macOS, Linux:  curl -fsSL https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.sh | bash
#   Windows:       see scripts/setup-laptop.ps1 (it runs this in Git Bash)
#   From a clone:  ./scripts/setup-laptop.sh [--bin-dir DIR] [--download]
#
#   --bin-dir DIR  put gitleaks in DIR (default: next to the hooks, in
#                  ~/.config/git/chronos-guardrails/bin, where they find it)
#   --download     download gitleaks even if Homebrew is there
#
# It does two things:
#   1. installs gitleaks, the secret scanner, if it's missing or too old:
#      with Homebrew on macOS, otherwise by downloading the official release
#      and checking it against the SHA-256 pinned below;
#   2. installs the git hooks (scripts/install-hooks.sh), which only switch on
#      in chronos-space repos and update themselves once a day.
set -euo pipefail

GITLEAKS_VERSION=8.30.1
MIN_GITLEAKS=8.19
# Where the `curl | bash` run gets the rest from (overridable for testing).
REPO_URL=${CHRONOS_REPO_URL:-https://github.com/chronos-space/.github.git}
REPO_BRANCH=${CHRONOS_REPO_BRANCH:-main}
GUARD_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails"
HERE=$(cd "$(dirname "$0")" && pwd)

say() { printf '\n==> %s\n' "$*"; }

# Run through `curl ... | bash`: there's no clone around this script, so get
# one (the same copy the daily auto-update uses) and run the script from it.
if [ ! -f "$HERE/install-hooks.sh" ]; then
  command -v git >/dev/null 2>&1 || { echo "Install git first, then run this again." >&2; exit 1; }
  src="$GUARD_ROOT/src"
  say "Downloading chronos-space/.github into $src"
  mkdir -p "$GUARD_ROOT"
  if [ -d "$src/.git" ]; then
    git -C "$src" -c core.hooksPath=/dev/null fetch --quiet --depth 1 origin "$REPO_BRANCH"
    git -C "$src" -c core.hooksPath=/dev/null reset --quiet --hard FETCH_HEAD
  else
    rm -rf "$src"
    git -c core.hooksPath=/dev/null clone --quiet --depth 1 --branch "$REPO_BRANCH" "$REPO_URL" "$src"
  fi
  exec bash "$src/scripts/setup-laptop.sh" "$@"
fi

bin_dir="$GUARD_ROOT/bin"
use_brew=1
while [ $# -gt 0 ]; do
  case $1 in
    --bin-dir) [ $# -ge 2 ] || { echo "--bin-dir needs a folder" >&2; exit 2; }; bin_dir=$2; shift ;;
    --download) use_brew=0 ;;
    -h | --help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# SHA-256 of gitleaks_<version>_<asset>, from the release's checksums file.
gitleaks_sha256() {
  case $1 in
    linux_x64) echo 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    linux_arm64) echo e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
    darwin_x64) echo dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 ;;
    darwin_arm64) echo b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 ;;
    windows_x64) echo d29144deff3a68aa93ced33dddf84b7fdc26070add4aa0f4513094c8332afc4e ;;
    windows_arm64) echo b95f5e4f5c425cedca7ee203d9afd29597e692c4924a12ed42f970537c72cc0f ;;
    *) return 1 ;;
  esac
}

version_ok() { # version minimum ("X.Y")
  local major minor min_major=${2%.*} min_minor=${2#*.}
  major=$(printf '%s' "$1" | sed -nE 's/^v?([0-9]+)\.([0-9]+).*/\1/p')
  minor=$(printf '%s' "$1" | sed -nE 's/^v?([0-9]+)\.([0-9]+).*/\2/p')
  [ -n "$major" ] || return 1
  [ "$major" -gt "$min_major" ] || { [ "$major" -eq "$min_major" ] && [ "$minor" -ge "$min_minor" ]; }
}

have_gitleaks() {
  command -v gitleaks >/dev/null 2>&1 && version_ok "$(gitleaks version 2>/dev/null)" "$MIN_GITLEAKS"
}

sha256_check() { # sha file
  if command -v sha256sum >/dev/null 2>&1; then
    echo "$1  $2" | sha256sum -c - >/dev/null
  else
    echo "$1  $2" | shasum -a 256 -c - >/dev/null
  fi
}

download_gitleaks() { # asset
  local asset=$1 sha tmp url ext=tar.gz exe=gitleaks
  sha=$(gitleaks_sha256 "$asset") || { echo "No gitleaks download for $asset." >&2; return 1; }
  case $asset in windows_*) ext=zip exe=gitleaks.exe ;; esac
  url="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${asset}.${ext}"
  tmp=$(mktemp -d)
  # shellcheck disable=SC2064 # expand $tmp now
  trap "rm -rf '$tmp'" EXIT
  echo "Downloading $url"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --retry-delay 3 "$url" -o "$tmp/gitleaks.$ext"
  else
    wget -q --tries=4 "$url" -O "$tmp/gitleaks.$ext"
  fi
  sha256_check "$sha" "$tmp/gitleaks.$ext" ||
    { echo "The download doesn't match the expected checksum. Not installing it." >&2; return 1; }
  echo "Checksum OK."
  if [ "$ext" = zip ]; then
    if command -v unzip >/dev/null 2>&1; then
      unzip -q -o "$tmp/gitleaks.zip" "$exe" -d "$tmp"
    else
      # Git Bash has no unzip, and its tar (GNU tar) can't read zip files, so
      # use Windows' own tar.exe (bsdtar, in System32 since Windows 10 1803).
      # Not PowerShell's Expand-Archive: started from PowerShell 7, Windows
      # PowerShell loads 7's copy of that module, which fails there.
      "$(cygpath -S)/tar.exe" -xf "$(cygpath -m "$tmp/gitleaks.zip")" -C "$(cygpath -m "$tmp")" "$exe"
    fi
  else
    tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" "$exe"
  fi
  mkdir -p "$bin_dir"
  install -m 755 "$tmp/$exe" "$bin_dir/$exe"
  echo "Installed $bin_dir/$exe"
}

# 1. gitleaks
say "Checking gitleaks (the secret scanner)"
case $(uname -s) in
  MINGW* | MSYS* | CYGWIN*) os=windows ;;
  Darwin) os=darwin ;;
  Linux) os=linux ;;
  *) os=$(uname -s) ;;
esac
case $(uname -m) in
  x86_64 | amd64) arch=x64 ;;
  arm64 | aarch64) arch=arm64 ;;
  *) arch=$(uname -m) ;;
esac
# The hooks also look in $bin_dir (see guardrails/hooks/_lib.sh); one on your
# PATH comes first. (In Git Bash, a C:/... folder has to become /c/... first:
# PATH is split on colons.)
mkdir -p "$bin_dir"
PATH="$PATH:$(cd "$bin_dir" && pwd)"

if have_gitleaks; then
  echo "gitleaks $(gitleaks version) is installed."
elif [ "$os" = darwin ] && [ "$use_brew" = 1 ] && command -v brew >/dev/null 2>&1; then
  if brew list gitleaks >/dev/null 2>&1; then brew upgrade gitleaks; else brew install gitleaks; fi
else
  download_gitleaks "${os}_${arch}"
fi
if ! have_gitleaks; then
  echo "gitleaks still isn't usable. Install it by hand: https://github.com/gitleaks/gitleaks#installing" >&2
  exit 1
fi

# 2. git hooks
say "Installing the git hooks"
"$HERE/install-hooks.sh"

say "Done"
echo "In chronos-space repos, git now stops you from committing or pushing to main,"
echo "and from committing anything that looks like a secret. Work on a branch:"
echo "  git switch -c my-change"
echo "The hooks update themselves once a day; you don't need to run this again."
