#!/usr/bin/env bash
# Set up this computer for Chronos Space work. Run it once, and again after
# `git pull` to pick up new versions of the hooks.
#
#   ./scripts/setup-laptop.sh                  install what's missing
#   ./scripts/setup-laptop.sh --bin-dir DIR    put gitleaks in DIR (default ~/.local/bin)
#   ./scripts/setup-laptop.sh --download       download gitleaks even if Homebrew is there
#
# It does two things:
#   1. installs gitleaks, the secret scanner, if it's missing or too old:
#      with Homebrew on macOS, otherwise by downloading the official release
#      and checking it against the SHA-256 pinned below;
#   2. installs the git hooks (scripts/install-hooks.sh), which only switch on
#      in chronos-space repos.
# On Windows (Git Bash) it tells you how to install gitleaks, then does step 2.
set -euo pipefail

GITLEAKS_VERSION=8.30.1
MIN_GITLEAKS=8.19
HERE=$(cd "$(dirname "$0")" && pwd)

bin_dir="$HOME/.local/bin"
use_brew=1
while [ $# -gt 0 ]; do
  case $1 in
    --bin-dir) [ $# -ge 2 ] || { echo "--bin-dir needs a folder" >&2; exit 2; }; bin_dir=$2; shift ;;
    --download) use_brew=0 ;;
    -h | --help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

say() { printf '\n==> %s\n' "$*"; }

# SHA-256 of gitleaks_<version>_<asset>.tar.gz, from the release's checksums file.
gitleaks_sha256() {
  case $1 in
    linux_x64) echo 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    linux_arm64) echo e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
    darwin_x64) echo dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 ;;
    darwin_arm64) echo b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 ;;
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

download_gitleaks() { # asset
  local asset=$1 sha tmp url
  sha=$(gitleaks_sha256 "$asset") || { echo "No gitleaks download for $asset." >&2; return 1; }
  url="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${asset}.tar.gz"
  tmp=$(mktemp -d)
  # shellcheck disable=SC2064 # expand $tmp now
  trap "rm -rf '$tmp'" EXIT
  echo "Downloading $url"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$tmp/gitleaks.tar.gz"
  else
    wget -q "$url" -O "$tmp/gitleaks.tar.gz"
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    echo "$sha  $tmp/gitleaks.tar.gz" | sha256sum -c - >/dev/null
  else
    echo "$sha  $tmp/gitleaks.tar.gz" | shasum -a 256 -c - >/dev/null
  fi || { echo "The download doesn't match the expected checksum. Not installing it." >&2; return 1; }
  echo "Checksum OK."
  tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks
  mkdir -p "$bin_dir"
  install -m 755 "$tmp/gitleaks" "$bin_dir/gitleaks"
  echo "Installed $bin_dir/gitleaks"
}

# 1. gitleaks
say "Checking gitleaks (the secret scanner)"
os=$(uname -s)
case $os in
  MINGW* | MSYS* | CYGWIN*) os=windows ;;
  Darwin) os=darwin ;;
  Linux) os=linux ;;
esac
case $(uname -m) in
  x86_64 | amd64) arch=x64 ;;
  arm64 | aarch64) arch=arm64 ;;
  *) arch=$(uname -m) ;;
esac

if have_gitleaks; then
  echo "gitleaks $(gitleaks version) is installed."
elif [ "$os" = windows ]; then
  echo "Install gitleaks from a PowerShell window, then run this script again:"
  echo "  scoop install gitleaks      (or: choco install gitleaks)"
  echo "Without it, commits in chronos-space repos are blocked."
  missing_gitleaks=1
elif [ "$os" = darwin ] && [ "$use_brew" = 1 ] && command -v brew >/dev/null 2>&1; then
  if brew list gitleaks >/dev/null 2>&1; then brew upgrade gitleaks; else brew install gitleaks; fi
else
  download_gitleaks "${os}_${arch}"
  case ":$PATH:" in
    *":$bin_dir:"*) ;;
    *)
      export PATH="$bin_dir:$PATH"
      echo
      echo "NOTE: $bin_dir isn't on your PATH yet. Add this line to your shell's"
      echo "startup file (~/.zshrc, ~/.bashrc or ~/.profile), then open a new terminal:"
      # shellcheck disable=SC2016 # printed for the user to copy
      printf '  export PATH="%s:$PATH"\n' "$bin_dir"
      ;;
  esac
fi
if [ -z "${missing_gitleaks:-}" ] && ! have_gitleaks; then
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
[ -z "${missing_gitleaks:-}" ] || { echo; echo "Remember to install gitleaks (see above)."; exit 1; }
