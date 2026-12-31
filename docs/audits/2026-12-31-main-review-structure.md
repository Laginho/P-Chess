# Structure study: `ui/main.gd` and `ui/review.gd`

Verdict: **Leave `ui/main.gd` alone for now; split `ui/review.gd` selectively.**

Reviewed at `origin/main` (`6f40a95`), `origin/coach` (`9ad6d72`), with **0 open PRs** (`gh pr list --state open`).

## Summary

- **Do not split `ui/main.gd` right now.** It *does* have real cross-area bugs—mostly from running course play-outs and pass tests inside the same controller as normal Maia games—but **6 of the 28 coach tickets** on `origin/coach` (`COACH-005`, `COACH-011`, `COACH-013`, `COACH-024`, `COACH-025`, `COACH-026`) edit `ui/main.gd`, and `COACH-025` takes the course off the screen entirely. Splitting it now would fight active work and reorganize code that is about to be disconnected.
- **`ui/review.gd` is safe to split now** because **0 coach tickets** list it as a primary file. Only `COACH-025` mentions Review's Rook-endgames marker (`review.unit_requested`) and `tests/test_review.gd`.
- Most of `ui/review.gd`'s high commit count is iterative layout and visual polish (`UI-026` alone is 36 commits), **not** cross-area failures. Even so, it does have real tangling between saved-game analysis and live side-line exploration, plus fragile layout/error wiring.
- **Recommended plan (at most 3 PRs, each independent):**
  1. **Do now (recommended):** extract side-line exploration and live analysis from `ui/review.gd`.
  2. **Do now (optional):** extract layout geometry and the move-class legend popup from `ui/review.gd`.
  3. **Wait until after `coach` / `COACH-025` (only if the course is revived):** extract course play-outs and pass-test orchestration from `ui/main.gd`.
- **Add the missing tests listed in "Untested behaviour today" before touching each split's area.**

## Size and churn

Measured across all **60 runtime GDScript files** under `core/`, `bot/`, `engine/`, and `ui/` (**12,572 raw lines**):

| File | Raw lines | Non-blank lines | Share of game code | Total commits | Non-merge commits | First-parent commits |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `ui/review.gd` | 1,575 | 1,458 | 12.5% | 97 | 94 | 12 |
| `ui/main.gd` | 1,385 | 1,258 | 11.0% | 103 | 97 | 25 |
| Combined | 2,960 | 2,716 | 23.5% | — | 10 touching both | — |

For comparison, the next largest or most-changed runtime files are `ui/history_screen.gd` (819 lines, 30 commits / 28 non-merge), `ui/board_view.gd` (600 lines, 30 commits), `core/course.gd` (458 lines, 19 commits), `core/history.gd` (334 lines, 25 commits), `ui/home.gd` (294 lines, 27 commits), and `engine/analyser.gd` (288 lines, 14 commits).

Why the commit counts look so high: almost all work happened on feature branches before merging (`first-parent` is only 25 for `ui/main.gd` and 12 for `ui/review.gd`). On `ui/review.gd`, **45 non-merge commits** came from layout/visual passes (`UI-026`, `PR #35`, `UI-033`, `CLEAN-014`, `b5e4205`, `4f8a307`); **14 commits** came from `REV-007` through `REV-011`. On `ui/main.gd`, **19 non-merge commits** came from `LEARN-*`.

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
| Course navigation, play-outs, reviews, and pass tests | Routes Continue/Map/Unit/Theory/Solving, runs 3-position review checks, runs course play-outs judged move-by-move by tablebase, and runs the unit pass test (solving positions plus 2 tablebase-only play-outs)—all on the main game board and clock. | Fields `L71-87`; `_continue_course()`..`_edit_course_rating()` `L727-966`; `_finish_ended_playout()` `L1258-1264`; plus `_playout_active` guards in `L203, L214, L379, L409, L417, L454, L470, L505, L510, L561, L568, L1214, L1269, L1281` |

