<#
Set up this Windows computer for Chronos Space work. Run it once; the hooks
keep themselves up to date after that. Safe to run again.

  In PowerShell, without a clone:
    irm https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.ps1 | iex

  From a clone of chronos-space/.github:
    powershell -ExecutionPolicy Bypass -File scripts\setup-laptop.ps1

It installs Git for Windows if it's missing (with winget), then runs
scripts/setup-laptop.sh in Git Bash, which installs gitleaks and the git
hooks. Options after the script name go to setup-laptop.sh (e.g. --download).
#>
$ErrorActionPreference = 'Stop'

function Find-Git {
  $cmd = Get-Command git.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  foreach ($p in @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")) {
    if (Test-Path $p) { return $p }
  }
  return $null
}

# 1. Git for Windows (it brings Git Bash, which runs the hooks).
$git = Find-Git
if (-not $git) {
  if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
    Write-Host "`n==> Installing Git for Windows with winget"
    winget install --id Git.Git --exact --source winget --accept-package-agreements --accept-source-agreements
    $git = Find-Git
  }
  if (-not $git) {
    throw 'Git for Windows is needed. Install it from https://git-scm.com/download/win, then run this again.'
  }
}

# 2. bash.exe ships with Git for Windows, a folder or two above git.exe.
$bash = $null
$dir = Split-Path $git
while ($dir) {
  $candidate = Join-Path $dir 'bin\bash.exe'
  if (Test-Path $candidate) { $bash = $candidate; break }
  $parent = Split-Path $dir
  if (-not $parent -or $parent -eq $dir) { break }
  $dir = $parent
}
if (-not $bash) { throw "Couldn't find Git Bash (bin\bash.exe) near $git." }

# 3. The scripts: this clone, or the copy the daily auto-update also uses.
if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'setup-laptop.sh'))) {
  $scripts = $PSScriptRoot
} else {
  $src = Join-Path $HOME '.config\git\chronos-guardrails\src'
  Write-Host "`n==> Downloading chronos-space/.github into $src"
  if (Test-Path (Join-Path $src '.git')) {
    & $git -C $src fetch --quiet --depth 1 origin main
    if ($LASTEXITCODE -ne 0) { throw 'git fetch failed.' }
    & $git -C $src reset --quiet --hard FETCH_HEAD
  } else {
    if (Test-Path $src) { Remove-Item -Recurse -Force $src }
    & $git clone --quiet --depth 1 https://github.com/chronos-space/.github.git $src
    if ($LASTEXITCODE -ne 0) { throw 'git clone failed.' }
  }
  $scripts = Join-Path $src 'scripts'
}

# 4. The rest is the same on every OS.
$setup = (Join-Path $scripts 'setup-laptop.sh') -replace '\\', '/'
& $bash $setup @args
if ($LASTEXITCODE -ne 0) { throw "Setup failed (exit code $LASTEXITCODE). See the messages above." }
