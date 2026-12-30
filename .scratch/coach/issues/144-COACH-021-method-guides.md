# COACH-021: Method, map, causes and first contact
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-014, COACH-015
Review: human
Difficulty: normal

- Primary files:
  - New: data/coach/guides/method.md, causes.md, first-contact.md, knowledge-map.md
  - New: data/coach/map.json
  - data/coach/guides/lesson-format.md, activity-types.md (what COACH-015 taught)
  - coach/lesson_plan.gd (check map items against the map)
  - tests/test_coach_brief.gd, tests/test_coach_lesson_plan.gd

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C7. The rest of what the coach reads, in English, translated and shortened from the Portuguese sources the spec names. The sources are in `.scratch/coach/sources/`.

#### Acceptance criteria

1. The method keeps its rules and the certainty of each one, including resisting pressure, comparing errors with successes and never promising a date.
2. The map has every item of the source with id, band, what the student can do, sign that it is missing and prerequisites. `map.json` and the guide agree, and every prerequisite exists.
3. The causes guide keeps what the student tends to say and the training for each cause.
4. First contact lists what to find out (rating and site, goal, deadline, real routine, likes, what was tried and why it stopped) and says it isn't a questionnaire. It covers a student without online games.
5. The guides suggest separate chats for diagnosis, preparing and giving a lesson, without requiring it.
6. No guide sends the student to an outside book or course, or contains personal data or a student from the paper test.
7. `save_lesson` refuses a map item that isn't in the map.
8. `start_session` points a new student's coach to the first-contact guide.

#### Verification

    godot --headless -s tests/run.gd
    Manual: Bruno reads the guides.

## Tests stage 2 writes (own commit, red)

- tests/test_coach_brief.gd: every guide loads and the new student's pointer. tests/test_coach_lesson_plan.gd: the map's prerequisites and an unknown item. Red: the files do not exist.

## Comments

- 2026-12-30 Unblocked: Bruno approved copying the source texts into the repo.
- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
