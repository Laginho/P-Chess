# COACH-019: Build the position bank
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-015, COACH-021
Review: agent
Difficulty: hard

- Primary files:
  - New: scripts/build_position_bank.py
  - New: scripts/test_build_position_bank.py
  - scripts/calibrate_time.py (reuse `pgn_stream`; no change in behaviour)
  - New: data/coach/positions.json
  - New: tests/test_coach_position_bank.gd
  - docs/THIRD_PARTY.md

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C11. A script builds the bank once from Lichess's CC0 puzzles and public games, and the result ships as data.

Lichess games convert as in ADR 0003 (Lichess = Chess.com + 300), so the bands 1000–1200, 1200–1500 and 1500–1800 are 1300–1500, 1500–1800 and 1800–2100 on Lichess. Puzzle ratings are another scale; the script documents its own cut-offs.

#### Acceptance criteria

1. Up to 100 positions for each kind (the idea works, the tempting move fails, calm) in each band. A cell that falls short is reported with its count and never filled with weaker positions.
2. Each position is checked at the app's full budget. "The tempting move fails" is a capture or check played by someone of that band that lost more than 0.20 expected points. "Calm" has at least three moves within 0.05 of the best and no forced win. The other limits are constants at the top of the script.
3. Each position stores id, FEN, side, kind, band, map items (groups A and B only), accepted moves, tempting move and refutation where they apply, and its source file. No username, game link or player data is stored.
4. No position appears twice, compared without move counters.
5. The same inputs and seed give the same bank. A stopped run can resume. Downloads and caches stay outside the repo.
6. The gate checks shape, legality and counts without an engine.
7. `docs/THIRD_PARTY.md` names the sources and their licence. No code from Lichess's puzzle tagger is copied (ADR 0002).

#### Notes

- At about 3 s a search, 900 accepted positions need at least 45 minutes of engine time, plus the rejected ones. On the Linux box, use the hard disk (AGENTS.md).

#### Verification

    python -m pytest scripts/test_build_position_bank.py
    godot --headless -s tests/run.gd
    Manual: 10 random positions of each kind read by Bruno.

## Tests stage 2 writes (own commit, red)

- scripts/test_build_position_bank.py: selection of each kind from invented games and a fake engine, band limits, duplicates, resume. tests/test_coach_position_bank.gd: the shipped file. Red: neither exists.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
