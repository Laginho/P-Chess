# COACH-002: Record the coach decision and its vocabulary
Stage: to-implement
Status: ready-for-agent
Blocked by: none
Review: human
Difficulty: normal

- Primary files:
  - New: docs/adr/0004-the-players-agent-is-the-coach.md
  - docs/adr/0001-pivot-to-a-staged-learning-app.md (a "superseded in part by 0004" line only)
  - CONTEXT.md
  - docs/spec.md (new §17, the ticket table, in the shape of §16)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C1, §C17, §C18. Write down the change from a staged course to a coach, so later tickets share one vocabulary.

#### Acceptance criteria

1. ADR 0004 says: the player's own agent teaches through the app; the app owns facts and state, the agent owns judgement; there is no LLM call or API key in the app; the course leaves the screen while its code and progress stay.
2. ADR 0004 names each part of ADR 0001 it replaces: the course as the product, Home led by Continue, and players without a rating being out of scope (user story 7). ADR 0001 points to it.
3. `CONTEXT.md` defines Coach, Student, Lesson, Module, Step, Block, Map item, Decision and Brief, and its opening paragraph describes the coach.
4. No glossary entry tells writers to avoid a term the coach uses. Today "lesson" and "module" are avoided under Unit, "step" under Part, "lesson" under Theory pointer, "answer" under Line, and "level" and "band" under Rating and Stage. Each is resolved by scoping the course terms as hidden or by choosing another word.
5. `docs/spec.md` §17 points to the coach spec and lists the COACH tickets.

#### Verification

    Manual: read the three documents together.

## Tests stage 2 writes (own commit, red)

- None: documentation only.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
