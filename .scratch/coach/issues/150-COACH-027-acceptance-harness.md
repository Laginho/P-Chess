# COACH-027: Fictional students for the acceptance runs
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-022
Review: agent
Difficulty: hard

- Primary files:
  - New: tests/acceptance/ (runner, students and README)
  - New: tests/test_acceptance_student.gd

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec "Acceptance scenarios". The original ticket table had no owner for this: a way for a scripted student to answer lessons and chat, unseen by the coach, and a runner that starts a new agent in an empty folder with only the app's tools.

#### Acceptance criteria

1. A fictional student has a rating, a routine, a planted weakness and invented games that show it. At least two students have different weaknesses, and neither gives its cause away in words.
2. The student answers lessons through a test-only entry. The coach's tool list and answers never mention it.
3. The entry is absent from the exported build.
4. The runner starts the chosen agent and model with no user instructions, memory or project files, and records the conversation, tool calls, tokens, turns and time outside the repo.
5. It can deliver ten turns of pressure without a new argument, and one good argument.
6. A second agent can be started on the same records.
7. No real games, usernames or personal data are in the students.

#### Verification

    godot --headless -s tests/run.gd
    Manual: one short run with a real agent, log location recorded.

## Tests stage 2 writes (own commit, red)

- tests/test_acceptance_student.gd: a student plays a lesson through the entry, and the tool list doesn't show it. Red: it does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
