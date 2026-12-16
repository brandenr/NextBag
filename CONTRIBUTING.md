# Contributing

These rules are consistent across all Go Play Software repositories. They are
applied by `.github/workflows/repo-governance.yml`, which configures the
branch-protection rules, merge settings, and shared labels described below.
The workflow applies branch protection and merge settings using a short-lived
installation token from the `Branden CI Automation` GitHub App. The repository
must have the App installed, the `APP_CLIENT_ID` variable and the
`APP_PRIVATE_KEY` secret configured; repo-only label sync uses the built-in `GITHUB_TOKEN`.
See the workflow header for the required App permissions. Verify the latest
workflow result and live repository settings before claiming these protections
are enforced; a checked-in configuration alone does not establish that.

## Branch & PR workflow

- **Never push directly to the default branch.** Branch off it, open a pull
  request, and merge through the PR.
- **PR branches are deleted automatically after merge.**
- **No force-pushing** to the default branch, and it cannot be deleted.

## Merging a pull request

A PR can be merged only when:

1. **It has at least one approving review.** Repository admins may bypass this
   when working solo, but the intent is that nothing merges without a review.
2. **Every review conversation is resolved.**
3. **Required status checks pass**, in repos that have CI wired to run on PRs.
   (Only repos with a PR-triggered check enforce this; e.g. OutOfTimeGame
   requires the `godot-tests` check.)

## Code review

- **GitHub Copilot reviews every PR.** `.github/workflows/re-request-copilot.yml`
  requests a Copilot review when the PR opens and re-requests one on every push
  that changes the diff, so the bot always reviews the latest state. (Requires
  Copilot code review to be enabled on the account.)
- Repo-specific review priorities live in
  `.github/instructions/project.instructions.md` where present.

## Issue labels

A shared baseline label set is kept in sync across the owner's personal repos
from `governance/labels.json` in `brandenr/claude-plugins`. A repo's own labels
go in `.github/labels.local.json`; labels in neither file are left alone:

| Label | Use |
|-------|-----|
| `bug` | Something isn't working |
| `enhancement` | New feature or improvement |
| `documentation` | Docs changes |
| `test` | Test coverage |
| `refactor` | Cleanup / tech debt, no behavior change |
| `chore` | Tooling, CI, deps, maintenance |
| `question` | Needs a decision or more info |
| `good first issue` | Good for newcomers |
| `blocked` | Blocked on an external dependency |
| `needs triage` | Not yet triaged |
| `high priority` | Do next -- serious user impact or blocks other work |
| `medium priority` | Real bug or gap; schedule soon |
| `low priority` | Nice to have; not blocking near-term work |
| `duplicate` / `wontfix` | Self-explanatory |

### Ownership routing

- **`waiting for Branden`** -- the ball is in the owner's court (their action or decision).
- **`waiting for Alex`** -- the ball is in Alex's court.
- Work that is Alex's to do is **assigned to him** (`@Berggs-2`) in addition to,
  or instead of, the label.

## Updating the rules

Edit `.github/repo-governance.json` (protection + merge settings) or
`.github/labels.local.json` (this repo's own labels), merge the change, and the
governance workflow re-applies them. You can also trigger it manually from the
**Actions** tab. Change shared labels in `brandenr/claude-plugins`
(`governance/labels.json`); merging there pushes them to every listed repo.
