# COACH-011: The lesson screen: talk and answer
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-003, COACH-008, COACH-010
Review: agent
Difficulty: hard

- Primary files:
  - New: ui/lesson.gd, ui/lesson.tscn
  - New: tests/test_lesson_screen.gd
  - ui/main.gd (add the screen)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C12, §C13, user stories 19 to 23. One screen that plays any lesson made of `talk` and `answer` steps, from the approved boards in `docs/design/coach/`.

#### Acceptance criteria

1. `talk` shows the text, the position and its arrows. `answer` shows the question and takes a line and a sentence, and it can't be sent with either one empty.
2. Before the answer is sent, nothing on screen reveals an evaluation, the kind of position or the solution. There is no "show me the move" button.
3. After sending, the coach's comment, question, hint or solution appears beside the board. The student can write back any number of times.
4. With no coach listening, the screen says so, keeps the answer and lets the student leave.
5. Typing in the text boxes never triggers a board or game shortcut, and Enter in a box doesn't send the line by accident. (`ui/solving.gd` captures Enter for the whole screen; don't copy that.)
6. The screen works by keyboard and at 800×600, and it uses the student's board and piece themes.
7. Text in the student's language displays correctly, accents included. Long text scrolls and never covers the board.

#### Notes

- `ui/main.gd` has uncommitted work on `poc/side-games` in the main checkout. Keep this change small.

#### Verification

    godot --headless -s tests/run.gd
    Manual: compare the running screen with the boards, window at --position 3000,3000.

## Tests stage 2 writes (own commit, red)

- tests/test_lesson_screen.gd, through the main scene like tests/test_course_screens.gd: play a two-step lesson with input events and a scripted coach; check each state, the missing coach and the shortcuts. Red: the screen does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
