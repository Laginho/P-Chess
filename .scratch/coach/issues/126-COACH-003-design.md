# COACH-003: Design the lesson, Today, connect and record screens
Stage: done
Status: ready-for-human
Blocked by: none
Review: human
Difficulty: normal

- Primary files:
  - New: docs/design/coach/ (boards, PNGs and README, in the format of docs/design/learning/)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C2, §C12, §C13, §C16, user stories 2, 3 and 28. An attended session with Bruno: he picks the direction, then a critic with fresh context reviews it, at most two rounds, before he sees the final version. Today follows design A (https://claude.ai/artifact/DU5ddStU751DiYSFKWf6oS, private), reusing the v0.1.0 tokens.

Design A predates the spec and disagrees with it in four places. Settle each one here:
- its main button says "Open on Lichess", but the app never sends the student elsewhere to study;
- "This week's opening" with "Play it against Maia" is opening training, which is out of scope;
- "Talk it through, 2 or 3 key moments" is the Games screen of design C, postponed;
- its side rail (Today, Play, Games, Openings, Settings) has no Profile, no Quit and no way to the record page.

#### Acceptance criteria

1. Boards exist for: a `talk` step; an `answer` step while entering the line and sentence; the coach replying, with a question typed by the student; a hint; the solution; a `block` step; no coach listening; and the closing of a lesson.
2. Boards exist for Today with a next step, with no coach connected, with a coach and no plan, and with an unfinished lesson.
3. Boards exist for connecting (command for each agent, status, privacy notice) and for the record page (read, edit a fact, delete all).
4. Each lesson board works at 1280×800 and at the 800×600 minimum window, with keyboard focus visible.
5. Nothing on an `answer` or `block` board reveals an evaluation, the kind of position or the solution before the answer is sent.
6. The four disagreements above are settled, and the README records each choice.
7. Bruno approved the final boards, and the critic's findings are recorded with what was done about each.

#### Verification

    Manual: Bruno approves the PNGs.

## Tests stage 2 writes (own commit, red)

- None: design only.

## Comments

- 2026-12-30 Blocked: needs Bruno in the session to choose the direction. When he approves the boards, set `Stage: done` and add the ledger line.
- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
- 2026-12-30 First round shown to Bruno: three directions for the lesson, plus Today, Connect and the record page (https://claude.ai/artifact/DpiEaJQFDdkdgERacBjzAP, private). Waiting for Bruno's pick; the other states and 800x600 come after it.
- 2026-12-30 Bruno picked B for answering and A after the coach replies, and approved Today, Connect and the record page. The other states and 800x600 are drawn in `docs/design/coach/`, and one critic round is recorded in its README. Waiting for Bruno's approval of the final boards.
- 2026-12-30 Bruno approved the final boards. Done.