### `ui/review.gd` (1,575 lines)

One screen script that mixes game replay, two different Stockfish analysis modes, a live "what if?" variation explorer, and hand-coded responsive layout:

| Area | Plain-language job | Exact locations |
| --- | --- | --- |
| Screen construction and legend/help UI | Builds the accuracy cards, 12-row move-class count table, progress/error widgets, icons, keyboard-accessible `HelpDialog`, `ClassLegend` popup, `Clocks` overlay, `BackHistory` button, and `UnanalysedNotice` / `Analyze` card in code. | `_ready()` `L96-447` (`HelpDialog` `L222-229`, `ClassLegend` `L230-317`, `ClassToggle` `L318-327`, `UnanalysedNotice` + `Analyze` `L393-446`) |
| Hand-coded responsive layout and geometry | Switches between wide and compact (`800×600` or 4:3/narrower) layouts, wraps repertoire-exit rows, grows the unanalysed card, places header/list/nav rules and column heads, hugs the eval bar to the square board, and centres player labels/dots. | `_fit_exit_rows()` `L450-458`; `_fit_notice()` `L461-474`; `_compact()` `L477-478`; `_layout_review()` `L481-546`; `_place_rules()` `L549-567`; `_resize_classes()` `L570-604`; `_hug_eval_bar()` `L1035-1040`; `_update_player_labels()` `L1043-1064` |
| Saved-game analysis (queued and direct) | Checks the JSON cache, prioritizes queued background analysis or spawns a direct Stockfish bridge/analyser, streams positions into classifications/accuracy/eval bar/graph, handles Stop/restore/errors, and reacts to queue signals. | `open_analysis()` `L872-907`; `_process()`/`_check_engine()`/`_engine_stopped()`/`_analysis_error()`/`_stop_analysis()`/`_restore_analysis()`/`_cancel_analysis()` `L910-1000`; `receive_position()`/`receive_positions()`/`_positions_changed()` `L1219-1243`; `_queue_position()`/`_queue_changed()` `L1553-1575` |
| Side-line exploration and live engine lines | Lets the player try a different move anywhere in the game, pauses queued or direct game analysis while preserving its progress/error snapshot, runs a separate `LiveAnalysis` Stockfish process, resolves earlier undecided move classes (Book/Repertoire/Great/Miss), renders the two clickable engine lines, and restores the game on exit. | Fields `L48-63`; `_create_engine_lines()` `L608-643`; `_pause_for_line()`..`_update_engine_lines()` `L651-869`; `_build_line_rows()`/`_show_line()`/`_scroll_line()`/`_discard_line()`/`_back_to_game()` `L1089-1189` |
| Game presentation, navigation, annotations, and export | Presents a finished or History game with opening/repertoire badges, exit rows, and async Rook-endgame tablebase markers; draws mover clocks over the move tree; handles keyboard shortcuts (`Space`, `Esc`, `F`, `Left`/`Right`, `Enter`/`Space` on practice markers); updates summary, icons, board arrows, eval bar, and graph; builds PGN export, Lichess link, and move-time reconstruction. | `_input()` `L1004-1031`; `_on_board_move()` `L1068-1086`; `_step()`/`_show_ply()` `L1166-1216`; `_update_summary()`/`_refresh_classes()`/`_svg()`/`_class_icon()`/`_update_board_annotations()`/`_update_eval_bar()` `L1246-1362`; `present()`/`present_history()`/`_draw_clocks()`/`_badge_text()`/`move_times()`/`lichess_url()` `L1365-1551` |

## Real past regressions from git history

Honest answer: **both files have genuine cross-area regressions, not just big-file noise**—though in `ui/review.gd` a large share of the commit history *is* routine layout tuning, whereas in `ui/main.gd` the regressions hit real gameplay isolation and shortcuts repeatedly.

### `ui/main.gd` — mode sharing and global-shortcut regressions

