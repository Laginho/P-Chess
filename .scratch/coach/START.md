# Coach: start here

State on 2026-12-31: Waves 0, 1, and 2 are merged on `coach` (`COACH-001` through `COACH-008`, including design `COACH-003`). Next up: `COACH-009` through the `COACH-015` pause (do not start Phase 2 before Bruno tries one real lesson). Bruno approved the spec, the 28 tickets and the screens. This branch has everything in `main` up to PR #46 and PR #45 (6f40a95).

## Where to work

- **The base for these tickets is the branch `coach`, not `main`.** This overrides "Base branch" in `AGENTS.md` for the `COACH-*` tickets: branch from `coach` and open the PR into `coach`.
- Follow "How work is done here" in `AGENTS.md` (one thread, one branch, one PR, only Bruno merges). It replaced `ticket-flow` on 2026-12-31.
- `coach` is on GitHub since 2026-12-31, with Bruno's approval. The repository is public.
- Worktree: `C:\Users\bruno\.t3\worktrees\P-Chess\coach-7f5b7847670291c9`. If it is gone, make another from `coach`.
- This worktree has no engines, because they are git-ignored. Tests that use the real engines need them from the main checkout's `engine/` folder or `scripts/fetch-engine.ps1`. COACH-001, 002 and 008 don't.

## What to read

1. The ticket, in `issues/`.
2. The sections of `spec.md` it cites.
3. `open-questions.md`: Bruno's answers and the defaults that fill the spec's gaps. Where it differs from the spec, it wins.
4. For screens, `docs/design/coach/README.md` and its PNGs.
5. `docs/agents/gemini-workflow.md` if continuing with the Neon + Helium + Opus 5.6 workflow.

## Order

- **COACH-001 first.** It tests the connection the rest depends on. If it fails, stop and go back to Bruno. Checked on this PC: Godot 4.7 with its export templates, codex-cli 0.180.0 and Claude Code 2.1.358.
- COACH-002 and COACH-008 have no dependencies and don't touch each other's files.
- After those, follow each ticket's `Blocked by:`.
- **COACH-015 is a stop:** Bruno tries one real lesson, and every later ticket waits for his verdict.

## Limits

- Never read Plymentor's code (AGPL, ADR 0002).
- No usernames, real games or student data in tickets, fixtures or commits.
- The whole gate takes over 8 minutes with the real engines. It accepts a folder, `godot --headless -s tests/run.gd -- <dir>`, so parts can run side by side.
