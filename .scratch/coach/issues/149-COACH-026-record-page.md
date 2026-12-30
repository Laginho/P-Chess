# COACH-026: The student reads, corrects and deletes the records
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-003, COACH-023
Review: agent
Difficulty: normal

- Primary files:
  - New: ui/record_page.gd, ui/record_page.tscn
  - New: tests/test_record_page.gd
  - coach/records.gd (correct a fact, delete one, delete all)
  - ui/today.gd, ui/today.tscn (the way in)
  - ui/main.gd (add the screen)
  - coach/coach.gd, coach/scanner.gd, coach/importer.gd, coach/lesson_session.gd (stop work before deleting)
  - coach/brief.gd (mark what the student changed)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C14, user story 28. One page shows everything the coach knows.

#### Acceptance criteria

1. The page shows profile facts, decisions with their reasons, lessons and answers, map items and tasks, in plain words and with dates.
2. The student can correct or delete a profile fact. The coach's next brief uses the change and says the student made it. A deleted fact is really gone from the files.
3. "Delete everything" asks once more, inside the page, then removes records, imported games and their scans. Afterwards the app and the brief behave as with a new student.
4. Delete leaves alone the games against Maia, their statistics, settings, course progress and the connection.
5. A delete that fails halfway says what is left and can be repeated. A lesson or scan running at that moment writes nothing back.
6. A damaged file is shown as damaged, with its location.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_record_page.gd, through the main scene with a temporary folder: every kind shown, a corrected and a deleted fact, delete all with a scan running, a failed delete, files that must stay. Red: the page does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
