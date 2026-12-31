# P-Chess

A Windows chess app where the player's own AI agent acts as the coach, alongside play against Maia, a human-like bot, and game review. The app owns the board, engine facts and records; the agent teaches through it.

## Coach

**Coach**:
The player's own local AI agent (such as Claude Code or Codex) connected to P-Chess over MCP. It owns judgement — cause, focus, lessons and whether an explanation is right — and speaks the student's language.
_Avoid_: tutor, bot (reserve "bot" for Maia), assistant, in-app AI

**Student**:
The person improving with the coach through P-Chess.
_Avoid_: user (in teaching prose)

**Lesson**:
A teaching plan written by the coach as data and run on the lesson screen, with a goal, map items, estimated minutes, steps, an advance criterion and a closing task.
_Avoid_: class, unit

**Module**:
A 2 to 4 week stretch of study built around one focus and its lessons.
_Avoid_: stage, course, track

**Step**:
One item inside a lesson, played in the order the coach chose: `talk` (text on a position with arrows), `answer` (a line and an explanation) or `block` (several answers with no comment until the end).
_Avoid_: part, slide, card

**Block**:
A lesson step holding several unannounced `answer` positions run by the app alone, with no coach comment or reply until the end. Lesson zero is one block.
_Avoid_: test, quiz, batch, drill

**Map item**:
One skill or idea on the knowledge map, placed by rating band. The app tracks its state from answers and dates.
_Avoid_: topic, unit, concept

**Decision**:
A dated choice recorded by the coach (such as the current focus), with its reasons, certainty, what would change it, a review date, and any decision it replaces.
_Avoid_: recommendation, note

**Brief**:
The short summary returned when an agent starts a session, so a coach with no prior context can pick up: the student in five lines, the current decision and its reasons, the last lesson's result, what happened since, and the next step.
_Avoid_: prompt, handover note

## Shared

These terms are used by both the coach and the hidden course.

**Rating**:
The player's rapid rating on chess.com or Lichess, always shown on the chess.com scale (converted per ADR 0003).
_Avoid_: Elo, strength

**Position**:
A setup answered by entering a line.
_Avoid_: puzzle, exercise

**Line**:
The moves entered for a position, yours and the replies you expect. The course fixes its length before you commit; the coach allows up to 12 plies, ending on either side.
_Avoid_: variation

## Course (hidden)

The staged course below leaves the screen in COACH-025; its code and saved progress stay (`docs/adr/0004-the-players-agent-is-the-coach.md`). These terms apply only to that code and its files, not to the coach.

**Course**:
Everything the hidden course teaches, split into stages by rating. You only see your own stage.
_Avoid_: curriculum, programme

**Stage**:
The slice of the hidden course for one rating band. Your rating picks it.
_Avoid_: tier

**Unit**:
One topic inside a stage (the first is rook endgames), made of four parts.
_Avoid_: chapter

**Part**:
One of a unit's four steps, in order: theory pointer, solving, play-outs, pass test. Nothing is locked; any part opens from the unit page.
_Avoid_: section

**Theory pointer**:
The part that sends you to read elsewhere: a goal line, search terms and book chapters. It holds no explanation of its own.
_Avoid_: theory, reading

**Continue**:
The one button in the hidden course that picks your next thing to do: a due review check, then positions from your own games, then the next unfinished part, then the next unit.
_Avoid_: recommended

## Solving (hidden course)

These terms describe solving inside the hidden course. In the coach, an `answer` step has no fixed move count (up to 12 plies, ending on either side) and is sent with a written sentence instead of being committed.

**Commit**:
Sending your line to be graded. Only the first commit of a position can count as first try.
_Avoid_: submit

**Solved**:
A position whose committed line kept the result at every one of your moves without a slow detour.
_Avoid_: passed

**First try**:
Solved on the first commit. The first-try rate is shown apart from the solved count.
_Avoid_: first attempt, clean solve

**From your game**:
A position taken from one of your reviewed games, at the move where you changed the result. It joins the unit's positions.
_Avoid_: personal puzzle, your mistake, own-game card

## Play-outs and the test (hidden course)

**Play-out**:
Playing a position to the end against an opponent, either to convert or to hold.
_Avoid_: drill, sparring, practice game

**Convert**:
A play-out where you have the winning side: you pass by promoting or mating.
_Avoid_: win drill

**Hold**:
A play-out where you defend: you pass when the pawn is gone, after enough moves held, or when the game ends drawn.
_Avoid_: defend drill

**Perfect opponent**:
The tablebase-backed engine used in the pass test's play-outs, which never misses a defence or a win.
_Avoid_: Stockfish (as a role name), max level

**Pass test**:
The last part: unseen positions plus one convert and one hold against the perfect opponent. Passing it masters the unit.
_Avoid_: exam, quiz, final

## Unit status (hidden course)

**Unit status**:
Where a unit stands for you: new, in progress, mastered or needs review.

**Mastered**:
The status a unit gets when you pass its test. The badge stays even if a later review check is missed.
_Avoid_: complete

**Review check**:
A short set of positions that Continue offers 7 and 30 days after a unit is mastered.
_Avoid_: spaced repetition, refresher, quiz

**Needs review**:
The status of a mastered unit whose review check was missed.
_Avoid_: expired, rusty

## Play

**Sandbox**:
Quick games against Maia at 1+0, 3+2 or 5+0, outside the coach and the hidden course.
_Avoid_: quick play (in prose), free play, casual mode

**Maia level**:
The strength Maia plays at, named after its net ("Maia 1500"). In the hidden course it follows your rating; in the sandbox you pick it.
_Avoid_: difficulty, bot rating
