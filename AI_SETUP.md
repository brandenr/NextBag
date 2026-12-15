# Using Claude or ChatGPT/Codex

Open this repository as a coding project in either assistant. `AGENTS.md` is the
canonical entry point; `CLAUDE.md` is a relative symlink to it so Claude and Codex
receive the same instructions. Both must read the complete `PROJECT_GUIDE.md`.
Update collaboration rules in `AGENTS.md` and detailed project knowledge in
`PROJECT_GUIDE.md`; do not create a second assistant-specific copy. The project
guide remains at the repository root to preserve its existing relative links.
Repo-local skills, when present, retain one source in `.claude/skills` and
relative links in `.agents/skills` for Codex discovery.

## Verify the shared instruction link

Git must check out `CLAUDE.md` as a real symlink, with target `AGENTS.md` and
tracked mode `120000`. On macOS/Linux, verify `readlink CLAUDE.md` prints
`AGENTS.md` and `cmp AGENTS.md CLAUDE.md` succeeds. `git ls-files -s CLAUDE.md`
shows the tracked mode. Verify this in a fresh checkout after changing the link.

On Windows or filesystems with symlinks disabled, the link can become a plain
file containing only `AGENTS.md`. Enable filesystem/Git symlink support and use
a fresh clone, preserving existing work. If symlinks are unavailable, explicitly
direct the assistant to read `AGENTS.md` and all of `PROJECT_GUIDE.md`; automatic
Claude entry-point loading is not established by that plain pointer file. Do not
replace the pointer with an independently maintained copy of the instructions.

## Shared plugins

Claude's existing marketplace setup is unchanged in `.claude/settings.json`
where present. The shared personal repository also supplies native Codex
packaging. On a machine with the current Codex CLI and GitHub access to
`brandenr/claude-plugins`, install this repo's selection:

```sh
codex plugin marketplace add brandenr/claude-plugins
codex plugin add dev@brandenr
codex plugin add ios@brandenr
```

Open a new session and verify the expected skills appear. To refresh the Git
marketplace, run `codex plugin marketplace upgrade brandenr`, then repeat the
`codex plugin add` commands above to refresh installed plugins.

These commands manage your Codex installation; they do not grant GitHub access.
A cloud session must be connected to this private repo, and separately to the
private shared marketplace if it needs those plugins. Instructions and local
skills work without the shared marketplace. An ordinary ChatGPT chat needs
the relevant files provided or connected; these files do not create that
connection or install GitHub review automation.

Provider-specific hooks, permissions, custom agents, and GitHub actions keep
their original meaning. Claude settings are not Codex permission grants.

References: [Codex instructions](https://learn.chatgpt.com/docs/agent-configuration/agents-md),
[skill discovery](https://learn.chatgpt.com/docs/build-skills), and the
[shared marketplace](https://github.com/brandenr/claude-plugins).
