# Structure study: `ui/main.gd` and `ui/review.gd`

Verdict: **Leave both `ui/main.gd` and `ui/review.gd` alone for now.**

Reviewed at `origin/main` (`6f40a95`), `origin/coach` (`9ad6d72`), with **0 open PRs** (`gh pr list --state open`).

## Plain-language summary for Bruno

You asked whether the two biggest files in the game are worth splitting up. **Our recommendation is to leave both files alone for now.**

- **The main game screen (`ui/main.gd`)** runs almost everything outside a finished game: the start menu, normal matches, clocks, buttons, keyboard shortcuts, fullscreen focus mode, Survival mode, and the endgame course drills.
- **The game-review screen (`ui/review.gd`)** shows a finished game or a saved game from History, displays Stockfish's evaluation and accuracy, lets you try out alternative moves ("what if I had played here?"), draws the move list and legend, and adjusts the layout for small windows.

Why leave both alone? Almost every mix-up we found in the project's history was caught before its change ever reached the main game. On the review screen, **one** try-out-move usability bug reached players in `main` and `v0.1.0` (after ~20 try-out moves, the current move and "Back to game" scrolled off-screen until you scrolled manually; fixed in PR #45), while **no known try-out-move bug that reached `main` corrupted saved-game review**. On top of that, trying out alternative moves shares the same move-entry step and the same engine-lines display as normal game review, so pulling it apart would touch many places across the screen for little safety gained. Meanwhile, **5, possibly 6** upcoming coaching tasks edit the main game screen, and one of them removes the course from the screen altogether.

| Option | What you gain | What you might notice breaking in the app | What happens if you do nothing |
| --- | --- | --- | --- |
| **Recommended: leave both alone for now** | Zero risk to the game, no clash with the coaching work, and no wasted work on course screens about to be hidden. | Nothing new. | Both files stay large, which is fine today—most real bugs that reached the main game were small layout, scrolling, shortcut, post-game exit, or saved-analysis mismatches, better protected by a few missing tests than by reorganizing code. |
| **Optional later: split try-out moves out of Review** | Clearer separation between reading a finished game and exploring "what if" moves. | Leaving a try-out line (via `Esc`, `Back to game`, clicking another move, or rematch), piece slide animations, the Stop button, error messages, board flip, or the two suggested engine lines. | Nothing urgent; only worth revisiting if future try-out-move edits start breaking normal game review. |
| **Optional later: split layout and legend out of Review** | Fewer visual-polish edits in the same file as Stockfish analysis. | Small-window (`800×600`) spacing, wrapped error messages, evaluation-bar alignment, the move-class legend popup, player names when flipped, or accuracy hiding before analysis finishes. | Visual tweaks keep landing in the same file, though splitting alone still would not stop screen-sizing timing bugs. |
| **Wait until after coaching: split course drills out of the main game screen** | Course drills and pass tests stop sharing buttons and clocks with normal games. | Entering or leaving drills, pass tests switching from puzzles to games, timeouts, hiding History saving, and clashes with the upcoming coaching tasks. | Low cost right now, since the upcoming coaching work is already about to hide the course from the screen. |

If you want one small, safe improvement before coaching lands, add the missing tests listed below rather than splitting code—they guard the few bugs that actually reached the main game.

---

## Detailed engineering assessment

### Summary of findings