1. **Course play-outs colliding with normal game actions (`cf2d630`, `483eff6`, `cebb2b3`, `92ad3cb`, `0480b34`):**
   - `cf2d630` (*fix: isolate course games and explain results (LEARN-007)*): inside a course play-out, sandbox draw-claim, resign, draw-offer, hotkeys, and `_show_result()` could still fire and save a drill as a normal History game; a flag during a terminal move also lost to mate. Fixed by adding `_playout_active` guards in six handlers plus `_playout_flagged`.
   - `483eff6` (*fix: end course game context on return to unit (LEARN-007)*): returning to the unit left `clock` non-null, so game hotkeys kept acting on a finished drill.
   - `cebb2b3` (*fix: isolate and display pass test results (LEARN-008)*): pass-test play-outs reused `NewGameButton` and `clock` without resetting `NewGameButton.text` to `"New game"` or clearing `clock = null` on finish/error.
   - `92ad3cb` and `0480b34` (*LEARN-011*): leaving a play-out or opening its result card left the shared `NewGameButton` visible and focused, so pressing Enter again could leave the result card or trigger a hidden button.
2. **Focus mode colliding with Settings and overlays (`0023d1c`, `c4bd40f`, `872e635`, `411ab35`, `2a13608`, `3157ff0`):**
   - `3157ff0` (*fix: allow review settings during draw notice (REV-007)*): after `45aa272` changed F11 focus mode to reparent `draw_notice` directly onto `main` after `settings_screen`, `_covers_settings()` (`get_children().slice(settings_screen.get_index() + 1)`) mistook that non-modal notice for a blocking screen and silently killed `Ctrl+,` in Review.
   - `2a13608` (*fix: restore settings access in focused review (REV-007)*): focus mode had hidden `settings_screen` (`0023d1c`), so after `1ba9575` moved Settings above Review, entering Review from a focused game left Settings unreachable.
   - `c4bd40f` (game-end result hidden in focus mode), `872e635` (match score visibility drifting across rematch/focus), and `411ab35` (saved draw-notice state leaking across games) show the same pattern: every new game-panel feature had to remember focus mode's private rules.
3. **Shortcut gating, startup aborts, and rematch equality (`e266c42`, `79814e8`, `6cf6c50`):**
   - `e266c42` (*fix(UI-020): Ctrl+, opens Settings on Home...*): adding `clock == null` in `2e9e8fa` to block game hotkeys on Home accidentally disabled `Ctrl+,` on Home and Custom game because both lived in `_unhandled_key_input`.
   - `79814e8` (*fix: resume analysis when startup loses Maia (UI-017)*): early returns in `_start()` when Lc0 stopped during net load forgot `analysis_queue.resume()`, leaving background analysis paused.
   - `6cf6c50` (*fix: keep player identity separate from rematch choices (UI-018)*): storing `player_name` inside `settings` interfered with rematch matching; player name had to be copied into a separate `named_settings` dict in `_show_result()`.

(Timing fixes like `169364a` and `0e44047`—ticking the clock before human drops and Maia replies—were genuine bugs too, though rooted in event order rather than file size.)

### `ui/review.gd` — noisy polish mixed with 4 real cross-area clusters

Most of `ui/review.gd`'s fixes are small layout tweaks from `UI-026` and `PR #35` (margins, legend anchoring, wrap widths). That part is **churn, not cross-area breakage**. The real cross-area regressions are:

1. **Saved-game analysis vs live side-line exploration (`9da07f5`, `7d96767`, `6f7d6f8`, `41517a5`):**
   - `9da07f5` (*fix: keep stopped game analysis and live errors independent (REV-008)*): clicking Stop during a side line hid the live engine's missing-Stockfish error banner and left `_direct_paused = true`, so returning to the main line restarted the analysis the player had just stopped.
   - `7d96767` (*fix: analyse legal continuations after stored draws (REV-009)*): a terminal draw marker (`pv: []`) from the saved game leaked into side-line exploration and prevented live analysis of legal moves played past the stored draw.
   - `6f7d6f8` and `41517a5` (*HIST-006*): opening a queued game with a cache vs a post-game review with a cache needed different priority rules split between `present_history()` and `open_analysis()`.
