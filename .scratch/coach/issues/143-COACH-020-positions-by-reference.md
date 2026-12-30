# COACH-020: Use bank positions and game moments in a lesson
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-009, COACH-018, COACH-019
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/positions.gd
  - New: tests/test_coach_positions.gd
  - coach/lesson_plan.gd (steps that name a position by id)
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C5, §C11, §C12 ("By reference"), tool `find_positions`. The coach names a position and the app fills in the chess.

#### Acceptance criteria

1. `find_positions` filters by kind, band and map item, returns only positions this student has not seen, and says when few or none are left.
2. For map groups C to F it says the bank has nothing and points to positions from games.
3. A lesson step can name a bank position, a game moment or an earlier answer. The app fills in board, side, engine lines and refutations, and the coach's own fields win over none of those facts.
4. A game moment is confirmed at the full budget before the lesson is accepted.
5. An unknown id is refused by name. A referenced position goes through the same checks as one sent whole, including "already shown" in a `block`.
6. The coach sees the kind; the student's screen never receives it before the answer.
7. `tools/list` from the app's own `coach/coach.gd` includes `find_positions`, so a connected agent can call it.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_positions.gd, through the dispatcher with a small invented bank: each filter, seen positions, an empty group, the three kinds of reference, an unknown id. Red: the tool does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
