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
3. **Push the branch and open a pull request.** Fill in every section of the
   template, and tick or delete each checklist item. Label it with its
   `type: ...`. The `approval` check stays yellow until the template is
   complete.
4. **Get it approved.** Reply to every comment. Resolve a conversation once
   it's settled; open ones don't block the merge, so the approver decides
   what still needs doing. The approval has to come from one of the repo's admins
   (the org owners are admins everywhere). The `approval` check on the pull
   request turns green once one of them has approved the latest commit.
5. **Merge it.** We use *Squash and merge* unless the individual commits
   matter.

`main` only changes through approved pull requests with a complete
description. Direct pushes are blocked on public repos, and undone
automatically on private ones, as are pull requests merged before they're
ready.

**On public repos, sign off your commits** with `git commit -s`. It certifies
you wrote the change or have the right to submit it (the
[Developer Certificate of Origin](https://developercertificate.org)), and the
`dco` check fails without it. To fix commits you already made:
`git rebase --signoff origin/main && git push --force-with-lease`.

## Issues and labels

Work is tracked in GitHub issues: bugs, ideas, follow-ups and cleanup you
notice along the way. Don't leave them in TODO comments. Search before opening
one, and use the issue forms.

| Label | Use |
|---|---|
| `type: bug`, `type: feature`, `type: task`, `type: tech-debt`, `type: docs`, `type: security`, `type: dependencies`, `type: question` | What kind of work it is. Pull requests get one too: it sorts the release notes. |
| `priority: p0` to `priority: p3` | How urgent: p0 means drop everything, p3 means when there's time. |
| `status: needs triage`, `status: needs info`, `status: blocked` | Where it stands. |
| `source: agent` | Filed by an AI agent. |
| `good first issue`, `help wanted` | Good places for newcomers to start. |

## Working with AI agents

Every repo has an `AGENTS.md` that AI coding agents read (Claude Code, Codex,
Cursor, Copilot, Gemini and others). It holds the org's rules (a managed
block, kept up to date for you) and the project's own: commands, structure,
conventions. Keep the project part accurate. Agents are told to update it when
they change the project.

Claude Code also loads the org's [full rules for agents](guardrails/agent/RULES.md)
when a session starts, and is stopped from getting around the guards (pushing
to `main`, `--no-verify`, editing the guard workflows). This comes from each
repo's `.claude/settings.json` and the laptop setup.

You're responsible for what your agent submits: read the diff before you open
the pull request.

## Releases

Projects use [semantic versions](https://semver.org). A maintainer publishes
a release with `gh release create vX.Y.Z --generate-notes`. The notes come
from the merged pull requests, grouped by their `type: ...` labels.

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
