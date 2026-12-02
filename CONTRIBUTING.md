# Contributing

Thanks for building with Chronos Space. This guide applies to every repo in
the organization, unless a repo has its own.

## Before you start

- Read the project's README, and look for an existing issue about your change.
- For anything bigger than a small fix, open an issue first, so we can agree on
  the approach before you spend time on it.
- [Set up your laptop](#set-up-your-laptop-once), once.

## Set up your laptop (once)

Our git hooks stop the two most common mistakes, committing to `main` and
committing secrets, before anything leaves your laptop. They only switch on in
chronos-space repos; your other projects aren't affected. You need git 2.36 or
newer.

**macOS or Linux** (in a terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.sh | bash
```

**Windows** (in PowerShell; it installs Git for Windows first if you don't have it):

```powershell
irm https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.ps1 | iex
```

This installs [gitleaks](https://github.com/gitleaks/gitleaks) (the secret
scanner) if you don't have it, then the hooks. Every chronos-space repo on your
laptop is covered, including ones you cloned before. The hooks update
themselves once a day, so you never need to run it again. Details are in
[guardrails](https://github.com/chronos-space/.github/tree/main/guardrails).

## Workflow

1. **Branch from `main`:** `git switch -c fix/login-redirect`
2. **Commit in small steps** with clear messages.
3. **Push the branch and open a pull request.** Fill in the template.
4. **Get it approved.** Reply to every comment, and resolve the
   conversations. The approval has to come from one of the repo's admins
   (the org owners are admins everywhere). The `approval` check on the pull
   request turns green once one of them has approved the latest commit.
5. **Merge it.** We use *Squash and merge* unless the individual commits
   matter.

`main` only changes through approved pull requests. Direct pushes are blocked
on public repos, and undone automatically on private ones, as are pull
requests merged without an approval.

## Branch names

Lowercase and hyphenated, with a prefix for the kind of change:
`feature/...`, `fix/...`, `docs/...`, `chore/...`.

## Commit messages

- Write the first line as a command, under 72 characters: *Add login form*,
  not *Added login form* or *changes*.
- If the reason isn't obvious from the change, explain *why* in the body.

## Pull requests

- Keep each one about one thing. Small pull requests get reviewed faster and
  break less.
- Say what changed, why, and how you tested it. Add screenshots for UI changes.
- Keep the checks green.

## Reviews

- Review the code, not the person. Be specific, and suggest a better way when
  you point out a problem.
- Approve when it's good enough to ship, not when it's perfect.

## Secrets

- Never commit keys, tokens, passwords or private keys. Load them from
  environment variables or an ignored `.env` file, and commit a `.env.example`
  with fake values instead.
- If you push a secret by mistake, tell a maintainer and **rotate it right
  away**. Removing it from git doesn't undo the leak.

## Code of conduct

By taking part, you agree to our
[code of conduct](https://github.com/chronos-space/.github/blob/main/CODE_OF_CONDUCT.md).
