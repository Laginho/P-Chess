# COACH-010: Run a lesson between student and coach
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-005, COACH-009
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/lesson_session.gd
  - New: tests/test_coach_lesson_session.gd
  - coach/records.gd (answers and messages)
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C4, §C5, §C13, tools `wait_for_student` and `reply_to_student`. The state of a running lesson, with no screen: which step is open, what the student sent, what the coach replied. The split from COACH-011 keeps each ticket at one test seam.

#### Acceptance criteria

1. `wait_for_student` returns the next action (an answer, a question, a finished block, or leaving), or "nothing yet" after the wait length.
2. An answer is saved with line, sentence, time and engine facts before it is delivered. If the connection drops, the next wait delivers it again; an action is never lost or recorded twice.
3. `reply_to_student` shows a comment, question, hint or solution, then waits and returns the next action in the same call.
4. In a guided step the student and the coach can exchange any number of messages before moving on.
5. Hints come out in the lesson's order, and only the coach releases a hint or the solution.
6. If the engine is slow or missing, the answer is delivered with its facts marked as pending and is not held back.
7. Two waits at once don't both receive the same action, and the older one ends cleanly.
8. `tools/list` from the app's own `coach/coach.gd` includes `wait_for_student` and `reply_to_student`, so a connected agent can call them.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_lesson_session.gd, through the dispatcher with a fake clock and a scripted student: each action, an empty wait, a dropped delivery, a long exchange, a second wait. Red: the tools do not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
