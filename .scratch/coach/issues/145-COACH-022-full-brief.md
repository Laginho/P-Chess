# COACH-022: A brief that knows what happened since
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-018, COACH-021, COACH-023
Review: agent
Difficulty: normal

- Primary files:
  - coach/brief.gd
  - tests/test_coach_brief.gd
  - coach/coach.gd (give the brief its importer and scanner)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C6, user stories 26 and 29. `start_session` fetches new games and tells a coach who has never met the student where things stand.

#### Acceptance criteria

1. It fetches new games from the accounts already imported, within the partial-answer rule. With no network it returns the brief and says the games weren't checked.
2. The brief says how many new games arrived, how many wait for scanning, which tasks were done or missed, and which reviews and 7-day checks are due.
3. A missed task appears once and doesn't pile up; one missed repeatedly is pointed out.
4. The next step comes from the records: unfinished lesson, due check, due decision review, then the plan.
5. It stays within the size limit of COACH-014 with full records.
6. Two sessions with the same records and clock give the same brief.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_brief.gd: new games, no network, pending scans, missed tasks, each next step, the size limit. Red: the brief has none of these.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