2. **Dynamic layout reacting to late errors, resizes, and partial analysis (`ea408a2`, `40c6677`, `2684b94`, `0f2a650`):**
   - `ea408a2` (*fix: keep the move list usable when Stockfish is missing (PR #45)*): when `AnalysisError` appeared after layout settled, Godot measured it ~1 px wide on the first pass, reserving >2,000 px vertically and crushing the move list to 14 px because `_layout_review()` listened to `visibility_changed` (`40c6677`) but not `minimum_size_changed`.
   - `2684b94` (*fix: wait for complete review accuracy (UI-026)*): `ClassToggle` and `_resize_classes()` showed the accuracy `Summary` even before analysis finished, bypassing `_update_summary()`.
   - `0f2a650` (*fix: retain compact review on narrow windows (UI-033)*): `size.x <= 800` had been duplicated in 4 places and had to be pulled into `_compact()`.
3. **Global shortcuts vs overlays and embedded links (`decc073`, `da1a076`, `dfb1385`):**
   - `da1a076` (*fix: suspend review shortcuts while settings is open (REV-007)*): Review's `_input()` handled `Space`/`Esc`/`F`/`Left`/`Right` even with Settings open above it.
   - `decc073` (*REV-005*): `F` wasn't handled in Review, so it hit the wrong board or left the eval bar unflipped.
4. **Async callbacks and board animation (`5d394b5`, `4f4aadc`, `767f39c`):**
   - `5d394b5` (*fix: ignore callbacks from replaced reviews (REV-011)*): `OwnGameScan`'s async callback captured the old `TreeItem` `root` variable from `present()`, which gets freed when another game is presented (fixed by calling `_moves.get_root()`).
   - `4f4aadc` (*fix: preserve review move animation (REV-007)*): `_show_ply()` and `_show_line()` reassigned `_board_view.game` even when the move had just been played on the board, cancelling its slide animation.
   - `767f39c` (*fix: validate caches against expected game positions (REV-010)*): four different cache-check blocks inside `ui/review.gd` (plus History and Profile) had drifted and were unified into `Analyser.read_analysis()`.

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

*(Note: `COACH-026` is a 6th `ui/main.gd` ticket alongside `005`, `011`, `013`, `024`, and `025`.)*

Nearby files touched by coach tickets: `ui/board_view.gd` (`COACH-008`), `engine/analyser.gd` (`COACH-007`, `COACH-017`), `core/classification.gd` (`COACH-007`), `core/tunables.gd` (`COACH-017`), and possibly `core/pgn.gd` (`COACH-016`). The remaining tickets (`001–004`, `006`, `009–010`, `012`, `014–015`, `018–023`, `027–028`) do not list `ui/main.gd` or `ui/review.gd`.

**Takeaway:** Any structural split of `ui/main.gd` now risks conflicts with 6 coach tickets—especially course extraction, which `COACH-025` sidelines. Splits inside `ui/review.gd` (outside the Rook-endgames marker) stay clear of `origin/coach`.

## Recommendation: at most 3 splits (1 PR each)

### 1. [Do now — recommended] Extract side-line exploration and live analysis from `ui/review.gd`

- **Scope (~360 lines):** fields `L48-63` (`_line_active` through `_leaving_for_game`), engine-lines UI and live search (`_create_engine_lines` `L608-643`, `_pause_for_line`..`_update_engine_lines` `L651-869`), and variation tree/navigation (`_build_line_rows`..`_scroll_line` `L1089-1163`, `_discard_line` `L1173-1184`). Leave the saved-game analysis, Rook-endgames marker, and `present()` in `ui/review.gd`.
- **Plain-language benefit:** Separates "exploring what-if moves with a live engine" from "reading a finished game's saved analysis." They communicate through a small pause/resume and error-restore boundary instead of 16 shared flags—directly addressing the cluster behind `9da07f5` and `7d96767`.
- **What could break:** Exiting a side line via `Esc`, `Back to game` row/button, game-move click, graph click, `First`/`Last`, or rematch; piece slide animation (`already_played`); `StopAnalysis` during a line; keeping live-engine errors separate from saved-game errors; flipping and annotations during a line. Also note: `tests/test_review.gd` directly reads private members (`_line_active`, `_line_index`, `_line_moves`, `_line_rows`, `_live_analysis`, `_refresh_line_classes`, `_show_line`, `_shown_engine_position`), so either keep thin forwarders on `Review` or update those test references in the same PR.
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

### 2. [Do now — optional] Extract Review layout geometry and class-legend popup from `ui/review.gd`

- **Scope (~275–330 lines):** `ClassLegend` popup construction (`L230-317`), layout/sizing methods (`_fit_exit_rows`..`_resize_classes` `L450-604`, `_hug_eval_bar` `L1035-1040`, `_update_player_labels` `L1043-1064`), and optionally the `UnanalysedNotice` / `Analyze` card setup (`L393-446`).
- **Plain-language benefit:** Moves visual positioning and popup building away from Stockfish logic and move navigation, so future visual tweaks stop churning the same file as analysis code. **Caveat:** this is moderate hygiene—it does *not* by itself prevent Godot timing bugs like `ea408a2`, which still require tests at `800×600` and `1280×800`. Do Split 1 first and decide if this is worth the extra PR.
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

- **Scope (~265 lines + ~14 guards):** fields `L71-87`, `_continue_course()`..`_edit_course_rating()` (`L727-966`), `_finish_ended_playout()` (`L1258-1264`), and the `_playout_active` branches scattered through normal game handlers (`L203, L214, L379, L409, L417, L454, L470, L505, L510, L561, L568, L1214, L1269, L1281`).
- **Plain-language benefit:** Targets the exact seam that caused the sharpest `ui/main.gd` regressions (`cf2d630`, `483eff6`, `cebb2b3`, `92ad3cb`, `0480b34`), giving course drills their own lifecycle instead of piggybacking on sandbox handlers via `_playout_active` checks.
- **Why wait:** `COACH-025` removes all on-screen course paths (leaving course code dormant), and five other coach tickets (`005`, `011`, `013`, `024`, `026`) also edit `ui/main.gd`. Only do this split after `coach` lands **and** only if the course stays actively maintained.
- **What could break:** Entering/exiting play-outs, pass-test transitions from solving to the 2 tablebase play-outs, leaving via `Back to the unit`, flags during terminal moves, suppressing History saving and sandbox buttons/hotkeys, and `tests/test_course_screens.gd` reaching directly into private fields (`_continue_course`, `_on_flagged`, `_playout_active`, `_show_course_map`, `_show_course_part`, `_show_unit`, `_start_test_playout`, `_test_active`, `_test_playouts`, `_test_results`, `_test_unit`).
- **`origin/coach` collision risk:** **High** if done before `COACH-025` (direct collision with `COACH-025`, likely conflicts with `005`, `011`, `013`, `024`, `026`); **low** afterward.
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

*(Note for Split 1/2: `tests/test_freezes.gd::test_cached_review_classifies_once` subclasses `ui/review.gd` and overrides `_refresh_classes()`, so keep `_refresh_classes()` on `Review`.)*

## Untested behaviour today

Add tests for the relevant items **before** starting any split that touches them.

### `ui/review.gd` (relevant before Splits 1 and 2)

- **Queued game finishes while exploring a side line** (`ui/review.gd:1558-1575`, `_queue_was_pending`): `test_side_line_freezes_queued_game_progress_stop_works_and_rematch_keeps_pause` cancels via Stop rather than letting a queued game finish during `_line_active`.
- **Queue error banner shown in Review** (`ui/review.gd:1574-1575`): no test sets a non-empty `analysis_queue.error` while Review is open and checks `AnalysisError`.
- **Direct analyser bridge stopping mid-run** (`ui/review.gd:938-940`, `_engine_stopped()`): `test_live_engine_updates_only_shown_position_pauses_queue_and_restores_errors` emits `stopped` on the *live* bridge, not `_analysis_bridge`.
- **Pressing the `BackHistory` action button** (`ui/review.gd:384-391`): `test_history_screen.gd::test_open_review_from_history_and_return_with_escape` asserts `BackHistory.visible` and returns via `Esc`, never pressing the button.
- **`draw_at_end = true` passed through `present_history()`** (`ui/review.gd:1471-1500`): all 3 existing `present_history()` calls in `tests/test_review.gd` (`L20`, `L862`, `L1355`) pass `false`.
- **Clicking the `Back to game` button icon (column 2)** (`ui/review.gd:369-370`, `button_clicked`): tests select the `Back to game` text cell via `item_selected`, not the icon button signal.
- **Playing a board move matching the main line while not in a side line** (`ui/review.gd:1071-1073`): engine-line click coverage exists (`test_engine_line_click_plays_matching_game_prefix_and_replaces_side_continuation`), but dragging/playing the matching move directly on the board without entering a side line is not explicitly asserted.

### `ui/main.gd` (relevant before Split 3 or any future `main.gd` work)

- **Course persistence-failure messages** (`ui/main.gd:809, 816, 875, 957`): no test triggers a failed write for a review check (`"Could not save your review check. Try Commit again."`), pass-test attempt (`"Could not save your attempt. Please try again."`), or play-out pass (`"Could not save your pass. Please retry."`).
- **Editing the course rating from the map and returning** (`ui/main.gd:961-966`, `_edit_course_rating()`): zero test references to `edit_requested` or `profile.back_requested`. (Also note: each call connects another lambda without disconnecting.)
- **Survival win, draw, Stockfish moves, and Stockfish crash** (`ui/main.gd:658-704`): `tests/test_survival.gd::test_home_opens_the_hub_and_a_run_plays_on_the_game_screen` only covers starting, playing `e2e4`, leaving, resuming, and resigning a loss.
- **`unsaved-<usec>.pgn` analysis cache path when `history.save()` fails** (`ui/main.gd:1312-1314`): `tests/test_history.gd` verifies the visible `History:` error message, not the fallback `review_analysis_path`.
- **Missing Maia weights banner** (`ui/main.gd:329-331`): no test checks the `"The Maia nets are missing..."` message when Lc0 starts cleanly but weights are absent.
- **`_apply()` wiring for `analysis_threads`, `auto_claim`, `volume`, and `sound_theme` in `Main`** (`ui/main.gd:1016-1058`): `tests/test_settings.gd` verifies storing/loading those preferences, but no test checks that changing them live updates `main.analysis_queue.maximum`, `main.board_view.game.auto_claim`, the audio bus, or `sound_player`.

## Method and what was not checked

- Study only: no runtime code, scenes, tests, or `docs/tonight.md` were edited.
- Read `ui/main.gd` (1,385 lines) and `ui/review.gd` (1,575 lines) in full, `docs/tonight.md`, `docs/audits/2026-11-05-d0920a0.md`, git logs and diffs for fix commits touching both files, all 28 coach tickets on `origin/coach` (`9ad6d72`), `gh pr list --state open`, and targeted sections of the tests referencing `main.tscn`/`review.tscn`.
- Every commit hash, line number, and test name above was verified directly against `git show`, `Select-String`, and file reads.
- Not run: the Godot test gate (`godot --headless -s tests/run.gd`) was not run because no code changed. Local worktrees under `t3/coach-*` were noticed in `git branch -a` but not inspected; only `origin/coach` (`9ad6d72`) and `origin/main` (`6f40a95`) were inspected.
- Not checked individually: `ui/main.tscn`, `ui/review.tscn`, and the non-Main/Review tests.
