# COACH-017: Scan every game fast, confirm what matters
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-007, COACH-016
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/scanner.gd
  - New: tests/test_coach_scanner.gd
  - engine/analyser.gd (a node budget per run)
  - core/tunables.gd (the scan budget)
  - tests/test_analyser.gd
  - coach/coach.gd (own the scanner)
  - coach/line_checker.gd (go ahead of the scan)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C9. Imported games are scanned at 100,000 nodes per position in the background, and moments the coach will use are confirmed at the full budget.

What the code does today: `Analyser` always uses `ANALYSIS_NODES`, writes only when a whole game is finished, and `AnalysisQueue` derives one output path per game, drives History's counters and loses a game's progress when interrupted. The scan needs its own queue and files.

#### Acceptance criteria

1. Every position of every imported game is scanned at 100,000 nodes, on one thread, in the background.
2. Scan and full results live in different files, each with engine version and budget. Neither overwrites the other or is read as the other.
3. A single position can be confirmed at the full budget without analysing its whole game.
4. A lesson check or a student's answer starts without waiting for the game being scanned to finish. An interrupted game resumes from its last finished position, also after a restart.
5. The scan pauses during a game against Maia and never runs beside History's analysis at full threads.
6. The number of games scanned and pending is available to the brief.
7. History's queue, progress and cached analysis behave as before.
8. On Bruno's PC, 30 imported games finish scanning in under 15 minutes; the measured time is recorded.

#### Verification

    godot --headless -s tests/run.gd
    Manual: criterion 8 with the real Stockfish.

## Tests stage 2 writes (own commit, red)

- tests/test_coach_scanner.gd with the fake engine: the budget sent, separate files, one confirmed position, preemption, resume after a restart, pause during a game. tests/test_analyser.gd: the default budget is unchanged. Red: there is no budget argument and no scanner.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
