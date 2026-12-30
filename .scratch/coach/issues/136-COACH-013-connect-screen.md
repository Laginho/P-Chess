# COACH-013: Connect a coach and open the lesson
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-012
Review: agent
Difficulty: normal

- Primary files:
  - New: ui/today.gd, ui/today.tscn (first version: connection and lesson only)
  - New: tests/test_today.gd
  - ui/main.gd, ui/home.gd, ui/home.tscn (one entry to the new screen)
  - tests/test_home.gd (test-only, if the new entry changes its layout)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C2, §C16, user stories 1 to 3. The first version of the Today screen: connect an agent, see whether it is there, and open the current lesson. It comes before the pause at COACH-015 because without it nobody could try a lesson. COACH-024 completes the same screen.

#### Acceptance criteria

1. The student picks Claude Code or Codex and copies the setup command COACH-001 proved, with its token filled in. It runs as pasted in Windows PowerShell 5.1.
2. Before the command, the screen says that games and answers go to the agent's provider.
3. The status shows not connected, connected or listening, and changes without reopening the screen.
4. A taken port or a server that couldn't start is explained in plain words.
5. With a lesson ready or unfinished, one button opens it. Without one, the screen says what to tell the coach.
6. Home has one entry to this screen, and everything else on Home works as before.

#### Notes

- **Conflict:** `poc/side-games`, in the main checkout, has uncommitted changes to `ui/home.gd`, `ui/home.tscn`, `ui/main.gd` and `ui/searching.gd`. Never touch that checkout. Keep the edits to Home and main to the one entry.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_today.gd, through the main scene with a fake server state: each status, the copied command, the notice, opening a new and an unfinished lesson. Red: the screen does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
