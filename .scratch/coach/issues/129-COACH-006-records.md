# COACH-006: Keep the student's records
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-004
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/records.gd
  - New: tests/test_coach_records.gd
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C14. One folder in user data holds what the coach knows: profile facts, decisions, lessons and answers, map items and tasks. `save_record` writes facts, judgements, decisions and tasks. The rules on when a decision may change or an item may advance come in COACH-023.

#### Acceptance criteria

1. `save_record` accepts several items in one call. A bad item is refused with its place in the list and the reason, and the good ones are saved.
2. Everything is dated from the injected clock and survives a restart.
3. Decisions, answers and judgements are append-only: a correction is a new entry that names the one it replaces.
4. A judgement refers to an existing answer. A task records what, when, how long, whether it was done and how that was verified.
5. A write that fails or is interrupted leaves the previous file intact and is reported to the agent.
6. A damaged file is reported and kept. It is never overwritten with an empty one, and the other files still load.
7. Nothing is written outside the coach folder: History, Profile and course files are byte-for-byte unchanged.
8. `tools/list` from the app's own `coach/coach.gd` includes `save_record`, so a connected agent can call it.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_records.gd, through the dispatcher with a temporary folder: save, restart and read each kind; mixed good and bad items; a damaged file; a failed write. Red: the tool does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
