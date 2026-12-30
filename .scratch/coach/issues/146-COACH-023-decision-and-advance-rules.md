# COACH-023: Rules the app enforces on the coach
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-012, COACH-020, COACH-021
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/rules.gd
  - New: tests/test_coach_rules.gd
  - coach/records.gd
  - coach/coach.gd (put the rules in front of the records)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C15, user stories 14, 15, 18 and 27. The app refuses a decision without its reasons and counts progress by itself.

#### Acceptance criteria

1. A decision without reasons, certainty, what would change it or a review date is refused, naming what is missing.
2. Replacing a decision needs a cause: new fact, argument, preference, or the student's choice against the coach's advice. Any other cause is refused, and the refusal returns the current decision with its reasons.
3. A student's choice against advice is stored with the coach's disagreement.
4. An item reaches "does it alone" only with 4 of 5 right on unseen, unannounced positions, twice, at least 7 days apart. Below that, the state and what is missing are reported.
5. An answer counts as right when the move is accepted **and** the coach judged the explanation right. A move the lesson didn't list counts as accepted if it loses no more than 0.10 expected points, since calm positions have many good moves.
6. Only answers from a `block` count as unannounced. An answer after a hint, or on a position already seen, never counts.
7. "Does it in games" requires the ids of imported games. A state set directly by the coach is refused.
8. States are computed from the answers, so correcting a judgement changes them.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_rules.gd, through the dispatcher with a fake clock: each missing field, each cause, 3 and 4 of 5, 6 and 7 days, hints, seen positions, an unlisted good move, a corrected judgement. Red: anything is accepted.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
