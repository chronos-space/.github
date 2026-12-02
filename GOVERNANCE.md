# Governance

How decisions get made in Chronos Space projects. A project can add its own
`GOVERNANCE.md`; until it does, this one applies.

## Roles

| Role | Who | What they do |
|---|---|---|
| **Owners** | The organization's owners (see *People*) | Run the organization: members, repos, settings and these rules. Admins of every repo. |
| **Maintainers** | The admins of a repo. On public repos they're also its code owners (`.github/CODEOWNERS`) | Review, approve and merge pull requests, set the project's direction, and publish releases. |
| **Contributors** | Anyone who opens an issue or a pull request: members, students, outside contributors, and the AI agents working for them | Propose changes. Everyone follows the [code of conduct](CODE_OF_CONDUCT.md) and the [contributing guide](CONTRIBUTING.md). |

## How decisions are made

- **Day to day, through pull requests.** A change goes into `main` once a
  maintainer who didn't write it approves it (an owner's own change is the
  exception: owners can merge their own pull requests).
- **Bigger decisions** (a new framework or service, the data model, breaking
  changes, licensing) are written up as an architecture decision record in
  `docs/adr/` and merged like any other change, so the reasons stay on record.
- **When people disagree,** discuss it in the issue or pull request. If the
  maintainers can't agree, the owners decide.

## Becoming a maintainer

Maintainers are people who have contributed steadily and carefully to a
project. An owner gives them the Admin role on that repo (and, on public repos,
runs `scripts/sync-codeowners.sh`). Maintainers who step back, or who have
been inactive for six months, return to a contributor role. They're always
welcome back.

## Releases

Projects use semantic versions (`MAJOR.MINOR.PATCH`). A maintainer publishes a
release with `gh release create vX.Y.Z --generate-notes`. The notes are written
from the merged pull requests, grouped by their `type: ...` labels.

## Security and conduct

Report security problems privately, as described in [SECURITY.md](SECURITY.md).
Report conduct problems as described in the
[code of conduct](CODE_OF_CONDUCT.md).

## Changing this document

Through a pull request to [chronos-space/.github](https://github.com/chronos-space/.github),
approved by an owner.
