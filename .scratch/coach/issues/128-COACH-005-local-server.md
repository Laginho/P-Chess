# COACH-005: Serve the tools to a local agent
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-004
Review: agent
Difficulty: hard

- Primary files:
  - New: coach/server.gd
  - New: tests/test_coach_server.gd
  - ui/main.gd (create the coach node, start the server, tell it when a game against Maia is running, stop it with the app)
  - coach/coach.gd (own the server; expose whether a game is running)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C2, §C4. While P-Chess is open, a local agent can reach the dispatcher over Streamable HTTP, using what COACH-001 proved. It exposes whether an agent is connected, and whether it is listening now, for the connect screen.

#### Acceptance criteria

1. It listens on `127.0.0.1` only, never on another interface.
2. A request without the right token gets 401. A request with an `Origin` that isn't local gets 403. Neither reaches the dispatcher. The token is random, created on first run, kept in user data and never logged.
3. POST answers `application/json`; notifications get 202; GET gets 405.
4. A request split over several packets works. A malformed request, an oversized body or a dropped connection gets an error or is closed, and the server keeps serving others.
5. A held call does not delay other requests or the frame. Closing the app frees the port.
6. If the usual port is taken, the server reports that and does not move to another. The rest of the app works as before.
7. It reports `not connected`, `connected` or `listening` (a wait is open), with the time of the last request.
8. The running app serves the tools registered in `coach/coach.gd`, which also knows whether a game against Maia is being played.

#### Notes

- `ui/main.gd` has uncommitted work on `poc/side-games` in the main checkout. Keep this change to a few lines and never touch that checkout.

#### Verification

    godot --headless -s tests/run.gd
    Manual: the COACH-001 setup command reaches the real app from Claude Code and from Codex.

## Tests stage 2 writes (own commit, red)

- tests/test_coach_server.gd, over a real loopback socket on a free port: token, `Origin`, GET, `id`, broken and split requests, a held wait with a short injected limit, a taken port. Red: nothing listens. Each test must stay under the runner's 10 s limit.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
