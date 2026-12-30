# COACH-024: Today: one next thing to do
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-003, COACH-013, COACH-022
Review: agent
Difficulty: normal

- Primary files:
  - ui/today.gd, ui/today.tscn
  - tests/test_today.gd
  - ui/main.gd (only if the screen needs a new signal)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C16, user stories 16 and 17. Complete the screen from COACH-013 with design A as settled in `docs/design/coach/`: one card with what to do now, how long and why, then what comes next.

#### Acceptance criteria

1. Everything on the screen comes from the records, by the same rule as the brief's next step. Nothing is written there by hand.
2. The main button opens the activity in the app. Playing real games is the only task done elsewhere, and it is described, not linked as study material.
3. An unfinished lesson comes first.
4. With no coach connected it shows how to connect. With a coach and no plan it says "Tell your coach where you are and where you want to get".
5. A missed task doesn't add up with the next one.
6. The screen updates when the coach saves something while it is open.
7. It works by keyboard and at 800×600.

#### Notes

- **Conflict:** `poc/side-games`, in the main checkout, has uncommitted changes to `ui/home.gd`, `ui/home.tscn`, `ui/main.gd` and `ui/searching.gd`. Never touch that checkout. Today stays its own scene so that a later merge is small.

#### Verification

    godot --headless -s tests/run.gd
    Manual: compare with the boards, window at --position 3000,3000.

## Tests stage 2 writes (own commit, red)

- tests/test_today.gd: each state from records written by the test, a missed task, a change while open. Red: the card does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
