# Coach UI design

The visual reference for the coach screens: the lesson, Today, connecting an agent, and the coach's records. Same format as `docs/design/learning/` and `docs/design/v0.1.0/`: each `.dc.html` file is one board of the design canvas, plain HTML with inline styles, so sizes, colours, spacing and copy can be read from the source.

**`png/<Board>.png` is the reference image of each board** at its canvas size. After editing a board, run `node docs/design/coach/render-png.js` (needs Microsoft Edge). `support.js` renders the boards in a browser when served over http from the repo root.

The live canvas is the Claude artifact https://claude.ai/artifact/DpiEaJQFDdkdgERacBjzAP (private). Behaviour lives in `.scratch/coach/spec.md`; where the two disagree, the spec wins. Names, games, dates and numbers are invented. The lesson's chess was checked with Stockfish.

| Board | 1280×800 | 800×600 |
|---|---|---|
| Lesson: answering | `Main` | `LessonAnswerSmall` |
| Lesson: sent, the coach is reading | `LessonWaiting` | `LessonWaitingSmall` |
| Lesson: after the coach replies | `LessonReply` | `LessonReplySmall` |
| Lesson: trying another line | `LessonRetry` | `LessonRetrySmall` |
| Lesson: hint | `LessonHint` | `LessonHintSmall` |
| Lesson: solution | `LessonSolution` | `LessonSolutionSmall` |
| Lesson: the coach explains (`talk`) | `LessonTalk` | `LessonTalkSmall` |
| Lesson: `block` | `LessonBlock` | `LessonBlockSmall` |
| Lesson: no coach listening | `LessonNoCoach` | `LessonNoCoachSmall` |
| Lesson: done | `LessonClosing` | `LessonClosingSmall` |
| Today: next step | `Today` | `TodaySmall` |
| Today: unfinished lesson | `TodayUnfinished` | |
| Today: coach, no plan yet | `TodayNoPlan` | |
| Today: no coach yet | `TodayNoCoach` | |
| Connect: Claude Code, not connected | `Connect` | |
| Connect: Codex, connected but not listening | `ConnectCodex` | |
| Records | `Record` | |
| Records: editing a fact | `RecordEdit` | |
| Records: delete everything | `RecordDelete` | |

## How the lesson works

Bruno chose two directions, one for each moment (2026-12-30):

- **Answering is one thing at a time.** The question is large, the line has its own panel, and no conversation shows.
- **After sending, the panel becomes a conversation.** The answer goes in as the student's first message, with its line, and the coach's replies follow.

Rules the pictures can't show:

- "Try another line" goes back to the answering layout, with the coach's last message under the question and an empty line. "Back to the conversation" returns without sending, and keeps what was entered.
- "Ask the coach first" opens the conversation before any answer. The line and sentence stay as they were, and "Back to the question" returns to them.
- Asking with the coach away saves the question and shows the "Coach is away" card. In a `talk` step, "Next step" still works.
- The move list scrolls inside its panel and follows the last move, up to 12 plies (`LessonBlock`). The buttons under it stay put.
- Send stays off until there is at least one move and one sentence. In the conversation it stays off while the box is empty.
- Enter makes a new line in every box. Ctrl+Enter sends.
- The conversation scrolls inside its column and opens at the newest message. The header, the board and the reply box never move.
- "Next step" appears when the coach ends the step, usually with the solution.
- A hint and a solution are the coach's messages with a label. No button asks for them.
- A `block` shows no coach status, because nobody comments until the end. A question noted there is delivered with the answers.
- The board uses the student's own board and piece themes. Placeholder text is `#8a857c`. Focus is a 3 px `#ece9e4` ring, 3 px away from the control, and `#141412` on the green card. Each lesson board shows it on one control.
- At 800×600 the line, or the reply box, sits under the board.

## Today

Design A (https://claude.ai/artifact/DU5ddStU751DiYSFKWf6oS, private) predates the spec. Where they disagreed:

1. **"Open on Lichess"** became "Start lesson". The app never sends the student elsewhere to study.
2. **"This week's opening"** is gone. Opening training is out of scope.
3. **"Talk it through"** is gone. Key moments come after this version.
4. **The side rail** gained Coach (connection and records), Profile and Quit.

When a plan exists but the coach is away, Today keeps the next step and only the status changes, to "Coach is away". The student can still start, because a `block` runs alone and any answer is saved.

## Connect and records

- The commands are provisional: COACH-001 proves the real ones. `[port]` and `[token]` are filled in by the app.
- A filled green dot always means "Coach is here": the agent is waiting for the student. Anything else has a hollow grey dot: "No coach yet" before the first connection, "Coach is away" after it. Connect also says when the agent is connected but not waiting.
- If the port is taken, the status card reads "Another program is using P-Chess's port. Close it, then restart P-Chess."
- Connect and Records have no 800×600 board: their two columns stack, and the page scrolls.
- The rail's Coach item opens Connect until an agent has connected once, and Records after that. Records' status line leads back to Connect.
- "Past lessons, answers and decisions" opens a dated list, with no board of its own.
- Deleting asks once more in the same place, with the focus on "Keep it".

## Critic's findings

One round by an agent with no other context, 2026-12-30. All twelve were accepted.

| Finding | What changed |
|---|---|
| `TodayUnfinished` named the lesson's idea beside an unanswered position | The card says "Finish your lesson" |
| The hint had two right answers, g5 and h4 | It asks what the knight guarded, and which of those squares the queen wants |
| The solution didn't refute the student's own 5. Nf3 | It does now |
| The closing announced when the idea returns, and named a different idea from the lesson | It says "five mixed positions" and keeps to the opponent's best reply |
| Send looked active with an empty box | It is drawn off |
| "Connected but not waiting" was green in one place and grey in another | Green only when the coach is waiting |
| A 12-ply line didn't fit | The list scrolls; `LessonBlock` shows the full length |
| Placeholder contrast was 3.6:1 | The v0.1.0 placeholder colour |
| "The queen was free" was false | "The queen looked free, but taking it allowed mate" |
| Asking while the coach is away had no result | Rule added above |
| Phrases to say looked like buttons | Shown as quotes, each with Copy |
| `setx` doesn't reach a window already open, and a taken port had no message | Text on `ConnectCodex`; port message above |
