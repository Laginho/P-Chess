# COACH-015: Pause: Bruno tries one real lesson
Stage: blocked
Status: ready-for-human
Blocked by: COACH-012, COACH-013, COACH-014
Review: human
Difficulty: normal

- Primary files:
  - New: docs/research/coach-first-lesson.md (findings and measurements only: no student records, real games or usernames)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec "Suggested tickets" (the pause) and acceptance scenarios 5, 6 and 7. Bruno has one full lesson with a new agent that has only the app's tools, then judges the format before the rest is built. Every later ticket is blocked by this one, so the unattended driver stops here.

There is no game import or position bank yet, so the coach writes its own positions and the app checks them.

#### Acceptance criteria

1. A new agent in an empty folder, with no user instructions or memory, connects with the copied command and prepares a lesson for the level Bruno states.
2. Bruno does the lesson: at least one `talk`, one guided `answer` with a question asked back, and one `block`. He leaves in the middle, resumes and finishes.
3. A lesson with a wrong accepted move is refused with the reason.
4. Tokens and agent turns are measured for preparing and for giving the lesson, empty waits counted apart. A limit is proposed for scenario 7.
5. Bruno decides on the format: keep it, change it (tickets edited or added before the rest starts) or stop.

#### Verification

    Manual: Bruno's lesson, with a run-ready PowerShell command for the game.

## Tests stage 2 writes (own commit, red)

- None: product trial.

## Comments

- 2026-12-30 Blocked on purpose: only Bruno can do and judge this lesson. After his decision, set `Stage: done` and add the ledger line; that releases COACH-016 onwards.
- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
