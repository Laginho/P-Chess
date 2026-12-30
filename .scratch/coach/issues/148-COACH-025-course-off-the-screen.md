# COACH-025: Open on Today and take the course off the screen
Stage: blocked
Status: needs-info
Blocked by: COACH-024
Review: human
Difficulty: normal

- Primary files:
  - ui/main.gd, ui/main.tscn
  - ui/home.gd, ui/home.tscn
  - ui/profile.gd, ui/profile.tscn (the rating sentence, per open question 3)
  - tests/test_home.gd, tests/test_course_screens.gd, tests/test_review.gd, tests/test_profile.gd (test-only)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C17. The app opens on Today, Home becomes the Play screen, and nothing on screen leads to the course. Course code and `user://course.json` stay.

Three places outside Home also lead to the course: Review's "Practise in Rook endgames" marker (`review.unit_requested`, which also adds positions to the course), the rating dialog and Profile's rating sentence.

#### Acceptance criteria

1. The app opens on Today, with the way to Play, Games, Openings, Profile, Settings and Quit that the design settled.
2. Home has no Continue card and no Course row. Quick play, the Maia level and Custom work as before.
3. No screen, button or shortcut leads to the course map, a unit or the rating dialog. Review shows no marker and starts no tablebase scan for it.
4. An existing `course.json` is byte-for-byte unchanged after opening the app, playing and reviewing.
5. Course classes and data stay in the repo, and their own tests still pass. Tests that reach the course through Home open its screens directly.
6. Play, History, Review and Repertoire otherwise behave as before. Every "back" that led to Home still leads somewhere sensible.

#### Notes

- **Conflict:** `poc/side-games`, in the main checkout, has uncommitted changes to `ui/home.gd`, `ui/home.tscn`, `ui/main.gd` and `ui/searching.gd`, plus four new files. This is the ticket that collides most. Never touch that checkout.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_home.gd and tests/test_review.gd: no course entry, no marker, quick play intact; the app opens on Today; `course.json` untouched. Red: the course is on screen.

## Comments

- 2026-12-30 Blocked: Bruno wants `poc/side-games` merged first. When it is in `main` and this branch has it, set `Stage: to-implement` and drop the conflict note here and in COACH-013. Home then also has the "Side games" entry, which stays.
- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
