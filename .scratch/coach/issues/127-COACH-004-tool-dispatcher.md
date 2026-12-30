# COACH-004: Tool dispatcher: JSON in, JSON out
Stage: to-implement
Status: ready-for-agent
Blocked by: COACH-001, COACH-002
Review: agent
Difficulty: normal

- Primary files:
  - New: coach/dispatcher.gd
  - New: tests/test_coach_tools.gd
  - New: coach/coach.gd (the node that owns dispatcher, engine and services, and registers the tools)

#### What to build

Spec file: `.scratch/coach/spec.md`. Spec §C5, "Testing Decisions" (main seam). One object receives a JSON-RPC message as text and later returns the answer as text, with no HTTP. Later tickets register their tools on it. It owns what every tool shares: arguments checked against the declared shape, list limits, the "next step" line, refusals, and answers that arrive later.

Engine work can outlast an agent's call limit. One position takes about 2.9 s at the full budget, so a 12-ply line needs over 30 s on one thread, and several lines or a whole lesson need minutes. The setup raises that limit (COACH-001), so normal checks finish in one call. Long tools share one fallback for when it still runs out, defined here (criterion 5).

#### Acceptance criteria

1. `initialize`, `notifications/initialized`, `ping`, `tools/list` and `tools/call` work for the protocol versions COACH-001 recorded.
2. The request `id` comes back exactly as sent, for integers, large integers and strings.
3. Broken JSON, an unknown method, an unknown tool and wrong arguments each give the right JSON-RPC or tool error and never a script error. The refusal names the argument.
4. A tool can answer now or later without blocking a frame. The clock is injected.
5. A tool that isn't finished after the wait length (what COACH-001 recommends with the raised limit; 45 s for an agent without it) returns the finished items, says how many are pending and tells the agent to call again. Work already done is not repeated.
6. Every successful answer names the usual next step. A list over its limit is cut and says so.
7. User folder, engine, network and clock are injected, so tests need none of the real ones.
8. `coach/coach.gd` builds the dispatcher with its real dependencies and is the only place tools are registered. A test can build it with fakes.

#### Verification

    godot --headless -s tests/run.gd

## Tests stage 2 writes (own commit, red)

- tests/test_coach_tools.gd: send messages as text to a dispatcher with a small fake tool, covering ids, each error, a late answer, the partial answer under a fake clock and a cut list. Red: the dispatcher does not exist.

## Comments

- 2026-12-30 Written from the coach spec; approved by Bruno the same day.
