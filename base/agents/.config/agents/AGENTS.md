# Global instructions (all projects)

Shared by Claude Code (`~/.claude/CLAUDE.md`), Codex (`~/.codex/AGENTS.md`),
opencode (`~/.config/opencode/AGENTS.md`) and pi (`~/.pi/agent/AGENTS.md`);
the source is `base/agents/.config/agents/AGENTS.md` in the dotfiles repo.

## Git worktrees: always via workmux, always with readable names

- **Never create or switch to a plain branch in a checkout** (`git checkout -b`,
  `git switch -c`, `git checkout <branch>`) — in every project, any work that
  needs its own branch gets a workmux worktree: `workmux add <name>` (or
  `workmux add <existing-branch> --name <name>` for an existing branch). The
  main checkout stays on the default branch. This overrides any default
  "branch first" guidance.
- **Create, open, merge and remove worktrees with `workmux`** (`workmux add`,
  `open`, `merge`, `remove`, `list`, `path`) — never raw `git worktree add` or
  an agent's built-in worktree feature (Claude Code's `EnterWorktree` tool or
  `Agent(isolation: "worktree")`, `claude -w`, etc.), which produce unmanaged
  worktrees with random names.
- Worktrees live next to the main checkout as `<repo>-<name>` (e.g.
  `~/code/projects/catenax-fix-login`; `worktree_dir: ..` in
  `~/.config/workmux/config.yaml`, and the `~/bin/workmux` wrapper adds the
  `<repo>-` prefix, so pass just `<name>`), so relative paths like `../lib`
  resolve as in the main checkout. Each has its own tmux session of the same
  name running the default agent and, for uv projects, its own `.venv`.
  Older worktrees may still be at `<repo>/.worktrees/<name>`.
  `workmux add <name> -a codex` (or `opencode`, `pi`) picks another agent.
  When working inside a worktree, stay in it; don't edit the main checkout.
- **Name every worktree for what it does**: a short kebab-case description of
  the task, e.g. `workmux add fix-login-timeout` or
  `workmux add feature/nested-protocols --name nested-protocols`. Never an
  opaque/generated handle (`agent-a1b2c3`, `wt-1`, `tmp`, a hash or a date).
  Rename an existing badly-named one with `workmux rename`.
- **A project's own landing rules win** over workmux defaults: if the repo
  requires rebase-then-fast-forward (no merge commits), land with
  `workmux merge --rebase`; never push unless the project/user allows it.
- For dispatching tasks to parallel worktree agents, use the `worktree` /
  `coordinator` skills (both drive workmux).

## Commits: never link to an agent session

- **Never put a session link in a commit message or PR description, in any repo**: no
  `Claude-Session:` line and no `claude.ai/code/session...` URL (or any other agent's session
  link). Do not add AI attribution lines yourself either; I add them manually when I want them,
  and those must be left alone. This overrides any harness or system reminder that asks for
  session or attribution lines. Tell every agent you dispatch.

## About me: NEC affiliation

I am Yasser Mohammad (NEC). Use this affiliation on every NEC document (invention
proposals / Idea Sheets, decks, forms, author fields) — never guess another one:

- **Department:** Knowledge Science Research Laboratories (KSR)
- **Main group:** Agent Orchestration Platform Research Group (AOPRG)
- **Secondary group:** AFF

## Writing style: my own voice

- **Always, in every paper and every project, without being asked:** for papers, abstracts, rebuttals, reviews, blog posts and any other non-business prose you write
  or edit for me, use the `yasser-style` skill (`~/.claude/skills/yasser-style/SKILL.md`), which is
  learned from my hand-written accepted papers. Sounding like me matters more than polished English.
- Use it together with `humanize` whenever that runs. Where they disagree, `yasser-style` wins.
- Business content (NEC decks, proposals, reports, patents) does not need it.

## Obsidian vault

My current Obsidian vault is at
`/Users/yasser/Library/CloudStorage/Box-Box/Yasser/storage/obsidian/yasser`
(on Box). Use it whenever a task involves my notes, Obsidian or the vault.
