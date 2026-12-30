# COACH-007: Check a line with Stockfish
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-004
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/line_checker.gd
  - New: tests/test_coach_line_checker.gd
  - engine/analyser.gd (read-only reuse of its score parsing and convergence; an extracted helper only if needed)
  - core/classification.gd (reuse of the expected-points scale; no change in behaviour)
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C10, tool `check_line`. The agent sends positions and lines and gets engine facts. `core/grader.gd` uses endgame tables only and stays as it is.

`Analyser` works on a whole game and writes a file at the end, and `LiveAnalysis` searches without end, so neither checks a single line as it stands. The "full budget" is `ANALYSIS_NODES` with the existing convergence stop.

#### Acceptance criteria

1. For each student move: the loss in expected points against the best move, on the review's scale (`Classification._ep`), and the best move.
2. For each predicted reply: whether it was the opponent's best and what the best was. A reply that loses no more than 0.02 (the review's "Excellent" limit) counts as best.
3. For the last position: whether captures or checks were still open, and which ones.
4. An illegal move or invalid position is refused with its place in the line. A finished game (mate, stalemate) is a result, not an error.
5. Mate scores and the side to move are handled for both colours.
6. Several lines in one call follow the partial-answer rule of COACH-004. Results are cached by position and budget, so repeating a call doesn't search again.
7. The answer gives facts and engine lines, never a verdict on the student's reasoning.
8. If Stockfish is missing or stops, the tool says so and the next call works once it is back.
9. While the student plays a game against Maia, checks are refused with that reason, since the app already pauses analysis then.
10. `tools/list` from the app's own `coach/coach.gd` includes `check_line`, so a connected agent can call it.

#### Verification

    godot --headless -s tests/run.gd
    Manual: one known tactic checked with the real Stockfish, output recorded.

## Tests stage 2 writes (own commit, red)

- tests/test_coach_line_checker.gd, through the dispatcher with the fake UCI engine: loss, best and non-best replies, open captures, mate for both colours, an illegal move, a slow engine (partial answer), an engine that stops, a repeated call. Red: the tool does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
