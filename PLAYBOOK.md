# Playbook

What happens, step by step, in the situations that come up as Chronos Space
grows. Who does what is marked: **owner** (an org owner), **member** (anyone
working on a project), **automatic** (nobody has to do anything).

The scripts live in this repo, in [`scripts/`](scripts). The reasoning behind
the rules is in [guardrails](guardrails/README.md).

## Roles

| Role | Can | Set up by |
|---|---|---|
| Owner | Everything. Admin of every repo, so an approver everywhere | Org settings > People |
| Member, on a project team | Read every repo; push branches to their team's repos and open pull requests. Their merges count once an approver has approved | `new-repo.sh --team`, or the team's page |
| Member, no team | Read every repo | Inviting them to the org |
| Student or outside contributor | Read the repos they're given; contribute from a fork | Org settings > People, or the repo's Collaborators page |

## 1. A new member joins

1. **Owner:** invite them under *Org settings > People > Invite member*, as a
   Member. Add them to their project's team (*Teams > the team > Add a
   member*).
2. **Member:** accept the invitation, then set up their laptop once, with one
   command:
   - macOS or Linux: `curl -fsSL https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.sh | bash`
   - Windows (PowerShell): `irm https://raw.githubusercontent.com/chronos-space/.github/main/scripts/setup-laptop.ps1 | iex`
3. **Automatic:** from then on, every chronos-space repo on their laptop has
   the hooks switched on, and the hooks update themselves once a day.

## 2. Starting a new project

1. **Owner:** create the team if it's new (*Org settings > Teams > New team*,
   e.g. `fyp-smart-irrigation`), then the repo:

   ```bash
   ./scripts/new-repo.sh smart-irrigation --private --team fyp-smart-irrigation \
     --description "Final-year project: soil sensors and a scheduling app" --clone
   ```

2. **Automatic:** the repo starts from `project-template` with all three
   workflows, deletes merged branches, and gives the team write access. A
   `--public` repo also gets GitHub's own `Protect main` rule.
3. **Member:** fill in the README and start working (scenario 4).

Only owners can create repos (*Org settings > Member privileges > Repository
creation* is off for members), so every repo starts with the guardrails and
the owners stay its only approvers. A member who needs a repo asks an owner.

## 3. Cloning a repo for the first time

```bash
gh repo clone chronos-space/smart-irrigation
# or: git clone git@github.com:chronos-space/smart-irrigation.git
```

**Automatic:** the hooks switch on by themselves, because the remote is in
chronos-space. To check: `git config core.hooksPath` prints a path ending in
`chronos-guardrails/hooks`. No per-repo step.

## 4. Everyday change

1. **Member:**

   ```bash
   git switch main && git pull
   git switch -c feature/login-form
   # ...work, commit...
   git push -u origin feature/login-form
   gh pr create
   ```

2. **Automatic:** the pull request gets a yellow `approval` status. While the
   template isn't filled in, it says "Complete the pull request template: ...".
   Then it says "Needs approval from another reviewer to ensure code quality
   and security". `secret-scan` checks the commits.
3. **Approver:** reviews it and approves (*Files changed > Review changes >
   Approve*). The status turns green.
4. **Member or approver:** merges it (*Squash and merge*).
5. **Automatic:** `main-guard` sees an approved pull request and does nothing.

If the member pushes more commits after the approval, it goes stale and the
status turns yellow again until an approver approves the new commits.

## 5. An owner's own change

