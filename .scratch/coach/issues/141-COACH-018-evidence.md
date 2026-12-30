# COACH-018: Evidence with successes as well as errors
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-017
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/evidence.gd
  - New: tests/test_coach_evidence.gd
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C5, §C9, tools `get_evidence` and `get_game`, user stories 11 and 13. The coach sees how often each kind of move goes wrong out of how often it was played.

#### Acceptance criteria

1. For each kind of move (capture, check, quiet) and each phase: how many the student played, how many lost a lot, and the time spent. An error count never appears without the total it comes from.
2. "Lost a lot" uses the review's two bands, reported apart: more than 0.10 expected points (Mistake) and more than 0.20 (Blunder). Forced moves are counted apart.
3. A capture that gives check is counted once, by a rule the answer states. Phases follow one documented rule.
4. Moments can be filtered by kind, phase, loss, time spent and game. Each is a finished fact ("move 14, capture, 6 s, loses the queen, missed Qxg7#") with an id a lesson can use later.
5. Time spent counts the increment. A game without clocks says so and is left out of the time figures.
6. Each answer says how many games it covers, how many are pending, whether blitz is included and whether a moment comes from the scan or a confirmed search.
7. `get_game` returns moves, clocks and evaluations of one game within a stated limit.
8. `tools/list` from the app's own `coach/coach.gd` includes `get_evidence` and `get_game`, so a connected agent can call them.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_evidence.gd, through the dispatcher with invented games and stored scans whose counts were worked out by hand: totals, both bands, forced moves, increments, missing clocks, each filter, a cut list. Red: the tools do not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
