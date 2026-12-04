# Guardrails

How Chronos Space keeps `main` reviewed and secrets out of git, on GitHub's
Free plan.

## The problem

Our two rules are:

1. **`main` only changes through approved pull requests.**
2. **Secrets (API keys, tokens, passwords, private keys) never get committed.**

GitHub can enforce both, but on the Free plan only for **public** repos:

| | Public repos | Private repos (Free) |
|---|---|---|
| Branch rules (block pushes to `main`, require approvals) | ✅ | ❌ needs Team |
| Secret scanning and push protection | ✅ | ❌ needs a paid plan |

On a private repo, anyone with write access can push straight to `main` or
merge their own pull request, and nothing on GitHub stops a pushed secret. So
for private repos we enforce the rules ourselves, with several layers that
cover for each other.

## What's in place

| Layer | Runs | `main` rule | Secrets | Can be gotten around by |
|---|---|---|---|---|
| [Git hooks](#1-git-hooks-on-every-machine) | On each laptop, before anything leaves it | Blocks the commit and the push | Blocks the commit and the push | `--no-verify`, or not installing them |
| [`main-guard` workflow](#2-main-guard-workflow) | On GitHub, seconds after a push | Undoes direct pushes and [unapproved merges](#approvals), opens an issue | | Someone with write access deleting or editing the workflow |
| [`pr-approval` workflow](#approvals) | On GitHub, on each pull request | Shows whether the template is filled in and it's approved, before anyone merges | | Same as above |
| [AI agent rules and hooks](#6-ai-agents) | In Claude Code (and other agents, through `AGENTS.md`) | Stops agents pushing to `main`, skipping hooks or editing the guards | Same | An agent other than Claude Code ignoring `AGENTS.md` (the layers above still apply) |
| [`secret-scan` workflow](#3-secret-scan-workflow) | On GitHub, on every push | | Fails the check, opens an issue on `main` | Same as above |
| [Audit script](#4-audit) | Weekly, by itself on an owner's laptop | Lists direct pushes | Lists missing or edited guards | |
| [Access levels](#5-who-gets-write-access) | GitHub permissions | Real enforcement for people without write access | | |

**Public repos** also get the server-side branch rules (the `Protect main`
ruleset, and `Protect development` where the repo has a `development` branch)
and GitHub's own secret scanning with push protection. Those are enforced by GitHub, so
public repos are fully covered: direct pushes are rejected, and the merge
button stays disabled until one of the repo's admins approves (they're its
code owners, see [Approvals](#approvals)). `main-guard` steps aside there.

Every new repo gets the workflows automatically, because it's created from
[`project-template`](https://github.com/chronos-space/project-template).

## Branch rules

Every public repo gets the same rules, which GitHub enforces itself:

| Branch | Ruleset | What it takes to change it |
|---|---|---|
| `main` (and the default branch) | `Protect main`, [`protect-main.json`](protect-main.json) | A pull request approved by one of the repo's admins (its code owners), with the checks passing (open review threads don't block it): `approval`, and `dco` where the repo has the sign-off check |
| `development`, where the repo has one | `Protect development`, [`protect-development.json`](protect-development.json) | A pull request with the checks passing (`dco` where the repo has it). No approval: the team merges its own work there, and `main` is where an admin approves |

Both block force pushes and deleting the branch. Org owners can bypass them,
but only through a pull request.

**A repo's own checks.** A repo with CI adds its CI check to both, in
[`repo-checks.json`](repo-checks.json):

```json
{ "chronos-website": { "checks": ["check"] } }
```

A repo can only add checks this way, never drop the base ones. After changing
any of these files, merge the change, then run `./scripts/protect-main.sh`
with no arguments: it updates every repo, and says `ok` for those already up
to date. `--dry-run` shows what it would change first.

## How changes reach every repo and laptop

| What | Lives in | When it changes |
|---|---|---|
| The guard workflows (`main-guard`, `pr-approval`, `secret-scan`) | [`.github/workflows/`](../.github/workflows) in this repo | **Automatic.** Every repo has three short files (from `project-template`) that call these, pinned to `main`, so each repo uses the new version from its next run. |
| The laptop hooks | [`hooks/`](hooks) in this repo | **Automatic.** Once a day, the next commit or push starts a background check; if this repo has moved on, the hooks reinstall themselves. |
| The short caller files, `.gitleaks.toml`, `.gitattributes` | [`project-template`](https://github.com/chronos-space/project-template) | New repos get them. Existing repos only need `add-guardrails.sh` when the caller files themselves change, which is rare. |
| The branch rules (public repos) | [`protect-main.json`](protect-main.json), [`protect-development.json`](protect-development.json), and each repo's own checks in [`repo-checks.json`](repo-checks.json) | Run `protect-main.sh` with no arguments: it updates every repo. The weekly audit reports any repo that differs. |
| `CODEOWNERS` (public repos) | Generated from each repo's admins | Run `sync-codeowners.sh`. |

Because the shared workflows are pinned to `main`, a change merged here is
live in every repo at once. That's the point, and it's why `main` here is
protected: a change needs a code owner's approval, and CI tests the hooks on
Linux, macOS and Windows and lints the workflows first.

## Day-to-day workflow

```bash
git switch -c my-change        # 1. work on a branch, never on main
git commit -am "..."           # 2. commit (the hooks check for secrets)
git push -u origin my-change   # 3. push the branch
gh pr create                   # 4. open a pull request
                               # 5. a repo admin approves it ("approval" turns green)
                               # 6. merge on GitHub
git switch main && git pull    # 7. update your local main
```

## 1. Git hooks on every machine

Set up once per machine. **macOS or Linux** (in a terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.sh | bash
```

**Windows** (in PowerShell; it installs Git for Windows first if you don't have it):

```powershell
irm https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.ps1 | iex
```

Or, from a clone of this repo: `./scripts/setup-laptop.sh` (or
`scripts\setup-laptop.ps1` on Windows).

`setup-laptop.sh` installs [gitleaks](https://github.com/gitleaks/gitleaks) if
it's missing (Homebrew on macOS; otherwise the official release, checked
against a pinned SHA-256, into `~/.config/git/chronos-guardrails/bin`, where
the hooks find it without any PATH changes), then runs `install-hooks.sh`.
On Windows, `setup-laptop.ps1` installs Git for Windows with winget if needed,
then runs the same script in Git Bash.

**They update themselves.** Once a day, the first commit or push in a
chronos-space repo starts a background check (it never slows the command
down). It keeps a shallow copy of this repo in
`~/.config/git/chronos-guardrails/src`, and reinstalls the hooks when that
copy has moved on. The last run is logged in
`~/.config/git/chronos-guardrails/update.log`. To update right away:
`bash ~/.config/git/chronos-guardrails/hooks/_update.sh`. To turn it off:
`git config --global chronos.guard.autoUpdate false`.

**What they block, in chronos-space repos:**

- Committing on `main` (except a new repo's very first commit).
- Pushing to `main`, or deleting it (except the push that first creates it).
- Commits and pushes that contain something that looks like a secret,
  including one typed while resolving a merge conflict.

**Only chronos-space repos are affected.** The installer uses git's
conditional config (`includeIf hasconfig:remote.*.url`, git 2.36+), so the
hooks only switch on in repos with a `chronos-space` remote: HTTPS or SSH, with
or without a user name, and through SSH host aliases such as
`git@github-work:chronos-space/...`. Your other repos keep working exactly as
before. With older git, or with `--global`, the hooks run everywhere but only
enforce rules on chronos-space remotes.

**They play well with other hooks.**

- A repo's own `.git/hooks` still run after ours, and so does Git LFS.
- If you already had a global hooks folder (`core.hooksPath`), its hooks keep
  running too, and uninstalling puts it back.
- The hooks folder is read-only, so other tools can't silently replace it. In
  a chronos-space repo, `git lfs install` reports that hooks already exist.
  That's expected: our hooks already run Git LFS. Don't use
  `git lfs update --force`.
- Repos that set their own `core.hooksPath` (husky does) skip our hooks. There,
  the GitHub workflows still apply.
- The pre-commit framework's `pre-commit install` refuses to run while
  `core.hooksPath` is set. Run `./scripts/uninstall-hooks.sh`, then
  `pre-commit install`, then `./scripts/install-hooks.sh` again. After that,
  both run.

**Escape hatches**, for the rare case you need one:

| | |
|---|---|
| `CHRONOS_ALLOW_MAIN=1 git commit ...` | Commit on `main` locally (e.g. an experiment you won't push) |
| `CHRONOS_SKIP_SECRET_SCAN=1 git commit ...` | Skip the secret scan once |
| `.gitleaksignore` | Permanently ignore a false positive (add its fingerprint) |

Remove the hooks with `./scripts/uninstall-hooks.sh`. Re-run the installer to
update them after pulling this repo.

## 2. `main-guard` workflow

Runs on GitHub on every push to `main` (the logic is shared, in
[`.github/workflows/main-guard.yml`](../.github/workflows/main-guard.yml)). If the new `main` is the merge of an
[approved](#approvals) pull request, it does nothing. Otherwise (a direct push,
a force push, a commit made in the GitHub web editor, or a pull request merged
without an approval) it:

1. saves everything on `main` since the push on a `rescue/main-<date>-<sha>`
   branch,
2. moves `main` back to where it was before the push,
3. opens an issue that mentions the person who pushed, links the rescue branch,
   and explains how to turn it into a pull request.

Nothing is lost, and `main` is back to its reviewed state within about a
minute. Moving `main` back to an earlier commit (undoing something) is
allowed, but still reported in an issue.

**Several pushes close together are handled.** Each run works from `main`'s
current tip and only moves `main` if nothing changed in the meantime (an
atomic compare-and-swap through GitHub's API). Runs are never skipped. If a
pull request is merged on top of a direct push before the guard acts, both are
moved to the rescue branch, because the merge was built on unreviewed code.

### Approvals

A pull request into `main` is ready to merge when its **description fills in
the pull request template** (every `##` section of the repo's template, or the
org's default, has text, and every checkbox is ticked or removed; pull
requests opened by bots are exempt), and it's **approved**. It counts as
approved when:

- an **approver** approved its **latest commit** (an approval goes stale when
  new commits are pushed, like on GitHub's own rules), or
- an **approver merged it**. Approvers can merge their own pull requests, since
  GitHub doesn't let anyone approve their own.

**Approvers** are the people with **admin** rights on the repo. Org owners
always have them, so by default that's the org owners. To name the approvers
of one repo instead, set a repo variable:

```bash
gh variable set MAIN_GUARD_APPROVERS --body "alice, bob" -R chronos-space/REPO
```

**On public repos GitHub enforces the same rule itself.** The `Protect main`
ruleset requires a review from a **code owner**, and each public repo's
`.github/CODEOWNERS` lists exactly its admins. After changing who's admin on a
public repo, update the file (it goes through a pull request, which an owner
can merge straight away with `--merge`):

```bash
./scripts/sync-codeowners.sh REPO --merge
```

`audit.sh` shows `CODEOWNERS` in the RULE column when a public repo's file
doesn't match its admins.

If someone else merges a pull request without that approval, `main-guard`
treats it like a direct push: it moves the commits to a rescue branch, moves
`main` back, and opens an issue asking for a new pull request.

So nobody gets caught out, the **`pr-approval` workflow** puts an `approval`
status on every pull request: yellow ("Needs approval from another reviewer to
ensure code quality and security") until an approver approves the latest
commit, then green ("Approved. Ready to merge."). It never names the approvers. Without paid branch
protection, GitHub can't grey out the merge button, but the status shows what
will happen.

**When you deliberately need to change `main` directly** (for example,
rewriting history), switch the guard to report-only first, then switch it back:

```bash
gh variable set MAIN_GUARD_MODE --body report -R chronos-space/REPO
# ...make the change...
gh variable delete MAIN_GUARD_MODE -R chronos-space/REPO
```

**Limits:**

- It acts *after* the push. Before deciding a push wasn't a merge, it waits
  about 30 seconds (GitHub can be slow to record merges), so a direct push sits
  on `main` for about a minute before it's undone. In testing, legitimate
  merges were recognized in under 10 seconds.
- The guard's own token can't change workflow files. If a direct push edits
  `.github/workflows/`, the guard can't undo it; it opens an issue with the
  exact commands for an owner to run instead.
- The workflow runs from the pushed commit. So a push that deletes or edits
  `main-guard.yml` isn't caught by the guard itself. The audit script catches
  it.
- GitHub doesn't start workflows for pushes made by other workflows. So a
  workflow on some branch that pushes to `main` with its own token isn't
  caught either. The audit script lists those commits as direct pushes.
- If GitHub's API is down, the guard changes nothing and fails, so you can
  re-run it. It never undoes a push it couldn't check.

## 3. `secret-scan` workflow

Runs [gitleaks](https://github.com/gitleaks/gitleaks) on the new commits of
every push, on every branch (and on pull requests from forks), including what
was typed while resolving merge conflicts. If it finds something, the check
fails with the file and line. If the secret reached `main`, it also opens an
issue.

**If a secret was pushed, rotate it.** Once a secret has been on GitHub, anyone
with access to the repo may have it. Deleting it in a later commit, or even
rewriting history, doesn't make it safe again. Revoke the key with whoever
issued it, make a new one, and keep it in an environment variable or an
ignored `.env` file.

Rules live in each repo's `.gitleaks.toml` (gitleaks' defaults, plus anything
you add). False positives go in `.gitleaksignore`. (For a secret found in a
merge-conflict resolution, gitleaks shows the file path with a `b/` prefix.)

## 4. Audit

```bash
./scripts/audit.sh             # last 30 days
./scripts/audit.sh --days 90
```

Read-only. For each repo it checks:

- **rule:** public repos have exactly the branch rules `protect-main.sh` applies:
  `main:ok`, or `MISSING` or `DIFFERS` (run `protect-main.sh`); the same for
  `development` where the repo has that branch.
- **guard:** `main-guard`, `pr-approval` and `secret-scan` exist, match the template exactly, and are enabled.
- **direct:** commits on `main` that didn't come from a pull request.
- **issues:** open issues created by the guard workflows.

Then, for the whole org: members without two-factor authentication, and the
Actions minutes the private repos used this month.

`./scripts/schedule-audit.sh install` makes it run once a week on an owner's
Linux laptop, with a desktop notification of the result (details in the
script). It runs there rather than in GitHub Actions because this repo is
public: the report names private repos and members without two-factor
authentication, and Actions logs and issues here are public too.

It exits non-zero if anything needs attention. Running it weekly is enough for
a small org.

## 5. Who gets write access

The other layers catch mistakes. Permissions are the only thing GitHub enforces
on private repos for free, so they're the real backstop.

- **Owners:** keep this to two trusted people (so we're never locked out).
  Owners are admins of every repo, so they're the default approvers.
- **Base permission for members:** Read (already set).
- **Repo creation:** only owners can create repos (already set, under
  "Repository creation" in the org's member privileges), with `new-repo.sh`.
  Otherwise a member's own repo would skip the template, and its creator would
  become an admin, which makes them an approver there.
- **Write access:** per project, through a team, only for the people actively
  building it (`new-repo.sh NAME --private --team SLUG`). Writers can push
  branches and open pull requests; their merges count only once an approver
  has approved.
- **Students, incubatees and outside contributors:** give them **Read** and
  let them work from a **fork**: they push to their own copy and open a pull
  request, and someone with write access merges it. They physically can't push
  to our repo, enforced by GitHub, for free. It needs "Allow forking of
  private repositories" turned on in the org settings (currently off).

## 6. AI agents

Most code here is written with AI agents, so the rules are written for them
too, and the guards stop them from trying to get around the rules.

- **The rules:** [`agent/RULES.md`](agent/RULES.md). The laptop setup installs
  a copy (with the hooks, so it updates itself daily).
- **Every repo's `AGENTS.md`** (read by Claude Code, Codex, Cursor, Copilot,
  Gemini and others) starts with a managed block of the essentials, between
  `chronos:org-rules` markers. `add-guardrails.sh` keeps that block up to
  date, and `audit.sh` flags repos where it's missing or old. The rest of the
  file describes the project: commands, structure, conventions.
- **Claude Code** gets more, from each repo's `.claude/settings.json`:
  - at the start of a session, [`agent/session-start.sh`](agent/session-start.sh)
    checks the laptop's setup and the current branch, and loads the full rules;
  - before each command or file edit, [`agent/pre-tool-use.sh`](agent/pre-tool-use.sh)
    blocks pushes to `main`, `--no-verify`, the `CHRONOS_*` overrides, changes
    to the hook settings, `gh pr merge --admin`, changes to repo settings or
    permissions, and edits to the guard workflows.

  The settings file only points at those scripts, so they update with the
  hooks.
- **Other agents** are told by `AGENTS.md` to run `session-start.sh` first.
  Nothing forces them to, so the git hooks and the workflows remain the real
  enforcement.

## Owner commands

All from a clone of this repo:

| Command | What it does |
|---|---|
| `./scripts/new-repo.sh NAME --private [--team SLUG]` | New private repo from the template (all three workflows included), optionally giving a team write access |
| `./scripts/new-repo.sh NAME --public` | Same, plus the server-side `Protect main` ruleset, with the repo's admins as code owners |
| `./scripts/add-guardrails.sh REPO` | Adds or updates the workflows in an existing repo, through a pull request |
| `./scripts/protect-main.sh [--dry-run] [REPO...]` | Applies the branch rules to public repos (see [Branch rules](#branch-rules)) |
| `./scripts/sync-codeowners.sh [REPO...] [--merge]` | Makes each public repo's admins its code owners (the only approvals GitHub accepts there) |
| `./scripts/open-source.sh REPO [--merge]` | Everything a public repo needs: license, sign-off check, Scorecard, Dependabot, code scanning, private vulnerability reports, Discussions, the ruleset, code owners |
| `./scripts/sync-labels.sh [REPO...]` | The org's standard labels ([`labels.json`](labels.json)) |
| `./scripts/audit.sh` | Checks every repo against all of the above |
| `./scripts/setup-laptop.sh` | Installs gitleaks and the git hooks on this machine (everyone, not just owners) |

To change a guard, change the shared workflow in
[`.github/workflows/`](../.github/workflows) here, through a pull request. Once
it's merged, every repo uses it. `add-guardrails.sh` is only needed for repos
that don't have the caller files yet, or when the callers in
[`project-template`](https://github.com/chronos-space/project-template) change.

## Options we looked at

| Option | Enforced by | Cost | Verdict |
|---|---|---|---|
| GitHub Team plan | GitHub | ~$4 per user per month | The real fix: server-side rules and push protection on every repo. Worth doing once there's budget. |
| GitHub's free programs for eligible startups and schools | GitHub | Free if eligible | Worth checking, but eligibility is narrow. |
| Make the repo public | GitHub | Free | Right for open-source work: full protection. |
| Git hooks with gitleaks | Each laptop | Free | **Built.** Stops honest mistakes before they leave the laptop. |
| Workflow that undoes direct pushes | GitHub Actions | Free minutes | **Built.** Server-side backstop for anyone without hooks. |
| Same workflow, also undoing merges without an approver's approval | GitHub Actions | Free minutes | **Built.** Stands in for required reviews, after the fact. |
| Workflow that scans pushes for secrets | GitHub Actions | Free minutes | **Built.** Can't un-leak a secret, but flags it within seconds. |
| Read access plus forks for contributors | GitHub permissions | Free | **Recommended** for students and outside contributors. Real enforcement. |
| Org-wide watchdog bot (GitHub App or token, on a schedule or webhook) | A bot we host | Free, but needs a token and hosting | Next step if anyone starts tampering with the workflows. |
| Server-side pre-receive hooks | — | GitHub Enterprise Server only | Not possible on GitHub.com. |
| `CODEOWNERS`, required reviews, signed commits | GitHub, public repos only | Free | **Built for public repos** (code owners = repo admins). Not enforced on private repos on Free; `main-guard` covers approvals there. |
| Moving to GitLab or a self-hosted Gitea | Another platform | Free tiers exist | Not worth leaving GitHub over this. |

## Things to know

- **Actions minutes and costs:** private repos get 2,000 free minutes a month
  on GitHub Free; public repos are free. GitHub bills each job as at least a
  whole minute, and every guard job takes well under one, so on a private repo:
  - a push to a branch costs 1 minute (secret scan);
  - each pull request event that can change the verdict costs 1 (approval
    status): opened, new commits, the description edited, an approval,
    changes requested, a review dismissed. Title edits, comment-only reviews
    and edited reviews are skipped and cost nothing;
  - a merge costs 2 (guard and secret scan).

  A typical pull request comes to about 10 minutes, so the guardrails alone
  allow about 200 a month across all private repos. Each project's own CI adds
  to that, so the [agent rules](agent/RULES.md) tell agents how to keep CI
  cheap: Linux only (Windows minutes count double, macOS ten times), on pull
  requests and pushes to `main` only, with `concurrency` and `paths` filters.
- **Nothing can cost money by accident.** Every billable product (Actions,
  Packages, Codespaces, Git LFS, Models, Spark, the agent sandbox, Advanced
  Security) has a $0 budget set to stop usage. If the free minutes run out,
  the workflows stop until the 1st of the next month. The laptop hooks keep
  working, and the owners get an email. `audit.sh` shows the minutes used so
  far, per repo, and warns from 75%. If a month ever gets close, that's the
  time to reconsider (trim CI, open-source a repo, or pay for minutes).
- **Owners can always get around everything.** That's true on every plan.
- **Hook tests** run in CI on Linux, macOS and Windows
  (`guardrails/tests/test-hooks.sh`), along with a fresh-laptop setup on each,
  and `actionlint` on the workflows.
- **Line endings:** `.gitattributes` keeps scripts and hooks with LF endings,
  so they run in Git Bash on Windows even with `core.autocrlf` on.
