# COACH-014: An agent with no context can start
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-009, COACH-010
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/brief.gd
  - New: data/coach/guides/lesson-format.md, data/coach/guides/activity-types.md
  - New: tests/test_coach_brief.gd
  - coach/coach.gd (register the tool)
  - coach/dispatcher.gd (the instructions sent on `initialize`)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C6, §C7, tools `start_session` and `read_guide`. Enough for a fresh agent to write and give one lesson: the server's instructions, a first brief built from the records, and the two lesson guides. The brief gains games and scan state in COACH-022, and the other guides come in COACH-021.

What the guides take from the method and the paper test, which are not in the repo:
- A good lesson plan had: one goal in a sentence; one or two questions the student reuses in the same words every time; a worked example, guided practice, a counterexample where the idea does work, and practice with no help; hints in order; likely wrong answers with a reply to each; a scoring rule that needs both move and explanation; a rule for what to cut if time runs short; and a closing with one small task.
- Certainty of each claim, from A (chess experiment) to E (our bet): the student tries and explains before seeing the answer, A, with beginners and one endgame only; the coach decides when to give a hint, A, original paper not read; feedback right after the attempt, B, except in a `block`; a hint before the solution, B; more explanation for beginners, B; ideas return days later, in new positions and mixed with others, B; aim at 70 to 80% right, D, with coaches disagreeing; skip positions too hard for the level, E.

#### Acceptance criteria

1. The server's instructions fit in a few lines: who you are, call `start_session` first, never state a chess fact without `check_line`.
2. `start_session` returns the student's facts, the current decision and its reasons, the last lesson's result, any unfinished lesson, the next step and the guide to read. For a new student it says so.
3. The brief stays under 3,200 characters (about 800 tokens) with full records, and says what it cut.
4. `read_guide` returns a guide or one section of it, and lists the names available when asked for one that doesn't exist.
5. The two guides are in English and tell the coach to speak the student's language. They cover every field and step type `save_lesson` accepts, the refusals, one complete example with an invented position, and how certain each teaching claim is.
6. No guide sends the student to an outside book or course.
7. The example in the lesson guide passes `save_lesson`.
8. Guides load in the exported build, and changing one needs no code change.
9. `tools/list` from the app's own `coach/coach.gd` includes `start_session` and `read_guide`, so a connected agent can call them.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_brief.gd, through the dispatcher: a new student, full records against the size limit, an unfinished lesson, a guide, a section, an unknown name, and the guide's example lesson with the fake engine. Red: the tools do not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