- **Leave `ui/main.gd` alone.** **5, possibly 6** of the 28 coach tickets on `origin/coach` touch it (`COACH-005`, `COACH-011`, `COACH-013`, `COACH-025`, `COACH-026`, plus `COACH-024` only if `ui/today.gd` needs a new signal), and `COACH-025` takes the course off the screen entirely. Only **2** structural escapes cited below (`e266c42`, `e052e51`) reached `main` (alongside 2 event-order clock fixes; `3157ff0` fixed a latent flaw from PR #41 that only became user-visible inside PR #42 after `2a13608`).
- **Leave `ui/review.gd` alone for now.** Although **0 coach tickets** list it as a primary file (only `COACH-025` mentions `review.unit_requested` and `tests/test_review.gd`), re-examining the real code and merge history weakens the case for an immediate split:
  - Most of its commit count is iterative layout/visual polish (`UI-026` alone is 36 commits), not cross-area breakage.
  - **1** side-line usability bug reached `main` and `v0.1.0` (`6a3cca4` and `cefddfb`, `CLEAN-014`: after ~20 try-out moves, the current move and "Back to game" scrolled off-screen with no auto-scroll; shipped in `v0.1.0`—commit `85e00b3`, 2026-11-06; tagged 2026-11-07—and fix merged in PR #45 on 2026-12-31). **No known side-line bug that reached `main` corrupted saved-game review**—the two logic/error-handling bugs (`9da07f5`, `7d96767`) were caught inside PR #42 before merging. (The two queue/cache priority fixes previously grouped with them, `6f7d6f8` and `41517a5`, are from 2026-10-31—five days before side lines existed.)
  - Side-line state is tightly coupled across **16 fields** (lists, UI nodes, engine objects, and flags—not "16 shared flags") and over a dozen methods on `Review`, including `_on_board_move()` (which handles both main-line and side-line moves) and `_update_engine_lines()` (which draws both saved-game and side-line engine lines).
- **Optional deferred plan (at most 3 independent PRs, none recommended right now):**
  1. *(Optional, deferred)* Extract side-line exploration from `ui/review.gd`—only if side-line changes start breaking saved-game review on `main`, and ideally after introducing a shared engine-lines widget.
  2. *(Optional, lowest risk)* Extract layout geometry and the move-class legend popup from `ui/review.gd`—pure file-churn hygiene; does not prevent Godot timing bugs like `ea408a2`.
  3. *(Deferred until after `coach` / `COACH-025`, and only if the course stays active)* Extract course play-outs and pass-test orchestration from `ui/main.gd`.
- **Test-first guidance:** add relevant missing tests from "Untested behaviour today" before starting any optional split that touches that area.

## Size and churn

Measured across all **60 runtime GDScript files** under `core/`, `bot/`, `engine/`, and `ui/` (**12,572 raw lines**):

| File | Raw lines | Non-blank lines | Share of game code | Total commits | Non-merge commits | First-parent commits |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `ui/review.gd` | 1,575 | 1,458 | 12.5% | 97 | 94 | 12 |
| `ui/main.gd` | 1,385 | 1,258 | 11.0% | 103 | 97 | 25 |
| Combined | 2,960 | 2,716 | 23.5% | — | 10 touching both | — |

For comparison, the next largest or most-changed runtime files are `ui/history_screen.gd` (819 lines, 30 commits / 28 non-merge), `ui/board_view.gd` (600 lines, 30 commits), `core/course.gd` (458 lines, 19 commits), `core/board.gd` (435 lines, 6 commits), `core/history.gd` (334 lines, 25 commits), `ui/home.gd` (294 lines, 27 commits), and `engine/analyser.gd` (288 lines, 14 commits).

Why the commit counts look so high: almost all work happened on feature branches before merging (`first-parent` is only 25 for `ui/main.gd` and 12 for `ui/review.gd`). On `ui/review.gd`, **43 non-merge commits** came from layout/visual passes (`UI-026`, `PR #35`, `UI-033`, `b5e4205`, `4f8a307`); **2 commits** came from `CLEAN-014` (side-line usability fix); **14 commits** came from `REV-007` through `REV-011`. On `ui/main.gd`, **19 non-merge commits** came from `LEARN-*`.

## What each file is responsible for

### `ui/main.gd` (1,385 lines)

One top-level screen controller that owns every screen, engine, and game mode in the app:

| Area | Plain-language job | Exact locations |
| --- | --- | --- |
| App bootstrap and wiring | Instantiates all screens and services (`uci`, `tablebase`, `maia`, `preferences`, `history`, `analysis_queue`, `review`, `history_screen`, `settings_screen`, dialogs, course screens, `side_games`, `survival`), connects their signals, preloads the opening catalog, checks for Lc0 and Maia nets, and opens the first-run name dialog. | Fields `L38-67`, `L92-115`; `_ready()` `L161-333`; `_draw()` `L335-336` |
| Normal Maia game loop | Starts a game behind the Searching screen (pausing analysis, loading the Maia net, checking catalog/repertoire), handles turns, premoves, clock ticks, flags, draw offers/claims, double-Esc/button resignation (`ResignKey`), match scoring, saving to History, and opening the game-over panel. | `ResignKey` `L118-137`; `rematch()` `L155-158`; `_process()`/`_update_resign_button()` `L339-366`; `_input()` `L371-373`; `_resign()`/`_offer_draw()` `L408-423`; `_start()` `L426-588`; `_on_engine_stopped()` `L1000-1012`; `_on_maia_move()`/`_on_move_played()`/`_on_flagged()`/`_show_result()`/`_next_turn()` `L1177-1365`; score helpers `L1368-1385` |
| Screen routing and History review handoff | Switches between Home, Custom game (`Setup`), History, and Review; loads saved PGNs and repertoire snapshots when opening a game from History; wires Review's Rook-endgames marker to the unit page. | `_show_setup()` `L591-605`; `_show_home()` `L707-724`; `_show_history()` `L969-974`; `_review_history_game()` `L977-996`; `review.unit_requested` `L315-320` |
| Global hotkeys and live settings | Handles `Ctrl+,` (blocked by any visible screen drawn above Settings), `F` flip, `Space` rematch, `Esc` resign, and `F11` focus; pushes every setting change straight into the boards, clocks, sound player, analysis queue, and Maia. | `_unhandled_key_input()` `L376-399`; `_covers_settings()` `L402-405`; `_apply()` `L1016-1058` |
| Board sizing, flip, and F11 focus mode | Keeps the board square and centred, persists grip resizes, swaps player rows and names on flip, and enters/leaves fullscreen focus mode by reparenting the clocks, `draw_button`, `resign_button`, and `draw_notice` out of the side panel. | `_fit_board()`/`_board_fit_size()`/`_resize_board()` `L1062-1079`; `_set_flipped()` `L1082-1103`; `_set_focus()`/`_place_focus_clocks()` `L1106-1172` |
| Side games / Survival mode | Hosts the Side games hub and Survival ladder, saves moves as they happen, talks to a separate Stockfish process at higher Survival levels, and suppresses History saving and clocks for Survival games. | Fields `L66-70`; `_show_side_games()`..`_on_stockfish_stopped()` `L608-704` |
| Course navigation, play-outs, reviews, and pass tests | Routes Continue/Map/Unit/Theory/Solving, runs 3-position review checks, runs course play-outs judged move-by-move by tablebase, and runs the unit pass test (solving positions plus 2 tablebase-only play-outs)—all on the main game board and clock. | Fields `L71-87`; `_continue_course()`..`_edit_course_rating()` `L727-966`; `_finish_ended_playout()` `L1258-1264`; plus 27 guard/reset lines outside `L727-966`: `_playout_active` (`L203, L214, L379, L409, L417, L454, L470, L505, L510, L558-561, L565, L568, L1199, L1214, L1227, L1269, L1281, L1338, L1344`) and `_test_active` (`L210, L291, L711, L1089, L1230`, plus shared `L1338, L1344`) |

### `ui/review.gd` (1,575 lines)

One screen script that mixes game replay, two different Stockfish analysis modes, a live "what if?" variation explorer, and hand-coded responsive layout:

| Area | Plain-language job | Exact locations |
| --- | --- | --- |
| Screen construction and legend/help UI | Builds the accuracy cards, 12-row move-class count table, progress/error widgets, icons, keyboard-accessible `HelpDialog`, `ClassLegend` popup, `Clocks` overlay, `BackHistory` button, and `UnanalysedNotice` / `Analyze` card in code. | `_ready()` `L96-447` (`HelpDialog` `L222-229`, `ClassLegend` `L230-317`, `ClassToggle` `L318-327`, `UnanalysedNotice` + `Analyze` `L393-446`) |
| Hand-coded responsive layout and geometry | Switches between wide and compact (`800×600` or 4:3/narrower) layouts, wraps repertoire-exit rows, grows the unanalysed card, places header/list/nav rules and column heads, hugs the eval bar to the square board, and centres player labels/dots. | `_fit_exit_rows()` `L450-458`; `_fit_notice()` `L461-474`; `_compact()` `L477-478`; `_layout_review()` `L481-546`; `_place_rules()` `L549-567`; `_resize_classes()` `L570-604`; `_hug_eval_bar()` `L1035-1040`; `_update_player_labels()` `L1043-1064` |
| Saved-game analysis (queued and direct) | Checks the JSON cache, prioritizes queued background analysis or spawns a direct Stockfish bridge/analyser, streams positions into classifications/accuracy/eval bar/graph, handles Stop/restore/errors, and reacts to queue signals. | `open_analysis()` `L872-907`; `_process()`/`_check_engine()`/`_engine_stopped()`/`_analysis_error()`/`_stop_analysis()`/`_restore_analysis()`/`_cancel_analysis()` `L910-1000`; `receive_position()`/`receive_positions()`/`_positions_changed()` `L1219-1243`; `_queue_position()`/`_queue_changed()` `L1553-1575` |
| Side-line exploration and live engine lines | Lets the player try a different move anywhere in the game, pauses queued or direct game analysis while preserving its progress/error snapshot, runs a separate `LiveAnalysis` Stockfish process, resolves earlier undecided move classes (Book/Repertoire/Great/Miss), renders the two clickable engine lines (shared with saved-game review), and restores the game on exit. | Fields `L48-63` (16 fields: lists, UI node, engine objects, snapshot/flags); `_create_engine_lines()` `L608-643`; `_pause_for_line()`..`_update_engine_lines()` `L651-869`; `_build_line_rows()`/`_show_line()`/`_scroll_line()`/`_discard_line()`/`_back_to_game()` `L1089-1189` (plus coupling points listed under Optional split 1) |
| Game presentation, navigation, annotations, and export | Presents a finished or History game with opening/repertoire badges, exit rows, and async Rook-endgame tablebase markers; draws mover clocks over the move tree; handles keyboard shortcuts (`Space`, `Esc`, `F`, `Left`/`Right`, `Enter`/`Space` on practice markers); updates summary, icons, board arrows, eval bar, and graph; builds PGN export, Lichess link, and move-time reconstruction. | `_input()` `L1004-1031`; `_on_board_move()` `L1068-1086`; `_step()`/`_show_ply()` `L1166-1216`; `_update_summary()`/`_refresh_classes()`/`_svg()`/`_class_icon()`/`_update_board_annotations()`/`_update_eval_bar()` `L1246-1362`; `present()`/`present_history()`/`_draw_clocks()`/`_badge_text()`/`move_times()`/`lichess_url()` `L1365-1551` |

## Real past regressions from git history

Most cited fixes were **caught while building (same PR)**—that is, introduced and fixed on the same feature branch before merging to `main`. Only **2** structural escapes in `ui/main.gd` (`e266c42`, `e052e51`; plus 2 clock event-order fixes, and 1 latent flaw `3157ff0` that only became user-visible inside PR #42) and **4** regressions in `ui/review.gd` (`ea408a2`, `dfb1385`, `767f39c`, and `CLEAN-014` `6a3cca4`/`cefddfb`) actually **reached `main`**.

### `ui/main.gd` — mode sharing and global-shortcut regressions

1. **Course play-outs colliding with normal game actions — 0 reached `main`:**
   - `cf2d630` (2026-11-08, PR #44, *LEARN-007*) — **caught while building (same PR)** (`e79ea91` added play-outs in PR #44): inside a course play-out, sandbox draw-claim, resign, draw-offer, hotkeys, and `_show_result()` could still fire and save a drill as a normal History game; a flag during a terminal move also lost to mate. Fixed with `_playout_active` guards and `_playout_flagged`.
   - `483eff6` (2026-11-08, PR #44, *LEARN-007*) — **caught while building (same PR)**: returning to the unit left `clock` non-null, so game hotkeys kept acting on a finished drill.
   - `cebb2b3` (2026-11-08, PR #44, *LEARN-008*) — **caught while building (same PR)** (`b6ecccc` added pass tests in PR #44): pass-test play-outs left `clock` (and both clock widgets) non-null on finish or error. *(The `"Back to the unit"` label on `NewGameButton` and its `"New game"` reset in `_start()` were introduced by `cebb2b3` itself, so only the leftover `clock` teardown was a pre-existing bug.)*
   - `92ad3cb` and `0480b34` (2026-11-08, PR #47, *LEARN-011*) — **caught while building (same PR)** (`1b511ad` made the play-out exit button visible in PR #47): leaving a play-out or opening its result card left the shared `NewGameButton` visible and focused, so pressing Enter again could leave the result card or trigger a hidden button.
2. **Focus mode colliding with Settings and overlays — 0 user-visible reached `main` (1 latent flaw in PR #41):**
   - `3157ff0` (2026-11-05, PR #42, *REV-007*) — **latent flaw reached `main` in PR #41 (not user-visible on `main`)**: `45aa272` (merged in PR #41) reparented `draw_notice` directly onto `main` after `settings_screen`, so `_covers_settings()` (merged in PR #29) treated that non-modal notice as a blocking screen. On `main` at PR #41, `_set_focus()` already hid `settings_screen` and `Ctrl+,` required `settings_screen.visible`, so the notice did not silently kill `Ctrl+,` in `main`; it became user-visible only inside PR #42 after `2a13608` kept `settings_screen` visible in focused Review, and `3157ff0` fixed it inside PR #42 before merge.
   - `2a13608` (2026-11-05, PR #42, *REV-007*) — **caught while building (same PR)**: focus mode had hidden `settings_screen` (`0023d1c`, PR #8); once `1ba9575` moved Settings above Review inside PR #42, entering Review from a focused game left Settings unreachable.
   - `0023d1c` (2026-10-24, PR #8, *UI-005*) — **caught while building (same PR)** (with `a12bbfe`, *UI-004*): Settings button overlapped Maia's clock and remained visible in focus mode.
   - `c4bd40f` (2026-10-24, PR #8, *UI-004*) — **caught while building (same PR)**: game-end result hidden in focus mode.
   - `872e635` (2026-10-30, PR #27, *UI-014*) — **caught while building (same PR)** (`477e051` added match score in PR #27): match score visibility drifted across rematch/focus.
   - `411ab35` (2026-10-31, PR #36, *UI-023*) — **caught while building (same PR)** (`8f23607` redesigned the game screen in PR #36): saved draw-notice state leaked across games.
3. **Shortcut gating, post-game exit, startup aborts, and rematch equality — 2 reached `main`:**
   - `e052e51` (2026-11-01, PR #40, *UI-035*) — **reached `main`**: found by Bruno in QA of `v0.0.2` (item 8)—closing the game-over card (X or `Esc`) left no visible way off the game screen (`Offer draw` and `Resign` were disabled after game end, no panel exit buttons existed, and closing in focus mode also left the side panel hidden). Fixed by adding `New game` / `Rematch` to the side panel after game end and leaving focus mode when closing the card.
   - `e266c42` (2026-10-31, PR #29, *UI-020*) — **reached `main`**: adding `clock == null` in `2e9e8fa` (merged in PR #28) to block game hotkeys on Home accidentally disabled `Ctrl+,` on Home and Custom game because both lived in `_unhandled_key_input`.
   - `79814e8` (2026-10-31, PR #28, *UI-017*) — **caught while building (same PR)** (`b2a2bfe` added `analysis_queue.pause()` in PR #28): early returns in `_start()` when Lc0 stopped during net load forgot `analysis_queue.resume()`.
   - `6cf6c50` (2026-10-31, PR #28, *UI-018*) — **caught while building (same PR)** (`c5e6d65` added `player_name` in PR #28): storing `player_name` inside `settings` broke rematch equality; it had to be copied into a separate `named_settings` dict in `_show_result()`.

*(Event-order timing fixes `169364a` in PR #10 and `0e44047` in PR #12 both **reached `main`** before being fixed—ticking the clock before human drops and Maia replies—though both were rooted in event order rather than file size.)*

### `ui/review.gd` — noisy polish mixed with 5 separate clusters

Most of `ui/review.gd`'s fixes are small layout tweaks from `UI-026` and `PR #35` (margins, legend anchoring, wrap widths). That part is **churn, not cross-area breakage**. Separating the distinct clusters and their merge status:

1. **Side-line exploration vs saved-game analysis — 1 reached `main` (usability bug; 0 corrupted saved-game review):**
   - `6a3cca4` and `cefddfb` (2026-11-08, PR #45, *CLEAN-014*) — **reached `main` and `v0.1.0`**: after ~20 try-out moves from ply 0, `_show_line()` selected the current row without scrolling, leaving the latest move and `"Back to game"` off-screen until the user scrolled manually. The bug shipped in `v0.1.0` (commit `85e00b3`, 2026-11-06; tagged 2026-11-07), and the fix merged in PR #45 (`6f40a95`, 2026-12-31): `6a3cca4` added deferred scrolling and `cefddfb` ensured both the selected move and `"Back to game"` stay visible when approaching the line end from below.
   - `9da07f5` (2026-11-05, PR #42, *REV-008*) — **caught while building (same PR)** (side lines were introduced in `c625954` on 2026-11-05, also in PR #42): clicking Stop during a side line hid the live engine's missing-Stockfish error banner and left `_direct_paused = true`, restarting the stopped analysis on exit.
   - `7d96767` (2026-11-05, PR #42, *REV-009*) — **caught while building (same PR)**: a terminal draw marker (`pv: []`) from the saved game leaked into side-line exploration and blocked live analysis of legal continuations after stored draws.
2. **Queue/cache priority (unrelated to side lines; 2026-10-31, 5 days before `c625954`) — 0 reached `main`:**
   - `6f7d6f8` (2026-10-31, PR #28, *HIST-006*) — **caught while building (same PR)** (`b2a2bfe` added the analysis queue in PR #28): opening a queued game with a cache needed to promote its analysis priority in `open_analysis()`.
   - `41517a5` (2026-10-31, PR #28, *HIST-006*) — **caught while building (same PR)**: post-game reviews with a current cache needed to reuse that cache instead of re-entering the queue.
3. **Dynamic layout reacting to late errors, resizes, and partial analysis — 1 reached `main`:**
   - `ea408a2` (2026-12-31, PR #45) — **reached `main`**: after `40c6677` (PR #35) listened only to `visibility_changed` and not `minimum_size_changed`, a late `AnalysisError` measured ~1 px wide on the first pass, reserving >2,000 px vertically and crushing the move list to 14 px.
   - `0f2a650` (2026-11-01, PR #40, *UI-033*) — **caught while building (same PR)**: `bb28105` in PR #40 introduced window scaling (`window/stretch/mode="canvas_items"`, `window/stretch/aspect="expand"` in `project.godot`, so an `800×600` window expands to `1280×960` virtual pixels), which broke the `size.x <= 800` checks duplicated in 4 places since PR #35 (`492fa63`); `main` had no stretch mode before PR #40. Fixed inside PR #40 by consolidating the checks into `_compact()`.
   - `40c6677` (2026-10-31, PR #35) — **caught while building (same PR)** (`c9122a5` built the side card in PR #35): an analysis error shown after layout settled wasn't re-laid out across the side column.
   - `2684b94` (2026-10-31, PR #35, *UI-026*) — **caught while building (same PR)** (`492fa63` built compact class collapsing in PR #35): `ClassToggle` and `_resize_classes()` showed `Summary` before analysis finished, bypassing `_update_summary()`.
4. **Global shortcuts vs overlays and embedded links — 1 reached `main`:**
   - `dfb1385` (2026-11-08, PR #47, *UI-039*) — **reached `main`**: the Rook-endgames marker added in PR #44 (`28228f0`) was not keyboard-selectable and could not be activated without clashing with Review's rematch shortcut.
   - `da1a076` (2026-11-05, PR #42, *REV-007*) — **caught while building (same PR)** (`1ba9575` moved Settings above Review in PR #42): Review's `_input()` handled shortcuts even while Settings was open above it.
   - `decc073` (2026-10-30, PR #28, *REV-005*) — **caught while building (same PR)** (classified review landed in PR #28): `F` wasn't handled in Review, so it hit the wrong board or left the eval bar unflipped.
5. **Async callbacks, animation, and cache validation — 1 reached `main`:**
   - `767f39c` (2026-11-06, PR #43, *REV-010*) — **reached `main`**: four drifted cache-check blocks had accumulated across PRs `#28`, `#35`, and `#42` (plus History and Profile) before being unified into `Analyser.read_analysis()`.
   - `5d394b5` (2026-11-08, PR #44, *REV-011*) — **caught while building (same PR)** (`28228f0` added `OwnGameScan` in PR #44): the async callback captured a `TreeItem` `root` variable freed when another game was presented (fixed by calling `_moves.get_root()`).
   - `4f4aadc` (2026-11-05, PR #42, *REV-007*) — **caught while building (same PR)** (`c625954` added side lines in PR #42): `_show_ply()` and `_show_line()` reassigned `_board_view.game` even when the move had just been played on the board, cancelling its slide animation.

## Collision check: open PRs and `origin/coach`

- **Open PRs:** none (`gh pr list --state open` returned empty).
- **`origin/coach` (`9ad6d72`):** docs-only on the remote branch today (no `.gd` changes yet), though local worktrees exist for `COACH-001`, `COACH-002`, and `COACH-008`.
- All **28 tickets** under `origin/coach:.scratch/coach/issues/` (`124-COACH-001` through `151-COACH-028`) were checked:

| Ticket | Touches `ui/main.gd`? | Touches `ui/review.gd`? | What it changes |
| --- | --- | --- | --- |
| `COACH-005` | **Yes** (Primary) | No | Creates the coach node, starts the local server, reports when a Maia game is running, stops it with the app. |
| `COACH-011` | **Yes** (Primary) | No | Adds the lesson screen to `ui/main.gd`. |
| `COACH-013` | **Yes** (Primary) | No | Adds `ui/today.gd`/`.tscn` and one entry to it from Home/`ui/main.gd`. |
| `COACH-024` | **Maybe** (Primary) | No | Touches `ui/main.gd` only if `ui/today.gd` needs a new signal. |
| `COACH-025` | **Yes** (Primary) | **Indirect** (not Primary; body names `review.unit_requested`, primary tests include `tests/test_review.gd`) | Opens on Today and takes the course off the screen: removes Home's Continue/Course rows, rating dialog, Profile rating sentence, and Review's Rook-endgames marker/tablebase scan (which `ui/main.gd:260-264, 315-320` wires; `ui/review.gd:1449` skips the scan when those fields stay null). Leaves course code and `course.json` intact. |
| `COACH-026` | **Yes** (Primary) | No | Adds the record page screen to `ui/main.gd`. |

*(Total touching `ui/main.gd`: **5, possibly 6** coach tickets—`COACH-005`, `011`, `013`, `025`, `026`, and `024` only if a new signal is needed.)*

Nearby files touched by coach tickets: `ui/board_view.gd` (`COACH-008`), `engine/analyser.gd` (`COACH-007`, `COACH-017`), `core/classification.gd` (`COACH-007`), `core/tunables.gd` (`COACH-017`), and possibly `core/pgn.gd` (`COACH-016`). The remaining tickets (`001–004`, `006`, `009–010`, `012`, `014–015`, `018–023`, `027–028`) do not list `ui/main.gd` or `ui/review.gd`.

**Takeaway:** Any structural split of `ui/main.gd` now risks conflicts with **5, possibly 6** coach tickets—especially course extraction, which `COACH-025` sidelines. Splits inside `ui/review.gd` (outside the Rook-endgames marker) stay clear of `origin/coach`, though they are still not urgent today.

## Options if splitting later (at most 3 PRs, none recommended now)

Per `docs/tonight.md`, *"Leave them alone" is a valid answer.* Below are the only three splits worth keeping on file if future changes justify them.

### 1. [Optional — deferred] Extract side-line exploration and live analysis from `ui/review.gd`

- **Scope (~360 lines, plus extensive cross-method coupling):**
  - The 16 fields at `ui/review.gd:48-63` — **not** "16 shared flags": 5 variation-state values/lists (`_line_active`, `_line_moves`, `_line_index`, `_line_classes`, `_line_rows`), 1 shared UI container (`_engine_lines`), 4 live-engine objects/state (`_live_analysis`, `_live_bridge`, `_live_position`, `_live_failed`), and 6 analysis-pause/exit snapshot values (`_game_error`, `_game_error_visible`, `_line_progress_visible`, `_line_progress_value`, `_direct_paused`, `_leaving_for_game`).
  - Core side-line block: `_create_engine_lines()` (`L608-643`), `_pause_for_line()`..`_finish_line_analysis()` (`L651-787`), `_build_line_rows()`..`_scroll_line()` (`L1089-1163`), and `_discard_line()` (`L1173-1184`).
  - **Real coupling points across the rest of `ui/review.gd`:**
    - `_ready()` (`L326` calls `_update_engine_lines()`; `L332` calls `_discard_line()`; `L359-366` routes `back`/`index`/main-line clicks with `if _line_active:`; `L369-370` connects `button_clicked` to `_back_to_game`)
    - `_resize_classes()` (`L572`: `collapsed := compact or _line_active`; `L603`: calls `_update_engine_lines()`)
    - `_request_rematch()` (`L647`: sets `_leaving_for_game = true`)
    - `_play_engine_line()` (`L790-798`) and `_shown_engine_position()` (`L801-804`)
    - `_update_engine_lines()` (`L807-869`: renders **both** saved-game and side-line engine lines into `_engine_lines`)
    - `_stop_analysis()` (`L951`: clears `_direct_paused = false`)
    - `_restore_analysis()` (`L963`: `if not (_line_active and _live_failed):` preserves live error)
    - `_input()` (`L1018-1020`: `Esc` exits a side line before returning to History)
    - `_on_board_move()` (`L1068-1086`: **starts every side line**, routes main-line moves to `_show_ply()`, updates `_line_*`, and calls `_pause_for_line()`, `_resize_classes()`, `_build_line_rows()`, and `_show_line()`)
    - `_step()` (`L1167`: routes left/right stepping to `_show_line()`)
    - `_show_ply()` (`L1193`: `_discard_line()`; `L1216`: `_update_engine_lines()`)
    - `_positions_changed()` (`L1239`: `_refresh_line_classes()`; `L1243`: `_update_engine_lines()`)
    - `_update_board_annotations()` (`L1317-1326`: draws side-line icon/arrow and live `best_move_arrow`)
    - `_update_eval_bar()` (`L1349`: calls `_shown_engine_position()`)
    - `present()` (`L1370-1371`: calls `_discard_line()` and resets `_leaving_for_game = false`)
    - `_queue_position()` (`L1554`: suppresses queued updates while `_line_active`)
    - `_queue_changed()` (`L1566-1568`: keeps progress bar frozen at `_line_progress_visible` / `_line_progress_value` while `_line_active`)
- **Boundary problem (where `_on_board_move` and engine-line drawing would live):**
  - `_on_board_move()` must stay connected to `_board_view.move_played` on `Review` because it first checks whether the move matches the saved game (`_game_moves[_ply]`) and advances via `_show_ply()`; only non-matching moves start or extend a side line. So `Review` would keep the entry point and still orchestrate pause, resize, and return-to-game transitions.
  - `_update_engine_lines()` (`L807-869`, with `_create_engine_lines()` and `_play_engine_line()`) draws **both** saved-game lines and side-line lines in the same `EngineLines` container. Putting it inside a side-line module makes saved-game review depend on the side-line module just to display stored Stockfish lines; keeping it on `Review` leaves the side-line module unable to own its own display. A truly clean boundary would need a third shared engine-lines widget.
- **Why downgraded from "do now" to optional/deferred:** Only **one** side-line usability bug (`6a3cca4` and `cefddfb`, `CLEAN-014`: missing auto-scroll after ~20 try-out moves, shipped in `v0.1.0` and fixed in PR #45) escaped to `main`, and **no known side-line bug that reached `main` corrupted saved-game review** (both `9da07f5` and `7d96767` were caught inside PR #42). Meanwhile, the coupling across 16+ functions—plus `tests/test_review.gd` directly reading private members (`_line_active`, `_line_index`, `_line_moves`, `_line_rows`, `_live_analysis`, `_refresh_line_classes`, `_show_line`, `_shown_engine_position`)—means a split now carries real churn and regression risk for a scrolling bug that splitting files would not have prevented. Revisit only if side-line changes start breaking saved-game review on `main`.
- **What could break:** Exiting a side line via `Esc`, `Back to game` row/button, game-move click, graph click, `First`/`Last`, or rematch; piece slide animation (`already_played`); `StopAnalysis` during a line; keeping live-engine errors separate from saved-game errors; flipping and annotations during a line.
- **`origin/coach` collision risk:** **Low.** No coach ticket edits `ui/review.gd`; only `COACH-025` touches `tests/test_review.gd` around the Rook-endgames marker.
- **Existing tests that catch regressions:**
  - `tests/test_review.gd::test_playing_a_different_move_starts_a_side_line_under_the_branch`
  - `tests/test_review.gd::test_side_line_navigation_replacement_and_game_invariants`
  - `tests/test_review.gd::test_side_line_navigation_keeps_current_and_exit_rows_visible`
  - `tests/test_review.gd::test_side_line_exit_paths_and_live_settings`
  - `tests/test_review.gd::test_played_review_moves_keep_their_animation_until_finished`
  - `tests/test_review.gd::test_review_board_accepts_viewport_drag_and_click_click`
  - `tests/test_review.gd::test_engine_lines_show_stored_white_scores_san_depth_and_compact_toggle`
  - `tests/test_review.gd::test_live_engine_updates_only_shown_position_pauses_queue_and_restores_errors`
  - `tests/test_review.gd::test_engine_line_click_plays_matching_game_prefix_and_replaces_side_continuation`
  - `tests/test_review.gd::test_terminal_engine_lines_have_one_message_and_never_search`
  - `tests/test_review.gd::test_side_line_freezes_queued_game_progress_stop_works_and_rematch_keeps_pause`
  - `tests/test_review.gd::test_stopping_direct_game_analysis_in_a_line_does_not_restart_it_on_exit`
  - `tests/test_review.gd::test_engine_pv_and_chip_accept_real_viewport_clicks_in_compact_layout`
  - `tests/test_review.gd::test_missing_live_engine_error_survives_stopping_the_queued_game`
  - `tests/test_review.gd::test_exploration_after_stored_draw_searches_branch_without_changing_game_result`
  - `tests/test_review.gd::test_side_class_matches_stored_game_class_and_stays_frozen`
  - `tests/test_review.gd::test_unanalysed_side_line_settles_history_for_miss_and_prunes_replacements`
  - `tests/test_review.gd::test_terminal_side_move_settles_its_before_position_without_searching_mate`
  - `tests/test_review.gd::test_fast_side_line_waits_for_required_positions_and_classes_arrive_in_order`
  - `tests/test_review.gd::test_side_line_preserves_book_and_repertoire_context_from_game_prefix`
  - `tests/test_review.gd::test_settings_over_review_controls_arrow_and_owns_keyboard`

### 2. [Optional — lowest risk] Extract Review layout geometry and class-legend popup from `ui/review.gd`

- **Scope (~275–330 lines):** `ClassLegend` popup construction (`L230-317`), layout/sizing methods (`_fit_exit_rows`..`_resize_classes` `L450-604`, `_hug_eval_bar` `L1035-1040`, `_update_player_labels` `L1043-1064`), and optionally the `UnanalysedNotice` / `Analyze` card setup (`L393-446`).
- **Benefit:** Lower coupling than Split 1; moves visual positioning and popup building away from Stockfish logic and move navigation, so future visual tweaks stop churning the same file as analysis code. **Caveat:** this is moderate hygiene—it does *not* by itself prevent Godot timing bugs like `ea408a2`, which still require tests at `800×600` and `1280×800`.
- **What could break:** `800×600` compact layout vs `1280×800` layout, `AnalysisError` wrapping/sizing, `FooterSpace` drift on Stop, eval bar alignment, legend anchoring and keyboard dismiss, long repertoire-exit row wrapping, player dot/label placement on flip, and `ClassToggle` hiding/showing `Summary` when unanalysed. (`tests/test_review.gd` calls `review._resize_classes()` directly.)
- **`origin/coach` collision risk:** **Low.** No coach ticket touches Review's layout or legend.
- **Existing tests that catch regressions:**
  - `tests/test_review.gd::test_review_fits_an_800_by_600_window`
  - `tests/test_review.gd::test_eval_bar_hugs_the_board_at_both_sizes`
  - `tests/test_review.gd::test_review_help_popups_fit_minimum_window`
  - `tests/test_review.gd::test_move_classes_help_opens_ordered_legend`
  - `tests/test_review.gd::test_move_classes_collapse_in_small_review`
  - `tests/test_review.gd::test_review_player_labels_follow_board_orientation`
  - `tests/test_review.gd::test_review_header_and_actions_are_in_the_side_card`
  - `tests/test_review.gd::test_compact_analysis_progress_does_not_cover_game_result`
  - `tests/test_review.gd::test_compact_review_keeps_unanalysed_card_and_exit_readable`
  - `tests/test_review.gd::test_compact_analysis_progress_keeps_title_and_count_apart`
  - `tests/test_review.gd::test_late_analysis_error_is_laid_out_in_the_card`
  - `tests/test_review.gd::test_long_review_keeps_selected_move_visible`
  - `tests/test_review.gd::test_cached_history_keeps_final_move_visible_after_layout`
  - `tests/test_review.gd::test_move_class_legend_is_anchored_and_contained`
  - `tests/test_review.gd::test_legend_opens_and_dismisses_with_keyboard_without_review_shortcuts`
  - `tests/test_review.gd::test_legend_keyboard_does_not_activate_review_shortcuts`
  - `tests/test_review.gd::test_review_keeps_history_error_clear_of_analysis_progress`
  - `tests/test_history_screen.gd::test_review_stop_cancels_owned_analyser_and_engine`

### 3. [Wait until after `coach` / `COACH-025`] Extract course play-outs and pass-test orchestration from `ui/main.gd`

- **Scope (~265 lines + 27 guard/reset lines outside `L727-966`):** fields `L71-87`, `_continue_course()`..`_edit_course_rating()` (`L727-966`), `_finish_ended_playout()` (`L1258-1264`), plus:
  - **22 `_playout_active` lines:** `L203, L214, L379, L409, L417, L454, L470, L505, L510, L558, L559, L560, L561, L565, L568, L1199, L1214, L1227, L1269, L1281, L1338, L1344`
  - **5 additional `_test_active` lines outside `L727-966` (plus shared `L1338, L1344`):** branches at `L210, L291, L1089, L1230` and the `_test_active = false` reset in `_show_home()` (`L711`).
- **Benefit:** Gives course drills their own lifecycle instead of piggybacking on normal game handlers via `_playout_active` / `_test_active` checks—targeting the cluster behind `cf2d630`, `483eff6`, `cebb2b3`, `92ad3cb`, and `0480b34` (though note all 5 were caught before merging to `main`).
- **Why wait:** `COACH-025` removes all on-screen course paths (leaving course code dormant), and other coach tickets (`005`, `011`, `013`, `026`, and possibly `024`) also edit `ui/main.gd`. Only do this split after `coach` lands **and** only if the course stays actively maintained.
- **What could break:** Entering/exiting play-outs, pass-test transitions from solving to the 2 tablebase play-outs, leaving via `Back to the unit`, flags during terminal moves, suppressing History saving and sandbox buttons/hotkeys, and `tests/test_course_screens.gd` reaching directly into private fields (`_continue_course`, `_on_flagged`, `_playout_active`, `_show_course_map`, `_show_course_part`, `_show_unit`, `_start_test_playout`, `_test_active`, `_test_playouts`, `_test_results`, `_test_unit`).
- **`origin/coach` collision risk:** **High** if done before `COACH-025` (direct collision with `COACH-025`, likely conflicts with `005`, `011`, `013`, `026`, and possibly `024`); **low** afterward.
- **Existing tests that catch regressions:**
  - `tests/test_course_screens.gd::test_review_check_grades_three_positions_once_and_keeps_mastery`
  - `tests/test_course_screens.gd::test_pass_test_runs_positions_and_playouts_and_lists_misses`
  - `tests/test_course_screens.gd::test_test_playout_uses_tablebase_best_move_without_maia`
  - `tests/test_course_screens.gd::test_course_navigation_unit_progress_and_clock`
  - `tests/test_course_screens.gd::test_playout_starts_from_unit_and_failing_move_ends_before_maia_without_history`
  - `tests/test_course_screens.gd::test_playout_promotion_records_pass_and_next_opens_next_position`
  - `tests/test_course_screens.gd::test_hold_playout_that_ends_drawn_is_held`
  - `tests/test_course_screens.gd::test_convert_playout_that_ends_drawn_still_fails`
  - `tests/test_course_screens.gd::test_hold_playout_drawn_by_the_opponents_move_is_held`
  - `tests/test_course_screens.gd::test_pass_test_hold_that_ends_drawn_masters_the_unit`
  - `tests/test_course_screens.gd::test_playout_flag_fails_without_history_and_retry_returns_to_start`
  - `tests/test_course_screens.gd::test_playout_shows_engine_start_error_and_can_return_to_unit`
  - `tests/test_course_screens.gd::test_playout_waits_for_probe_before_maia`
  - `tests/test_course_screens.gd::test_playout_disables_sandbox_actions_and_hotkeys_do_not_save_a_game`
  - `tests/test_course_screens.gd::test_playout_flag_during_terminal_move_takes_precedence_over_mate`
  - `tests/test_course_screens.gd::test_leaving_playout_ignores_pending_replies_and_records_nothing`
  - `tests/test_course_screens.gd::test_pass_test_playout_back_still_returns_to_the_unit`
  - `tests/test_home.gd::test_continue_starts_course_and_opens_the_next_part`
  - `tests/test_home.gd::test_continue_shows_and_opens_the_due_review_position`
  - `tests/test_home.gd::test_continue_opens_each_course_target_and_done_opens_custom`

**What we are *not* proposing to split:** F11 focus mode (`ui/main.gd:1106-1172`, ~67 lines) and Survival (`ui/main.gd:608-704`, ~97 lines). Focus mode is small and tightly coupled to `main.tscn`'s node tree (its main historical trap—`draw_notice` reparenting breaking `_covers_settings()`—is already covered by `tests/test_review.gd::test_settings_open_in_review_while_focused_draw_notice_is_visible`). Survival is still a first playable version with minimal test coverage; add tests before considering moving it.

*(Note for any future `ui/review.gd` split: `tests/test_freezes.gd::test_cached_review_classifies_once` subclasses `ui/review.gd` and overrides `_refresh_classes()`, so keep `_refresh_classes()` on `Review`.)*

## Untested behaviour today

Add tests for the relevant items **before** starting any optional split that touches them.

### `ui/review.gd`

- **Queued game's file disappearing or being removed from the queue by another caller during a side line** (`ui/review.gd:1562-1564`, `core/analysis_queue.gd:64-66, 119-133`): because `ui/review.gd:659` calls `analysis_queue.pause()`—which cancels running analysis and blocks `_start_next()` (`core/analysis_queue.gd:107-110, 154-155`)—a queued game cannot finish via Stockfish analysis during `_line_active`. The branch at `L1562-1564` can only run when the game is removed (for example, file deleted on disk and pruned by `AnalysisQueue._process()`, or removed via Stop—the Stop case is already exercised by `test_side_line_freezes_queued_game_progress_stop_works_and_rematch_keeps_pause`).
- **Queue error banner shown in Review** (`ui/review.gd:1574-1575`): no test sets a non-empty `analysis_queue.error` while Review is open and checks `AnalysisError`.
- **Direct analyser bridge stopping mid-run** (`ui/review.gd:938-940`, `_engine_stopped()`): `test_live_engine_updates_only_shown_position_pauses_queue_and_restores_errors` emits `stopped` on the *live* bridge, not `_analysis_bridge`.
- **Pressing the `BackHistory` action button** (`ui/review.gd:384-391`): `test_history_screen.gd::test_open_review_from_history_and_return_with_escape` asserts `BackHistory.visible` and returns via `Esc`, never pressing the button.
- **`draw_at_end = true` passed through `present_history()`** (`ui/review.gd:1471-1500`): all 3 existing `present_history()` calls in `tests/test_review.gd` (`L20`, `L862`, `L1355`) pass `false`.
- **Clicking the `Back to game` button icon (column 2)** (`ui/review.gd:369-370`, `button_clicked`): tests select the `Back to game` text cell via `item_selected`, not the icon button signal.

### `ui/main.gd`

- **Course persistence-failure messages** (`ui/main.gd:809, 816, 875, 957`): no test triggers a failed write for a review check (`"Could not save your review check. Try Commit again."`), pass-test attempt (`"Could not save your attempt. Please try again."`), or play-out pass (`"Could not save your pass. Please retry."`).
- **Survival win, draw, Stockfish moves, and Stockfish crash** (`ui/main.gd:658-704`): `tests/test_survival.gd::test_home_opens_the_hub_and_a_run_plays_on_the_game_screen` only covers starting, playing `e2e4`, leaving, resuming, and resigning a loss.
- **`unsaved-<usec>.pgn` analysis cache path when `history.save()` fails** (`ui/main.gd:1312-1314`): `tests/test_history.gd` verifies the visible `History:` error message, not the fallback `review_analysis_path`.
- **Missing Maia weights banner** (`ui/main.gd:329-331`): no test checks the `"The Maia nets are missing..."` message when Lc0 starts cleanly but weights are absent.
- **`_apply()` wiring for `analysis_threads`, `auto_claim`, `volume`, and `sound_theme` in `Main`** (`ui/main.gd:1016-1058`): `tests/test_settings.gd` verifies storing/loading those preferences, but no test checks that changing them live updates `main.analysis_queue.maximum`, `main.board_view.game.auto_claim`, the audio bus, or `sound_player`.

*(Separate code note—not a "no test" gap: editing the course rating from the map and returning **is** already tested in `tests/test_course_screens.gd:344-347`. However, `_edit_course_rating()` at `ui/main.gd:966` connects a new lambda to `profile.back_requested` on every call without disconnecting, and the test only presses Edit once, so repeated signal connection itself is not asserted.)*

## Method and what was not checked

- Study only: no runtime code, scenes, tests, or `docs/tonight.md` were edited.
- Read `ui/main.gd` (1,385 lines), `ui/review.gd` (1,575 lines), `core/analysis_queue.gd` (272 lines), `docs/tonight.md`, relevant diffs and commit ancestry on `origin/main` (`6f40a95`), all 28 coach tickets on `origin/coach` (`9ad6d72`), `gh pr list --state open`, and the cited sections of `tests/test_review.gd`, `tests/test_course_screens.gd`, and `tests/test_history_screen.gd` (plus function-name listings for `tests/test_freezes.gd`, `tests/test_home.gd`, and `tests/test_survival.gd`).
- Hashes, dates, PR merge attributions, line counts, and test function names were verified via `git show`, `git merge-base --is-ancestor`, `Select-String`, and direct file reads.
- "Untested behaviour today" was checked via text search and manual reading of the cited tests and diffs—**not** runtime line coverage.
- Not run: the Godot test gate (`godot --headless -s tests/run.gd`) was not run because no code changed. Local worktrees under `t3/coach-*` were noticed in `git branch -a` but not inspected; only `origin/coach` (`9ad6d72`) and `origin/main` (`6f40a95`) were inspected.
- Not checked individually: `ui/main.tscn`, `ui/review.tscn`, and tests outside the Main/Review/Course/History/Home/Survival/Freezes files listed above.
