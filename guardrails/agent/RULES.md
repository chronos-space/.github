# Chronos Space: rules for AI agents

These rules apply to every AI coding agent (Claude Code, Codex, Cursor,
Copilot, Gemini and others) working in a chronos-space repo, and to the people
directing them. Each repo's `AGENTS.md` adds what's specific to that project.

You get the current version of this file at the start of every session (Claude
Code loads it automatically). Follow the latest version, not one you remember.

## Git

- **Never commit or push to `main`.** Start every change on a branch named
  after what it does: `feature/...`, `fix/...`, `docs/...`, `chore/...`.
- **Never get around the guards.** That means no `--no-verify`, no
  `CHRONOS_ALLOW_MAIN` or `CHRONOS_SKIP_SECRET_SCAN`, no changes to
  `core.hooksPath` or `chronos.guard.*` settings, no `gh pr merge --admin`, and
  no edits to the guard workflows (`main-guard.yml`, `pr-approval.yml`,
  `secret-scan.yml`, `dco.yml`, `scorecard.yml`). If a guard blocks you, fix
  the cause, or stop and tell the human what happened.
- **No secrets anywhere:** not in code, commits, issues, pull requests or logs.
  Read them from environment variables or an ignored `.env` file, and commit a
  `.env.example` with fake values. If you find a real secret, tell the human
  so it gets rotated.
- **Small commits.** The first line is a command under 72 characters ("Add
  login form", not "Added login form").
- **Sign off every commit, in every repo:** `git commit -s`, or
  `git commit --amend -s` for the last one. It adds a `Signed-off-by:` line
  with the identity in `git config`; never write anyone else's. The public
  repos require the `dco` check, which fails a pull request if any of its
  commits lacks the line, and signing off costs nothing elsewhere. To fix
  commits you've already pushed: `git rebase --signoff origin/<base>`, check
  that `git diff <old tip> HEAD` is empty, then `git push --force-with-lease`.

## Pull requests

- **One concern per pull request.** Unrelated fixes you notice go in their own
  pull request, or in an issue (see below).
- **Fill in every section of the pull request template**, and tick every
  checklist item or delete the ones that don't apply. The `approval` check
  stays yellow until the template is complete, and a pull request merged
  without it is undone.
- **Link the issue it resolves:** "Closes #12".
- **Run the repo's checks before you push** (the command is in its
  `AGENTS.md`). Don't open a pull request with failing checks.
- **Label the pull request** with its `type: ...`, so it lands in the right
  section of the release notes.
- **Approvals come from the repo's admins.** Never approve your own work, and
  don't merge unless the human asks you to and the `approval` check is green.

## Record what you find as issues

GitHub issues are where work gets tracked. Don't leave it in TODO comments,
chat, or a summary that gets lost.

- **Search first** to avoid duplicates: `gh issue list --search "words"`.
- **A bug you won't fix in this change:** open an issue with
  `--label "type: bug" --label "source: agent"`. Say what happens, where
  (`file:line`), how to reproduce it, and why it matters.
- **Future work, ideas and cleanup:** use `type: feature`, `type: task` or
  `type: tech-debt`, plus `source: agent`.
- **Security problems:** don't describe them in a public issue. Tell the human,
  who reports them privately (the repo's *Security* tab).
- **Add a priority** when it's clear (`priority: p0` to `priority: p3`).

```bash
gh issue create --title "Login form accepts empty passwords" \
  --label "type: bug" --label "source: agent" --label "priority: p1" \
  --body "What happens, where, how to reproduce, why it matters."
```

## Structure and quality

- **Keep the repo's `AGENTS.md` true.** When you change the structure, the
  commands or the conventions, update its "This project" section in the same
  pull request.
- **Every repo needs these.** If one is missing, add it in its own pull
  request, or open an issue for it:
  - a README (what it is, how to set it up, the commands);
  - formatting and linting;
  - tests;
  - one command that runs everything CI runs;
  - a CI workflow that runs that command;
  - `.github/dependabot.yml` for its package ecosystems;
  - `.env.example` if it needs configuration.
- **New dependencies need a reason** in the pull request description. Prefer
  what the project already uses.
- **Keep CI cheap.** Private repos share 2,000 free GitHub Actions minutes a
  month, every job costs at least a whole minute, and when the minutes run out
  every workflow in the org stops until the 1st. In CI workflows:
  - trigger on `pull_request` and on `push` to `main` only, not on every
    branch push;
  - add `concurrency` with `cancel-in-progress: true`, so a new push cancels
    the old run;
  - add `paths` filters, so docs-only changes don't run the tests;
  - use `ubuntu-latest` (on private repos Windows minutes count double and
    macOS ten times);
  - cache dependencies, set `timeout-minutes`, and use one job unless parallel
    jobs save real time;
  - no scheduled (cron) workflows on private repos without a clear reason.
- **Record significant decisions** (a new framework, a data model, a service)
  as an ADR: copy `docs/adr/0000-template.md`.
- **Releases** use semantic versions:
  `gh release create vX.Y.Z --generate-notes`.

## Before you start

The setup check runs automatically in Claude Code. Other agents run it at the
start of a session:

```bash
bash "${XDG_CONFIG_HOME:-$HOME/.config}/git/chronos-guardrails/agent/session-start.sh"
```

If it says the guardrails aren't installed, stop and ask the human to run the
one-line setup:
https://github.com/chronos-space/.github#for-everyone-one-time-setup
