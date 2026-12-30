# COACH-012: Blocks, and leaving and resuming a lesson
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-011
Review: agent
Difficulty: normal

- Primary files:
  - coach/lesson_session.gd
  - ui/lesson.gd, ui/lesson.tscn
  - tests/test_lesson_screen.gd

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C12, §C13, user stories 9, 10 and 24. A `block` plays several answers with no comment until the end. Any lesson can be left and resumed.

#### Acceptance criteria

1. The app runs a `block` with no coach connected and hands over all its answers together at the end.
2. During a `block` there is no comment, result or hint, and the screen doesn't say whether a position holds a tactic. A question written during it is kept and delivered at the end.
3. Leaving at any point keeps finished answers and the open step. Resuming, also after restarting the app, returns to that step.
4. A line or sentence that was typed but not sent is still there on return.
5. A finished lesson shows its closing and task, and can't be answered again.
6. After a restart, a new agent's `wait_for_student` continues from the same step.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_lesson_screen.gd: a block with no coach, a question inside it, leaving in the middle of a block and of a guided step, and a restart with the same folder. Red: `block` steps don't play.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
