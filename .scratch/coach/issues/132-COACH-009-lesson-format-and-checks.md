# COACH-009: Store a lesson and refuse wrong chess
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-006, COACH-007
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/lesson_plan.gd
  - New: tests/test_coach_lesson_plan.gd
  - coach/records.gd (store lessons and the positions already shown)
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C12, tool `save_lesson`. A lesson is data: goal, map items, minutes, steps, advance criterion and closing task, with steps `talk`, `answer` and `block`. The app checks the chess and refuses what is wrong. In this ticket a step sends its own position; naming one by id comes in COACH-020.

#### Acceptance criteria

1. A valid lesson with the three step types is stored and survives a restart. The order of steps is free.
2. Refused, naming the step and the reason: a missing required field; an `answer` with no accepted move; an invalid position or side.
3. Refused, with the engine line that proves it: an accepted move that loses more than 0.10 expected points against the best; a refutation that is illegal or doesn't punish. "Punishes" means that the tempting move loses more than 0.10 and the refutation's first move is within 0.10 of the best reply.
4. Refused: a position in a `block` already shown to this student. Positions are compared by `Board.position_key()`, ignoring move counters.
5. A corrective lesson with no case where the idea does work is saved with a warning.
6. Sending one step changes only that step, and only that step is checked again. During a lesson this works for steps not yet reached and is refused for the others.
7. All problems found in the lesson come back in one answer, and long checks follow the partial-answer rule. A lesson is not available to the student until every step has passed.
8. `talk` accepts arrows given as squares and refuses invalid ones.
9. `tools/list` from the app's own `coach/coach.gd` includes `save_lesson`, so a connected agent can call it.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_lesson_plan.gd, through the dispatcher with the fake engine: one valid lesson, one lesson for each refusal, the warning, a changed step, and a partial check that is resumed. Red: the tool does not exist. Positions are invented for the tests.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
