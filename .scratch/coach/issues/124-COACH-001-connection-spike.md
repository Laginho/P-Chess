# COACH-001: Prove the connection with the real agents
Stage: to-implement
Status: ready-for-agent
Blocked by: none
Review: human
Difficulty: hard

- Primary files:
  - New: docs/research/coach-connection.md (the only repo change; the throwaway server, project and exports stay outside the repo)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C2, §C3, §C4. Nothing in the repo serves HTTP. Before anything is built on it, prove with a throwaway Godot project, exported for Windows, that Claude Code and Codex can both use an MCP server hosted inside the app over Streamable HTTP. Write down what was run, the versions and the results. Research from official documentation and from the runs only; never from Plymentor (ADR 0002).

Known before starting (`--help` of codex-cli 0.180.0 and Claude Code 2.1.358, 2026-12-30): `codex mcp add --url` takes a token only by the name of an environment variable (`--bearer-token-env-var`), while `claude mcp add` takes `--header`. Neither shows a timeout option, and Claude's default scope is `local`, which means one project folder.

Bruno decided (2026-12-30) that the limit is raised, and that a second setup step is acceptable. The official docs, read the same day, say how; nothing was run yet:
- Codex: `tool_timeout_sec` under `[mcp_servers.<id>]` in `config.toml` (default 60). `http_headers` there also takes a fixed header, so the token needs no environment variable.
- Claude Code: a per-server `timeout` in milliseconds, which also raises the 60 s limit for an HTTP server to start answering and the 5-minute idle limit. `claude mcp add-json` takes the whole entry as JSON, so one command may be enough.
- Claude Code also moves a call that passes two minutes to a background task and delivers the result later. Find out whether that breaks a wait during a lesson.

#### Acceptance criteria

1. Each agent, against the exported Windows build, completes the handshake, lists tools and gets one tool result. The doc records the exact messages and headers each one sends, the protocol version, and what it does with a 405 to GET.
2. A JSON-RPC `id` comes back exactly as sent, for an integer, a large integer and a string. Godot parses JSON numbers as floats, so the doc names the method that works.
3. In each agent, a tool call held for 45 seconds returns normally with default settings. A call held for 5 minutes returns with a raised limit, and the doc says how that limit is set and what Claude Code does after two minutes.
4. The board animation stays smooth while a call is held and while a large answer is sent: the worst frame time is recorded.
5. The calls also succeed with the app in the background, fully covered and minimised, since the student types in another window.
6. The doc gives the exact setup command for each agent, tested in Windows PowerShell 5.1 from a fresh folder: token included, available from any folder, and with the raised limit. If one command isn't enough for an agent (user story 1), the doc gives the shortest second step.
7. The doc ends with a recommendation for COACH-004 and COACH-005: wait length, token transport and port behaviour.
8. If the handshake, criterion 2, the 45-second call or criterion 5 fails in either agent, the ticket stops at `Stage: blocked` with the evidence and the stdio-helper fallback described. It does not switch to the fallback by itself.

#### Notes

- Run on Bruno's Windows PC, with windows opened at `--position 3000,3000`. Remove the test entry from both agents' settings afterwards.

#### Verification

    Manual: Bruno reads docs/research/coach-connection.md.

## Tests stage 2 writes (own commit, red)

- None: research ticket, no production code.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
