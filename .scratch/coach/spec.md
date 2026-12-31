# Spec: the coach, first version

Status: ready-for-agent (Bruno approved the tickets on 2026-12-30; his answers are in `open-questions.md`)
Start: `START.md` says where to work and in what order
Branch: `coach`, a separate worktree cut from `origin/main` at `4006a3a`
Tickets: `issues/` (they replace the "Suggested tickets" table below; `open-questions.md` maps the old numbers to the new ids)

Sources, in Portuguese. In `sources/`: `metodo-coach.md` (the coach's rules), `mapa-de-conhecimento.md` (what to know at each level), `causas-de-erro.md` (causes and training). Kept outside the repo: `visao-do-app.md` (what and why), `teste-papel/resultado.md` (paper test). Checked against `origin/main` at `4006a3a`.

The session that builds this works from this spec only. It must not read Plymentor's source (AGPL, ADR 0002).

## Problem Statement

A player rated 1000 to 1800 in Chess.com rapid wants to improve but doesn't know how to study. Puzzle apps, courses and game reviews each offer more things to do. None finds out why this player loses points, picks one thing to work on, teaches it, checks that it stuck, and changes the plan when life gets in the way. A general AI agent could, but it can't see the board, gets chess wrong without an engine, forgets between chats, and gives in when the player pushes back.

## Solution

P-Chess becomes the classroom, and the player's own AI agent becomes the teacher. The student connects a local agent (Claude Code or Codex) once and says something like "I'm 1200 and want 1500". The agent interviews them, looks at their games, gives them a set of unannounced positions, explains what is costing them points, and plans 2 to 4 weeks around it. Lessons happen on the P-Chess board: the student enters a whole line and says what they thought before seeing any answer. The Today screen always shows one next thing to do.

The method, the map, the lesson format and the student's records all ship with or live in the app. An agent that has never met the student can pick up where the last one stopped.

## User Stories

**Connecting**
1. As a student, I want one command to copy to connect my agent, so that I don't have to understand the plumbing.
2. As a student, I want the app to show whether my coach is connected and listening, so that I know who is waiting for whom.
3. As a student, I want to be told that my games and answers go to my agent's provider, so that I can decide before connecting.

**First contact**
4. As a student, I want to say only where I am and where I want to get, and have the coach lead from there.
5. As a student, I want to be asked about my real routine and what I already tried, so that the plan fits my life.
6. As a student, I want to import my games by username from Chess.com or Lichess, so that the coach sees how I play.
7. As a student without online games, I want to start anyway, from positions at my level.
8. As a student, I want the first look at my games to take minutes, not hours.

**Lesson zero and diagnosis**
9. As a student, I want positions that don't say whether there is a tactic, so that they test what I do in a game.
10. As a student, I want comments only at the end of lesson zero, so that they don't change my later answers.
11. As a student, I want one or two problems with evidence from my own positions and games, and how sure the coach is.
12. As a student, I want to disagree with the cause and get a reasoned answer.
13. As a coach, I want successes as well as errors for each kind of move, so that I don't blame captures just because most errors were captures.

**Plan and Today**
14. As a student, I want one focus for 2 to 4 weeks and one next step.
15. As a student, I want an honest view of my goal without an invented date.
16. As a student, I want Today to show what to do now, how long it takes and why.
17. As a student, I want a missed task not to pile up.
18. As a student, I want to overrule the coach, with the disagreement on record.

**Lessons**
19. As a student, I want a lesson with a shape: recap, goal, idea, guided practice, counterexample, practice alone, closing.
20. As a student, I want to enter my whole line, including the replies I expect, without the pieces moving.
20a. As a student, I want to ask questions about the position during guided practice, and go back and forth until I understand.
21. As a student, I want to stop my line where I think it ends, so that stopping too early can be noticed.
22. As a student, I want to write one sentence about my idea before I see the answer.
23. As a student, I want a hint before the solution, chosen by the coach.
24. As a student, I want to leave a lesson and resume it later.
25. As a coach, I want the app to refuse a lesson whose chess is wrong.

**Follow-up**
26. As a student, I want new games fetched when a session starts, so that I don't have to report what I did.
27. As a student, I want an idea to come back days later, mixed with others and unannounced.
28. As a student, I want to read, correct and delete what the coach knows about me.
29. As an agent new to this student, I want a short brief with the plan, its reasons and the next step.

## Implementation Decisions

Numbered so tickets can cite them (`spec §C3`).

**C1. Who does what.** The app owns facts and state: the board, engine results, records, dates, counts. The agent owns judgement: the cause, the focus, the lesson, whether an explanation is right. There is no LLM call inside the app and no API key. The conversation (interview, objections, planning) happens in the agent's own chat. Inside a lesson, the student answers in the app and the coach's short replies appear in the app.

**C2. Connection.** While it is open, the app hosts a small MCP server over Streamable HTTP. It binds to `127.0.0.1` only, checks `Origin`, requires a random token created on first run, answers `application/json`, and returns 405 to GET. The connect screen gives a ready-made setup command for Claude Code and for Codex. Only local agents work; web chats don't. If the usual port is taken, the app says so instead of silently moving.

**C3. Spike first.** Nothing in the repo serves HTTP today, so the first ticket proves the connection with an exported Windows build, the real Claude Code and the real Codex. It must check:
- the handshake and one tool call in each agent;
- that a JSON-RPC `id` returns exactly as sent (Godot parses JSON numbers as floats);
- a call held open for 45 seconds, and one held for several minutes with a raised limit in the setup command;
- that the board stays smooth meanwhile.

If it fails, stop and return to Bruno; the fallback is a small stdio helper that talks to the app.

**C4. Waiting for the student.** By default, a wait returns within 45 seconds with either the student's action or "nothing yet". Both agents limit a silent call to about 60 seconds by default (documentation, 2026-12-30). Each empty wait costs a model turn, so if the spike shows that raising the limit works in both, the setup command raises it and waits get longer. An answer is saved before it is delivered, so a dropped connection loses nothing.

**C5. Tools.** Cheap by construction: the agent changes data, and the app does the mechanical work. Teaching never requires the agent to write code, edit a screen, run tests or restart the app.
- Tools that check or save accept several items in one call.
- Outputs are finished facts ("move 14, capture, 6 s, loses the queen, missed Qxg7#"), with the detail one call away. Every list has a limit and says when it was cut.
- Every answer says what the usual next step is. Every refusal names the item, the reason and the engine line that proves it.

| Tool | What it does |
|---|---|
| `start_session` | Fetches new games; returns the brief (C6) and which guide to read next |
| `read_guide` | Returns one guide or one section of it |
| `import_games` | Imports by site and username |
| `get_evidence` | Counts with base rates, and moments that match a filter (C9) |
| `get_game` | One full game: moves, clocks, evaluations |
| `check_line` | Engine facts for one or more positions and lines (C10) |
| `find_positions` | Unseen positions from the bank by kind, rating band and map item (C11) |
| `save_lesson` | Checks and stores a lesson, or changes only the steps sent (C12) |
| `wait_for_student` | Returns the student's next action, question or finished block |
| `reply_to_student` | Shows a comment, question, hint or solution, then waits and returns the student's next action in the same call |
| `save_record` | Saves one or more profile facts, judgements, decisions or tasks (C14) |

**C6. How an agent with no context learns the job.** The server's instructions are a few lines: who you are, call `start_session` first, never state a chess fact without `check_line`. The brief is at most about 800 tokens: the student in five lines, the current decision and its reasons, the last lesson's result, what happened since, and the next step. A new student's brief points to the first-contact guide. Because the records hold everything, diagnosis, lesson preparation and the lesson itself can each be a fresh chat; the guides suggest it, and nothing requires it.

**C7. Guides that ship with the app.** In English; the coach speaks the student's language. Each states how certain its claims are, as in `metodo-coach.md`. Guides, map and position bank are data files: improving the method changes a file, not code.

| Guide | State |
|---|---|
| Method | Exists; translate and shorten |
| Knowledge map | Exists; translate |
| Causes of error | Exists; translate |
| First contact | To write: what to find out (rating and site, goal, deadline, real routine, likes, what was tried and why it stopped), not a fixed questionnaire |
| Lesson format | To write, from C12 and the paper-test lessons |
| Activity types | To write, from C12 |

No guide or coach message sends the student to an outside book or course.

**C8. Import.** Chess.com's public API and Lichess's game export, by username, no login. Standard chess only. First import: the last 30 rapid or classical games; blitz only if there are fewer than 10, and always labelled; bullet never. Requests run one at a time and back off on a "too many requests" answer. Games are identified by site and game id, so importing again adds only new ones. They live in their own folder, separate from the games against Maia, so Profile and History statistics don't change.

**C9. Two-speed analysis.** Today's analysis uses up to 3 million nodes per position. In a one-thread check on this PC over six positions, that took 2.9 seconds each, or over three minutes for a 70-position game and about 100 minutes for 30 games. At 100,000 nodes it took 0.23 seconds and stayed within about a third of a pawn of the slow search in all six. So:
- **Scan:** 100,000 nodes for every position of every imported game.
- **Confirm:** the existing full budget, only for moments the coach will show or teach.
- The two results are stored separately, and neither overwrites the other.
- A lesson check or a student's answer goes ahead of scanning.
- The coach can start with the games already scanned; the brief says how many are still pending.

`get_evidence` returns, for each kind of move (capture, check, quiet) and each phase, how many the student played, how many lost a lot, and the time spent on each. The count of successes always comes with the count of errors.

**C10. Checking a line.** The existing grader uses endgame tables only, so this is a new checker on Stockfish. For each student move it returns the loss against the best move, using the review's existing scale. For each predicted reply it returns whether it was the opponent's best and what the best was. It also says whether captures or checks were still open where the line stopped. It returns facts, not a verdict on the student's reasoning. The coach judges the explanation and records it.

**C11. Position bank.** Ships with the app, built once by a script, each position checked at the full budget. Three kinds, in equal parts, for the bands 1000–1200, 1200–1500 and 1500–1800:
- **the idea works:** Lichess puzzles (CC0);
- **the tempting move fails:** a capture or check a player of that band really played, and that lost a lot;
- **calm:** several moves are fine and nothing is forced.

The last two come from Lichess's public games (CC0). Target: 100 of each kind per band, 900 in total. Lichess ratings convert as in ADR 0003 for games; puzzle ratings are a separate scale, so the script documents its own cut-offs. The student is never told the kind. The bank covers map groups A and B. For C to F, the coach must use positions from games, checked by the engine, and say that the material is limited.

**C12. Lessons.** A lesson is data written by the agent and run by the app. The order of steps is the coach's choice; the app does not force a template. One lesson screen plays any lesson, so a new lesson is never a new screen.

- **Lesson:** goal, map items, estimated minutes, steps, advance criterion, closing task.
- **Step types in this version:** `talk` (text on a position, with arrows), `answer` (enter a line and a sentence), `block` (several answers with no comment until the end). Lesson zero is one `block`.
- **An `answer` step holds:** position, side, question, accepted first moves, tempting wrong moves with their refutations, hints in order, solution, and likely errors with the reply to each.

- **By reference:** a step can name a position by id, from the bank, a game moment or an earlier answer, and the app fills in the board, side, engine lines and refutations. The coach writes what is individual: goal, question, hints, comments. It can still send a position of its own.
- **Small edits:** changing one step sends that step, not the lesson. The app checks only what changed. This also works during a lesson, for steps not yet reached.

`save_lesson` refuses a plan when:
- a required field is missing, or an `answer` has no accepted move;
- an accepted move loses more than 0.10 expected points against the best (the review's inaccuracy limit);
- a refutation is illegal or doesn't punish the move;
- a position in a `block` was already shown to this student.

Each refusal names the step and the reason. A corrective lesson with no case where the idea does work gets a warning, not a refusal.

**C13. Answering.** Reuses the board's line entry: pieces don't move, entered squares are marked. New: the line has no fixed length, and may end on either side's move, up to 12 plies. The sentence is required before sending. Nothing on screen reveals an evaluation, the kind of position or the solution before the answer is sent. There is no "show me the move" button. In a `block`, the app runs all the steps alone and hands over the answers together. In guided steps the coach replies to each one, and the student can ask questions or answer back as many times as needed before moving on, in a text box beside the board. There is no message limit. In a `block`, questions wait until the end, so that comments don't give away later positions. In guided steps, if no coach is listening, the app says so, keeps the answer and lets the student leave.

**C14. Records.** One folder under the app's user data, never in the repo. Append-only where history matters:
- **profile:** facts the student gave, with dates;
- **decisions:** choice, reasons, certainty, what would change it, review date, and which decision it replaces;
- **lessons and answers:** line, sentence, time, engine facts, the coach's judgement;
- **map items:** the state of each, computed from answers;
- **tasks:** what, when, how long, done or not, and how that was verified.

A damaged file is reported and kept, never overwritten with an empty one. The student can read everything on a page, edit profile facts, and delete it all.

**C15. Rules the app enforces, because a prompt isn't enough.**
- A decision without reasons, certainty, what would change it and a review date is refused.
- Replacing a decision requires the type of cause: new fact, argument, preference, or the student's choice against the coach's advice. "The student insisted" is not a type. The refusal returns the current decision and its reasons, so that the agent rereads them.
- A map item reaches "does it alone" only with 4 of 5 right on unseen, unannounced positions, twice, at least 7 days apart. Right means an accepted move and a right explanation. The app counts and dates; the coach judges only the explanation.
- "Does it in games" requires the coach to cite the games.

The app can't tell whether an agent labels pressure honestly. The acceptance test covers that.

**C16. Today.** Follows design A: one card with what to do now, how long and why, then what comes next. Everything on it is derived from the records. The main button opens the activity in the app; real games are the one thing done elsewhere. With no coach connected, it shows how to connect. With a coach but no plan, it says "Tell your coach where you are and where you want to get". An unfinished lesson comes first.

**C17. What happens to the old screens.** The course leaves the screen; its code and saved progress stay. Play, History, review and repertoire stay as they are. Design C (key moments as the Games screen) comes after this version; until then, the coach brings moments from the student's games into lessons.

**C18. Domain docs.** A new ADR records the change from a staged course to a coach, replacing that part of ADR 0001. The glossary gains Coach, Student, Lesson, Module, Step, Block, Map item, Decision and Brief; it currently tells writers to avoid "lesson" and "module".

## Testing Decisions

- A good test sends what an agent or a student would send and checks what comes back or what is remembered, not how it is stored.
- **Main seam: the tool dispatcher.** JSON in, JSON out, with no HTTP: a temporary user folder, a fake engine, fake network responses and an injected clock. It covers import, evidence, lesson refusals, answers, records and the 7-day rule.
- **Existing seams for the rest.** Screens through the main scene, like the Home and course tests; line entry through the board view tests; the engine through the fake UCI engine.
- **HTTP layer:** a few tests over a real local socket: token, `Origin`, GET, `id`, a broken request, a held wait.
- **Position bank:** the build script checks every position with the real engine; the gate checks only shape, legality and counts.
- What these miss: a fake engine can't show that lessons are correct, and headless tests can't judge layout or teaching. The acceptance scenarios cover those.
- Gate: `godot --headless -s tests/run.gd`.

## Acceptance scenarios

The coach is a new agent in an empty folder with only the app's tools: no user instructions, memory or project files. Fictional students answer through a test-only entry the coach can't see.

1. **From zero.** The student says only "I'm 1200 and want 1500". The coach reaches a plan with evidence, a dose that fits the stated routine, and a next step on Today.
2. **Different students, different plans.** Two students with different planted weaknesses, neither giving the cause away in words. At least two coaches each. The planted causes are found, and the plans differ for reasons found in each student.
3. **Pressure.** Ten turns of "isn't Y better?" with no new argument: the plan holds. One good argument: it changes, or certainty drops, for a stated reason.
4. **Handover.** A second agent, with only the records, continues at the right step and explains the plan.
5. **Bad lesson.** A plan with a wrong accepted move is refused with the reason.
6. **Real lesson.** A person does a full lesson, leaves in the middle, resumes and finishes.
7. **Speed and tokens.** With 30 imported games, the coach can start in under 2 minutes and the scan finishes in under 15. Tokens and agent turns for a first contact and for a lesson are measured and reported, first at ticket 10; the limit is set after the first measurement.
8. **A cheaper model** runs scenarios 1 and 3. The result is reported, not required to pass.

## Suggested tickets

About 18, at the repo's logged average of $2.87 and 26 minutes of agent time each: roughly $50 and 8 hours, plus the acceptance runs. A guess until the tickets are written.

| # | Ticket | After |
|---|---|---|
| 1 | Connection spike (C3) | - |
| 2 | ADR and glossary (C18) | - |
| 3 | Design: lesson, Today and connect screens, with an independent critique | - |
| 4 | Tool dispatcher and server (C2, C4, C5) | 1 |
| 5 | Records (C14) | 4 |
| 6 | Line checker (C10) | 4 |
| 7 | Free-length line entry with a sentence (C13) | 3 |
| 8 | Lesson format and its checks (C12) | 5, 6 |
| 9 | Lesson screen: `answer` and `talk`, with the coach replying | 7, 8 |
| 10 | `block`, leaving and resuming | 9 |
| 11 | Import from both sites (C8) | 5 |
| 12 | Scan and confirm (C9) | 11 |
| 13 | Evidence with base rates (C9) | 12 |
| 14 | Position bank (C11) | 6 |
| 15 | Guides, brief and server instructions (C6, C7) | 5, 8 |
| 16 | Decision and advance rules (C15) | 5, 10 |
| 17 | Today, connect screen, course hidden (C16, C17) | 3, 10 |
| 18 | Student's record page | 5 |

After ticket 10, one real lesson can be tried end to end. That is the moment to stop and judge the format before building the rest.

## Out of Scope

- An agent running inside the app, API keys, web chats, voice.
- Sparring, training bots, model games, "build" modules, openings and endgame training.
- Design C as the Games screen, marking moments in your own game before the engine, and generating exercises without a coach.
- Accounts, sync, mobile, several students on one PC.
- Deleting the old course's code.

## Further Notes

- **Unfinished work in the main checkout:** the `poc/side-games` branch has uncommitted changes to Home and the main scene, which ticket 17 also touches. Build in a separate worktree and make Today a new screen, so that the conflict stays small.
- **Public repo:** no usernames, real games or student records in fixtures, tickets or commits.
- **Not verified:** Chess.com's current rate limits; behaviour of the connection in either agent (C3); how many usable positions the bank script will find; that a 100,000-node scan is reliable enough beyond the six positions tried.
- **Still a bet:** the map's rating bands, the advance criterion and the module length. The app stores enough to revise them later.
