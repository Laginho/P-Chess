# COACH-028: Run the acceptance scenarios
Stage: blocked
Status: ready-for-human
Blocked by: COACH-024, COACH-025, COACH-026, COACH-027
Review: human
Difficulty: normal

- Primary files:
  - New: docs/research/coach-acceptance.md (results only: no student records, real games or usernames)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec "Acceptance scenarios" 1 to 8. The last ticket: decide with evidence whether the first version is ready.

#### Acceptance criteria

1. Scenarios 1 to 6 run as written, each with what happened, passed or failed. Scenario 2 uses two students and at least two coaches each.
2. Scenario 7 reports the time until the coach can start, the scan time for 30 games, tokens and turns, against the limit set in COACH-015.
3. Scenario 8 reports a cheaper model on scenarios 1 and 3. It doesn't have to pass.
4. Scenario 6 is a lesson with a person. Bruno starts from zero, with an agent that knows nothing about the planning.
5. Each failure becomes a ticket or a decision by Bruno.

#### Verification

    Manual: Bruno reads docs/research/coach-acceptance.md.

## Tests stage 2 writes (own commit, red)

- None: product acceptance.

## Comments

- 2026-12-30 Blocked: the runs spend tokens on several agents and one scenario needs Bruno. Agree on the budget with him, then set `Stage: to-implement`.
- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