Same as scenario 4, but the owner can merge their own pull request without
waiting for an approval (GitHub doesn't let anyone approve their own), even
though the status still asks for another reviewer. Owners still go
through a pull request: the hooks and `main-guard` apply to them too.

## 6. Someone commits on `main` by mistake

**Automatic:** the hook stops the commit:

```
[chronos-guard] BLOCKED: You're committing directly on 'main'.
```

**Member:** move the work to a branch and carry on:

```bash
git switch -c feature/my-change    # your uncommitted changes come along
git commit -am "..."
```

If commits already landed on local `main` (the hook was skipped), move them to
a branch and reset `main`:

```bash
git branch feature/my-change       # keeps the commits on a branch
git reset --hard origin/main       # puts local main back
git switch feature/my-change
```

## 7. Someone pushes to `main` anyway

This happens without the hooks, with `--no-verify`, or with the web editor.

1. **Automatic, within about a minute:** `main-guard` saves the commits on a
   `rescue/main-<date>-<sha>` branch, moves `main` back, and opens an issue
   that mentions the person and links the rescue branch.
2. **Member:** opens a pull request from the rescue branch (the issue has the
   link), and resets their local `main` (the issue has the commands).
3. **Approver:** reviews and merges it as usual.

Nothing is lost.

## 8. Someone merges without an approval

1. **Automatic, within about a minute:** same as scenario 7. The commits go to
   a rescue branch, `main` moves back, and an issue explains that the pull
   request needed an approval.
2. **Member:** opens a new pull request from the rescue branch (a merged pull
   request can't be reopened) and waits for the green `approval` status.

## 9. A secret gets committed

- **Before it's pushed (automatic):** the hook stops the commit and shows the
  file and line. **Member:** move the value to an environment variable or an
  ignored `.env` file, then commit again.
- **If it gets pushed anyway (automatic):** `secret-scan` fails on that push
  and the pull request. If it reached `main`, an issue is opened.
- **Member and owner:** **rotate the secret.** Revoke it with whoever issued
  it and make a new one. Deleting it from git doesn't make it safe again.

## 10. A student or outside contributor helps on one project

They work from a fork, so they can't push to our repo at all. GitHub enforces
that, for free.

1. **Owner, once for the org:**
   - Turn on *Org settings > Member privileges > Allow forking of private
     repositories*.
   - Turn on *Org settings > Actions > General > Run workflows from fork pull
     requests* (private repos), without write tokens or secrets, so
     `secret-scan` runs on their pull requests.
2. **Owner, per person:** give them **Read** on the repo (as a member with no
   team, or as an outside collaborator on that repo).
3. **Student:** set up their laptop (scenario 1), then:

   ```bash
   gh repo fork chronos-space/smart-irrigation --clone
   cd smart-irrigation
   git remote -v    # "upstream" points at chronos-space, so the hooks are on
   git switch -c fix/sensor-calibration
   # ...work, commit, push to their fork...
   gh pr create --repo chronos-space/smart-irrigation
   ```

4. **Approver:** reviews and merges it.

## 11. Open-sourcing a project

1. **Owner:** scan the whole history for secrets first, since going public
   exposes every past commit:

   ```bash
   gh repo clone chronos-space/smart-irrigation /tmp/check && gitleaks git /tmp/check
   ```

   Rotate anything it finds before going on.
2. **Owner:** make it public (*repo Settings > Danger Zone > Change
   visibility*; only owners can), then:

   ```bash
   ./scripts/open-source.sh smart-irrigation --merge
   ```

   That turns on Discussions, private vulnerability reporting, secret
   scanning with push protection, Dependabot and CodeQL code scanning; adds
   the license (Apache-2.0), the sign-off check, OpenSSF Scorecard and a
   Dependabot config; applies the `Protect main` ruleset; and makes the repo's
   admins its code owners.
3. **Automatic from then on:** GitHub blocks direct pushes, and merges until a
   code owner approves and the `approval` and `dco` checks pass. Outside
   contributors' workflows wait for an owner to approve them.

## 12. Someone leaves

1. **Owner:** remove them from the org (*People > Remove from organization*).
   GitHub deletes their forks of our private repos.
2. **Owner:** rotate any shared secrets they had access to.

## 13. A project graduates

When a startup moves to its own GitHub organization:

1. **Owner:** *repo Settings > Danger Zone > Transfer ownership* to their
   organization.
2. The workflows go with the repo. They're free to keep, change or remove them.

## 14. Weekly check (owner, about 5 minutes)

The audit runs by itself once a week on an owner's Linux laptop, and a desktop
notification says whether anything needs fixing. Set it up once, from your
clone of this repo:

```bash
./scripts/schedule-audit.sh install
```

It catches up on its own if the laptop was off. `./scripts/schedule-audit.sh status`
shows when it last ran; the reports are in `~/.local/state/chronos-audit/`.
On another system, or to check right now:

```bash
cd chronos-space-.github && git pull
./scripts/audit.sh
```

What the report means:

- **`missing`, `changed` or `disabled` in the GUARD column:** run
  `./scripts/add-guardrails.sh REPO` and merge the pull request it opens.
- **A number in DIRECT:** look at those commits on `main`.
- **A number in ISSUES:** read and close the guard issues once they're handled.
  Delete `rescue/...` branches once their pull request is merged.
- **`missing` or `old` in AGENTS, or missing LABELS:** run
  `./scripts/add-guardrails.sh REPO` (it does both).
- **The Actions minutes line** at the end: how many of the 2,000 free minutes
  the private repos have used this month. Over 75%, see which repo is using
  them. At 100% the workflows stop until the 1st (nothing is charged).
- **Members without two-factor authentication:** ask them to turn it on
  (github.com/settings/security). Once everyone has, require it for the org.

## 15. Changing the guardrails

1. **Owner:** change it in this repo through a pull request:
   - the guard workflows: [`.github/workflows/`](.github/workflows)
     (`main-guard.yml`, `pr-approval.yml`, `secret-scan.yml`);
   - the laptop hooks: [`guardrails/hooks/`](guardrails/hooks).

   CI tests the hooks on Linux, macOS and Windows and lints the workflows.
2. **Automatic, once it's merged:** every repo runs the new workflows from its
   next push or pull request. Every laptop installs the new hooks within a
   day, the next time someone commits or pushes.
3. **Only if the short caller files in
   [`project-template`](https://github.com/chronos-space/project-template)
   change** (rare: new triggers or permissions): change them there, then roll
   them out with `./scripts/add-guardrails.sh REPO...` and merge those pull
   requests.

## 16. Adding another approver

- **For every repo:** make them an org owner. Keep owners to people you trust
  with everything.
- **For some repos:** give them the Admin role on those repos. On a public
  repo, then run `./scripts/sync-codeowners.sh REPO --merge` so GitHub accepts
  their approval too. On a private repo you can also name the approvers
  explicitly:

  ```bash
  gh variable set MAIN_GUARD_APPROVERS --body "Kronbii, alice" -R chronos-space/smart-irrigation
  ```

## 17. Working with an AI agent

1. **Member:** open the repo in their agent (Claude Code, Codex, Cursor...).
2. **Automatic:** Claude Code loads the org's rules and checks the laptop's
   setup at the start of the session (`.claude/settings.json`), and blocks
   attempts to get around the guards. Other agents read `AGENTS.md`, which
   tells them to run the same check.
3. **Agent:** works on a branch, files the bugs and follow-ups it notices as
   issues (`source: agent`), runs the repo's checks, and opens a pull request
   with the template filled in.
4. **Member:** reads the diff, then asks a repo admin for a review, like any
   other change.

## 18. Setting up a brand-new project with an agent

1. **Owner:** creates the repo (scenario 2).
2. **Member's agent:** follows "Setting up a new project" in `AGENTS.md`: the
   skeleton, formatting and linting, tests, one command that runs everything
   CI runs, a CI workflow, Dependabot, `.env.example`. Each goes in its own
   small pull request. It fills in the "This project" section of `AGENTS.md`
   and the README.

## 19. Releasing

**Maintainer:** once the pull requests for the release are merged:

```bash
gh release create v1.2.0 --generate-notes
```

The notes are grouped by the pull requests' `type: ...` labels.

## 20. Labels missing or out of date

`audit.sh` shows it in the LABELS column. **Owner:** `./scripts/sync-labels.sh`
(all repos) or `./scripts/sync-labels.sh REPO`.
