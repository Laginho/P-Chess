# COACH-016: Import games from Chess.com and Lichess
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-006, COACH-015
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/importer.gd
  - New: tests/test_coach_importer.gd
  - core/pgn.gd (only if a real export shows a gap in the parser)
  - coach/coach.gd (register the tool)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C8, tool `import_games`, user stories 6, 7 and 8. By username, no login. Games live in the coach's folder, apart from the games against Maia.

`Pgn.parse` drops every game of a text when one has an error, so each game must be parsed on its own. Its clock reader already accepts tenths of a second.

#### Acceptance criteria

1. The first import takes the last 30 rapid or classical games. Blitz is added only when there are fewer than 10, always labelled. Bullet, daily and variants are never taken.
2. Each game keeps site, game id, the student's colour, ratings, time control, date, result and clocks. The raw PGN is kept.
3. Importing again adds only new games, identified by site and id.
4. Requests run one at a time. "Too many requests" waits and tries again, within the partial-answer rule. An interrupted import keeps what it has.
5. An unknown username, a private or empty account, no network and a malformed game each give a clear answer. One bad game doesn't lose the others.
6. Requests carry a generic client name and nothing about the student except the username they gave.
7. History, Profile and their statistics are unchanged after an import.
8. `tools/list` from the app's own `coach/coach.gd` includes `import_games`, so a connected agent can call it.

#### Notes

- Check the current limits in each site's official documentation; the spec did not verify them.

#### Verification

    godot --headless -s tests/run.gd
    Manual: one import from each site with a username Bruno chooses, not recorded in the repo.

## Tests stage 2 writes (own commit, red)

- tests/test_coach_importer.gd, through the dispatcher with fake responses and invented games: both sites, the blitz rule, a second import, a rate limit, each failure, and unchanged History files. Red: the tool does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
