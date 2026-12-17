# NextBag — instructions for ChatGPT/Codex and other agents

## Start here

Before working in this repository, read **all of [PROJECT_GUIDE.md](PROJECT_GUIDE.md)**.
It preserves the maintained architecture, invariants, build/test guidance and
project knowledge for both Claude and Codex. This compact `AGENTS.md` is the
canonical agent entry point; `CLAUDE.md` is a relative symlink to it. Keep
project knowledge in `PROJECT_GUIDE.md` and collaboration rules here.

Read `CONTRIBUTING.md`. Use a branch and pull request for changes; never push
directly to the default branch. Preserve unrelated work and report which checks
actually ran. For code review, also read the applicable
`.github/instructions/*.instructions.md` files and respect their `applyTo` scope.

## Using either assistant

- Treat project rules in `PROJECT_GUIDE.md` as shared. Sections explicitly
  describing Claude Desktop, Claude Code permissions, or the Claude GitHub
  integration apply to those products; use the actual tools of this session.
- Keep real paths, GitHub labels, workflow filenames, action names, and mention
  tokens exactly as documented. `claude-ready`, `.claude/`, and `@claude-max`
  are existing identifiers, not text to replace with an assistant's name.
- `.claude/settings.json` configures Claude only. Codex uses its own permissions
  and plugin installation. See [AI_SETUP.md](AI_SETUP.md) for setup and limits.
- This is a personal `brandenr` repo. Shared plugins come from
  `brandenr/claude-plugins`; keep Go Play Software's marketplace separate.

## Collaboration and handoff

- Before editing, inspect the current branch/SHA, working tree, open PRs and
  issue ownership. Independent writers use separate branches.
- Serialize simulator runs that share a device.
- Default to a PR against the current remote default branch. Hand off the
  branch, base/head SHAs, changed files, checks actually run with results,
  remaining risks and next owner. An earlier passing run is not evidence for a
  later head.

## Skills

This repo has no repo-local skills. Shared skills are supplied by the plugins below.

Shared plugin selection for this repo: `dev@brandenr`, `ios@brandenr`.
If a shared plugin is unavailable, say so and use the repository's own guide;
do not claim it loaded. A private remote session needs access to both repos
to fetch shared plugins.

## Reuse, modern APIs, and comments

The full personal defaults live in [working-agreements](https://github.com/brandenr/claude-plugins/blob/main/plugins/dev/skills/working-agreements/SKILL.md);
this repo's specific rules take precedence.

- Write code the modern, standard, reusable way from the first commit, not
  as a later cleanup. Don't duplicate code unless it's truly required.
- Look for an existing implementation before adding one; a second copy is
  enough reason to consolidate into a shared type, view, modifier or helper.
  Avoid speculative frameworks.
- Use modern APIs supported by the pinned toolchain and deployment targets:
  `@Observable` (never `ObservableObject`), `@Entry` environment values,
  default `MainActor` isolation with `nonisolated`/`@concurrent` for off-main
  work, async sequences and `Task` (no `DispatchQueue` or block observers),
  Swift `Regex`, `os.Logger` (no silent `try?`), Swift Testing for unit tests,
  `PreviewModifier` sample data for previews, and the String Catalog with
  plural variations for user-facing text.
- Reuse the shared pieces before writing new ones: `AppServices` for every
  network call, `ServiceError`/`ServiceFailure` for failures, `SettingsKey`
  for stored settings, `PhotoInput` for picking or taking photos, and the
  feature-folder layout in PROJECT_GUIDE.md.
- Keep comments concise: intent, constraints, units, lifecycle, workarounds.

One app target serves iPhone, iPad and Mac; keep platform differences behind `#if` rather than new targets.
