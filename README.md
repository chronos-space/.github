# chronos-space/.github

Org-wide defaults and tooling for **chronos-space**.

- `profile/README.md` is shown on the org's GitHub page.
- `branch-protection/` holds the "Protect main" ruleset and the script that applies it.

## Rules for `main`

Every public repo in the org gets the **Protect main** ruleset:

- Changes reach `main` only through a pull request from another branch.
- A PR needs 1 approval from someone other than its author.
- New pushes to a PR dismiss earlier approvals.
- All review conversations must be resolved before merging.
- No force pushes to `main`, and `main` can't be deleted.
- Org owners may merge a PR without the approval, but can't push to `main` directly either.

The org is on GitHub Free, so rulesets only work on **public** repos and are
set per repo. Run the script after creating a new public repo:

```bash
./branch-protection/protect-main.sh my-new-repo   # one repo
./branch-protection/protect-main.sh               # every public repo in the org
```

It needs `gh` (logged in as an org owner) and `jq`, and is safe to re-run.
