# chronos-space/.github

Organization-wide defaults and tooling for
[Chronos Space](https://github.com/chronos-space).

| Path | What it is |
|---|---|
| [`profile/`](profile/README.md) | The page people see at github.com/chronos-space |
| [`CONTRIBUTING.md`](CONTRIBUTING.md), [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md), [`SECURITY.md`](SECURITY.md), [`SUPPORT.md`](SUPPORT.md) | Defaults for every repo in the org that doesn't have its own |
| [`.github/ISSUE_TEMPLATE/`](.github/ISSUE_TEMPLATE), [`.github/pull_request_template.md`](.github/pull_request_template.md) | Default issue forms and pull request template |
| [`guardrails/`](guardrails/README.md) | How we keep `main` reviewed and secrets out of git |
| [`scripts/`](scripts) | Tools for owners: create repos, add guardrails, audit the org |

## For everyone: one-time setup

Install the git hooks on your machine. They stop commits to `main` and
commits containing secrets before anything leaves your laptop, and only in
chronos-space repos:

```bash
git clone git@github.com:chronos-space/.github.git chronos-space-.github
cd chronos-space-.github
./scripts/install-hooks.sh
```

You also need [gitleaks](https://github.com/gitleaks/gitleaks)
(`brew install gitleaks` on macOS).

## For owners

| Command | What it does |
|---|---|
| `./scripts/new-repo.sh NAME --private` | Creates a private repo from [`project-template`](https://github.com/chronos-space/project-template), with the guard workflows included |
| `./scripts/new-repo.sh NAME --public` | Same, plus the server-side `Protect main` ruleset |
| `./scripts/add-guardrails.sh REPO` | Adds or updates the guard workflows in an existing repo, through a pull request |
| `./scripts/protect-main.sh [REPO...]` | Applies the `Protect main` ruleset to public repos |
| `./scripts/audit.sh` | Checks every repo against the rules |

How it all fits together, and why, is in [guardrails/README.md](guardrails/README.md).
