# COACH-008: Enter a line that can stop anywhere
Stage: to-implement
Status: ready-for-agent
Blocked by: none
Review: agent
Difficulty: normal

- Primary files:
  - ui/board_view.gd (entry mode)
  - tests/test_board_view.gd

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C13, user stories 20 and 21. The course's line entry has a fixed length and always ends on the student's own move: `start_entry(own_moves)` sets `entry_limit` to `2 * own_moves - 1`. Add an entry with no announced length that may end on either side's move, up to 12 plies. The sentence box belongs to the lesson screen (COACH-011).

#### Acceptance criteria

1. A free entry accepts 0 to 12 plies for both sides in turn, from White's or Black's move, and takes no thirteenth.
2. Pieces don't move and entered squares are marked as in the course. Promotion, castling and en passant work in the middle of a line.
3. Undo and clear work at any length, and `entry_changed` reports each change.
4. The course's fixed-length entry behaves exactly as before.
5. Entry stops at checkmate or stalemate because no legal move is left.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_board_view.gd: with input events, enter lines of 1, 2 and 12 plies, try a thirteenth, undo, promote, and start with Black. Red: the free entry does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
