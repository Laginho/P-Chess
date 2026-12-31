# COACH-001: MCP Streamable HTTP connection spike

**Result: SPIKE_PASSED** (every mandatory check passed on Windows in both real agents, including covered and minimised live calls; hard-stop Criterion 8 was not triggered).

Research date: 2026-12-31, on Windows. All experiments ran against a throwaway Godot `4.7.stable.official.5b4e0cb0f` project exported with the `Windows Desktop` release preset (`4.7.stable`, `x86_64`, `embed_pck=false`, `debug/export_console_wrapper=1`, `codesign/enable=false`) outside the repository, tested with the real `claude` and `codex` binaries installed on the machine.

Sources: live wire logs and CLI runs recorded during this spike (Round 1 and Round 2 live checks), official CLI `--help` output, and official documentation for [Claude Code MCP](https://code.claude.com/docs) (timeouts, `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS`, and `CLAUDE_AUTO_BACKGROUND_TASKS`), [OpenAI Codex `config.toml`](https://developers.openai.com/codex) (`tool_timeout_sec`, `http_headers`, `default_tools_approval_mode`), and the [MCP Streamable HTTP transport specification](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports#streamable-http). No Plymentor source code was read (ADR 0002).

Personal paths, tokens, session/thread IDs, and unrelated MCP config entries are redacted as `<USERPROFILE>`, `<TOKEN>`, `<SESSION_ID>`, etc.

## Environment and versions

| Component | Version / Detail |
| --- | --- |
| OS | Windows (PowerShell 5.1) |
| Godot Engine & export template | `4.7.stable.official.5b4e0cb0f` (`windows_release_x86_64.exe`) |
| Throwaway server export | `coach-spike.exe` (109,160,448 B) + `coach-spike.pck` (34,748 B), outside repo |
| Claude Code | `2.1.358 (Claude Code)` (`User-Agent: claude-code/2.1.358 (sdk-cli)`) |
| Codex CLI | `codex-cli 0.180.0` (`User-Agent: codex-mcp-client/0.180.0`) |
| Spike server bind & security | `127.0.0.1` only; spike rejected any non-empty `Origin` (`403`) — see Criterion 7 for the aligned `COACH-005` rule; required `Authorization: Bearer <TOKEN>` or `X-Coach-Token: <TOKEN>` (`401`); answered `application/json`; returned `405` with `Allow: POST` for `GET`/`DELETE` |
| Window launch flag | `--position 3000,3000` (clamped by Windows to `[1494, 766]`, client size `1280x800`) |

---

## Criterion 1: Handshake, tool listing, tool call, and 405 on GET

Both agents completed initialization, `notifications/initialized`, `tools/list`, and `tools/call` (`ping_echo`) against the exported Windows `.exe` over Streamable HTTP on `127.0.0.1` from an unrelated fresh directory (`%TEMP%\p-chess-coach-001-fresh-verify`). Neither agent sent an `Origin` header.

### Summary comparison

| Behaviour | Claude Code `2.1.358` | Codex `0.180.0` |
| --- | --- | --- |
| Pre-init probe | Sends `POST` `method: "server/discover"` (`mcp-protocol-version: 2026-07-28`, `mcp-method: server/discover`, `id: "server-discover-probe-1"`). On `-32601 Method not found` (HTTP 200), falls back cleanly to `initialize`. | None. Starts straight with `initialize`. |
| Negotiated `protocolVersion` | Requests and accepts `2025-11-25` | Requests and accepts `2025-06-18` |
| `Accept` header (POST) | `application/json, text/event-stream` | `text/event-stream, application/json` |
| `Accept-Encoding` header | `identity` | `zstd,gzip` (uncompressed JSON response accepted) |
| `MCP-Protocol-Version` header | Sent on `notifications/initialized`, `GET`, `tools/list`, `tools/call` (`2025-11-25`) | Sent on `notifications/initialized`, `tools/list`, `tools/call` (`2025-06-18`) |
| `Authorization` header | `Bearer <TOKEN>` (matched) | `Bearer <TOKEN>` (matched) |
| `Origin` header | Not sent | Not sent |
| `Mcp-Session-Id` required? | No (stateless server worked) | No (stateless server worked) |
| `GET /mcp` and `405` | Sends `GET /mcp` with `Accept: text/event-stream` right after `notifications/initialized` `202`. On `405 Method Not Allowed` (`Allow: POST`), cleanly proceeds by opening a second connection for `tools/list` and continuing normally. | Did **not** send `GET /mcp` during stateless handshake (when no `Mcp-Session-Id` was returned) or during `tools/call`. |
| `notifications/initialized` | Gets `202 Accepted` with `Content-Length: 0`, accepted cleanly | Gets `202 Accepted` with `Content-Length: 0`, accepted cleanly |
| `tools/call` result | Returned `{"echo":"hello-from-claude","pid":19480,"raw_id_received":"2","server_mode":"thread","timestamp_ms":14822}` (exit 0) | Returned `{"echo":"hello-from-codex","pid":8200,"raw_id_received":"2","server_mode":"thread","timestamp_ms":8531}` (exit 0) |
| Extra non-interactive note | `claude -p` needs `--allowedTools "mcp__<name>__<tool>"` (and `--` before the prompt because `--allowedTools` is variadic). | Without `default_tools_approval_mode = "approve"` or `--approve-for-me`, `codex exec` rejects custom MCP tool calls (see Criterion 6). With `default_tools_approval_mode = "approve"` in `config.toml`, `codex exec` succeeded live **without** `--approve-for-me`. |

### Exact wire exchange: Claude Code `2.1.358` (sanitized)

1. **`POST /mcp` — `server/discover` probe** (`cid: 2`)
   - Headers: `accept: application/json, text/event-stream`, `accept-encoding: identity`, `authorization: Bearer <TOKEN>`, `connection: keep-alive`, `content-type: application/json`, `host: 127.0.0.1:17331`, `mcp-method: server/discover`, `mcp-protocol-version: 2026-07-28`, `user-agent: claude-code/2.1.358 (sdk-cli)`
   - Body:
     ```json
     {"jsonrpc":"2.0","id":"server-discover-probe-1","method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientInfo":{"name":"claude-code","title":"Claude Code","version":"2.1.358","description":"Anthropic's agentic coding tool","websiteUrl":"https://claude.com/claude-code"},"io.modelcontextprotocol/clientCapabilities":{"roots":{"listChanged":true},"elicitation":{"form":{},"url":{}}}}}}
     ```
   - Response (`200 OK`, `application/json`):
     ```json
     {"jsonrpc":"2.0","id":"server-discover-probe-1","error":{"code":-32601,"message":"Method not found: server/discover"}}
     ```
   - Note: In the actual agent turn (`cid: 4`), Claude also included `"extensions":{"io.modelcontextprotocol/tasks":{}}` inside `clientCapabilities`.

2. **`POST /mcp` — `initialize`** (`cid: 2`)
   - Headers: same as above, without `mcp-method` or `mcp-protocol-version`.
   - Body:
     ```json
     {"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{"roots":{"listChanged":true},"elicitation":{"form":{},"url":{}}},"clientInfo":{"name":"claude-code","title":"Claude Code","version":"2.1.358","description":"Anthropic's agentic coding tool","websiteUrl":"https://claude.com/claude-code"}},"jsonrpc":"2.0","id":0}
     ```
   - Response (`200 OK`, `application/json`, raw `"id":0`):
     ```json
     {"jsonrpc":"2.0","id":0,"result":{"capabilities":{"tools":{"listChanged":false}},"instructions":"Connection spike server for P-Chess COACH-001. Follow the user's exact tool call arguments.","protocolVersion":"2025-11-25","serverInfo":{"name":"p-chess-coach-spike","version":"0.1.0"}}}
     ```

3. **`POST /mcp` — `notifications/initialized`** (`cid: 2`)
   - Headers: adds `mcp-protocol-version: 2025-11-25`.
   - Body: `{"jsonrpc":"2.0","method":"notifications/initialized"}`
   - Response: `HTTP/1.1 202 Accepted`, `Content-Length: 0`, empty body.

4. **`GET /mcp` — optional SSE backchannel check** (`cid: 2`)
   - Headers: `accept: text/event-stream`, `accept-encoding: identity`, `authorization: Bearer <TOKEN>`, `connection: keep-alive`, `host: 127.0.0.1:17331`, `mcp-protocol-version: 2025-11-25`, `user-agent: claude-code/2.1.358 (sdk-cli)`
   - Response: `HTTP/1.1 405 Method Not Allowed`, `Allow: POST`, `Content-Type: text/plain`, `Content-Length: 0`.
   - Observed client reaction: Claude opened a concurrent connection (`cid: 3`) 7 ms later and proceeded straight to `tools/list`, with zero retries or warnings.

5. **`POST /mcp` — `tools/list`** (`cid: 3`)
   - Headers: same POST headers + `mcp-protocol-version: 2025-11-25`.
   - Body: `{"method":"tools/list","jsonrpc":"2.0","id":1}` (on the agent turn, also included `"params":{"_meta":{"com.anthropic/tool-search":{}}}`).
   - Response: `200 OK`, `application/json`, raw `"id":1`, returning the 4 spike tools (`ping_echo`, `hold_wait`, `large_payload`, `get_metrics`).

6. **`POST /mcp` — `tools/call`** (`cid: 4`)
   - Body:
     ```json
     {"method":"tools/call","params":{"name":"ping_echo","arguments":{"message":"hello-from-claude"},"_meta":{"claudecode/toolUseId":"<TOOL_USE_ID>","progressToken":2}},"jsonrpc":"2.0","id":2}
     ```
   - Response (`200 OK`, `application/json`, raw `"id":2`):
     ```json
     {"jsonrpc":"2.0","id":2,"result":{"content":[{"text":"{\"echo\":\"hello-from-claude\",\"pid\":19480,\"raw_id_received\":\"2\",\"server_mode\":\"thread\",\"timestamp_ms\":14822}","type":"text"}],"isError":false}}
     ```

### Exact wire exchange: Codex `0.180.0` (sanitized)

1. **`POST /mcp` — `initialize`** (`cid: 2`)
   - Headers: `accept: text/event-stream, application/json`, `accept-encoding: zstd,gzip`, `authorization: Bearer <TOKEN>`, `content-type: application/json`, `host: 127.0.0.1:17332`, `user-agent: codex-mcp-client/0.180.0`
   - Body:
     ```json
     {"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{"elicitation":{"form":{},"url":{}}},"clientInfo":{"name":"codex-mcp-client","title":"Codex","version":"0.180.0"}}}
     ```
   - Response: `200 OK`, `application/json`, raw `"id":0`, negotiated `protocolVersion: "2025-06-18"`.

2. **`POST /mcp` — `notifications/initialized`** (`cid: 2`)
   - Headers: adds `mcp-protocol-version: 2025-06-18`.
   - Body: `{"jsonrpc":"2.0","method":"notifications/initialized"}`
   - Response: `HTTP/1.1 202 Accepted`, `Content-Length: 0`, empty body.

3. **`POST /mcp` — `tools/list`** (`cid: 2`)
   - Body: `{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"progressToken":0}}}`
   - Response: `200 OK`, `application/json`, raw `"id":1`, 4 spike tools.

4. **`POST /mcp` — `tools/call`** (`cid: 2`)
   - Body (metadata redacted):
     ```json
     {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"_meta":{"callId":"<CALL_ID>","x-codex-turn-metadata":{"session_id":"<SESSION_ID>","thread_id":"<THREAD_ID>","turn_id":"<TURN_ID>","codex_version":"0.180.0"},"threadId":"<THREAD_ID>","sessionId":"<SESSION_ID>","windowId":"<WINDOW_ID>","itemId":"<ITEM_ID>","progressToken":1},"name":"ping_echo","arguments":{"message":"hello-from-codex"}}}
     ```
   - Response (`200 OK`, `application/json`, raw `"id":2`):
     ```json
     {"jsonrpc":"2.0","id":2,"result":{"content":[{"text":"{\"echo\":\"hello-from-codex\",\"pid\":8200,\"raw_id_received\":\"2\",\"server_mode\":\"thread\",\"timestamp_ms\":8531}","type":"text"}],"isError":false}}
     ```
   - Note (multiple independent sessions): During the 300 s raised-timeout run (`wire_codex_300s_raised.log`), Codex opened a second concurrent connection (`cid: 3`, `t_ms: 6095`) and ran a **full new MCP session** — `initialize` (`t_ms: 6101`, with extra capability `"extensions":{"io.modelcontextprotocol/ui":{"mimeTypes":["text/html;profile=mcp-app"]}}`), `notifications/initialized` (`202`), and `tools/list` (`200`) — before `hold_wait` ran on `cid: 2` (`t_ms: 10038`). `COACH-005` must accept multiple independent stateless sessions concurrently.

### Additional HTTP security checks (Python raw-socket probe `test_driver.py` against exported `.exe`)

| Case | Result |
| --- | --- |
| Missing token (`POST /mcp`) | `HTTP/1.1 401 Unauthorized` (`{"error":"unauthorized"}`) |
| Wrong token (`POST /mcp`) | `HTTP/1.1 401 Unauthorized` (`{"error":"unauthorized"}`) |
| Unexpected `Origin: https://evil.example` | `HTTP/1.1 403 Forbidden` (`{"error":"origin rejected"}`) |
| `GET /mcp` | `HTTP/1.1 405 Method Not Allowed`, `Allow: POST`, body length `0` |
| `DELETE /mcp` | `HTTP/1.1 405 Method Not Allowed`, `Allow: POST`, body length `0` |
| `POST /mcp` notification (no `id`) | `HTTP/1.1 202 Accepted`, body length `0` |
| `Transfer-Encoding: chunked` POST | `HTTP/1.1 200 OK`, decoded and echoed `"id":"chunk-1"` |
| `X-Coach-Token: <TOKEN>` header | `HTTP/1.1 200 OK`, echoed `"id":7` |

---

## Criterion 2: Preserving exact JSON-RPC `id` values

### Empirical proof of Godot 4.7's float conversion

Running `JSON.parse_string()` and `JSON.stringify()` inside the exported Godot `4.7.stable` build confirmed that every JSON number becomes a `float`, turning integers into `1.0` and silently rounding integers above `2^53`:

| Input JSON `id` | `typeof` after `JSON.parse_string` | `str()` | Re-serialized by `JSON.stringify` | Raw scanner envelope |
| --- | --- | --- | --- | --- |
| `1` | `float` | `1.0` | `{"id":1.0,"jsonrpc":"2.0","result":{}}` | `{"jsonrpc":"2.0","id":1,"result":{}}` |
| `9007199254740993` | `float` | `9007199254740992.0` | `{"id":9007199254740992.0,"jsonrpc":"2.0","result":{}}` | `{"jsonrpc":"2.0","id":9007199254740993,"result":{}}` |
| `"req-1"` | `String` | `req-1` | `{"id":"req-1","jsonrpc":"2.0","result":{}}` | `{"jsonrpc":"2.0","id":"req-1","result":{}}` |
| `-9007199254740993` | `float` | `-9007199254740992.0` | `{"id":-9007199254740992.0,"jsonrpc":"2.0","result":{}}` | `{"jsonrpc":"2.0","id":-9007199254740993,"result":{}}` |
| `42` (with `params.id = 999`) | `float` | `42.0` | `{"id":42.0,"jsonrpc":"2.0","result":{}}` | `{"jsonrpc":"2.0","id":42,"result":{}}` |

### Method that works (`RawJsonId.extract_raw_id`)

Before passing the request body to `JSON.new().parse()`, scan only the **top-level members** (nesting depth 1) of the root JSON object:

1. Skip JSON whitespace (`' '`, `\t`, `\r`, `\n`), expect `{`.
2. For each key/value pair at depth 1:
   - Scan the key string respecting backslash escapes (`\"`, `\\`, `\uXXXX`), decode the key name only via `JSON.parse_string(key_raw)`.
   - Skip whitespace, expect `:`, skip whitespace, then find `[val_start, val_end)` by scanning balanced `{...}` / `[...]` (skipping strings inside) or a primitive token ending at `,`, `}`, `]`, or whitespace.
   - If `key == "id"`, slice `raw_json.substr(val_start, val_end - val_start)` and validate it is a JSON string, `null`, or RFC 8259 number regex (`^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$`).
3. Run the **full** `JSON.new().parse(body_text)` before deciding whether a missing `id` is a notification or accepting a string `id` (full JSON parse catches invalid escapes and malformed JSON).
4. Build the JSON-RPC envelope by string concatenation so `id` never passes through `JSON.stringify()`:
   ```gdscript
   "{\"jsonrpc\":\"2.0\",\"id\":" + raw_id + ",\"result\":" + result_json + "}"
   ```

### Client attribution for `id` preservation

| Client | `id` tokens sent & echoed verbatim on the wire |
| --- | --- |
| Claude Code `2.1.358` | `0`, `1`, `2`, `"server-discover-probe-1"` (verified live against exported `.exe`) |
| Codex `0.180.0` | `0`, `1`, `2`, `3` (verified live against exported `.exe`) |
| Python raw-socket probe (`test_driver.py`) | 8-case wire matrix below including `9007199254740993`, `-9007199254740993`, `"req-1"`, `"a\"b"`, nested `params.id` trap, and `null` (verified live against exported `.exe`) |

### Wire verification matrix (Python `test_driver.py` against exported `.exe`, 8 / 8 exact)

Every case below returned `HTTP/1.1 200 OK` with exact byte-for-byte `"id"` match (no `1.0`, no `9007199254740992`):

- `1` -> `"id":1,`
- `0` -> `"id":0,`
- `9007199254740993` -> `"id":9007199254740993,`
- `-9007199254740993` -> `"id":-9007199254740993,`
- `"req-1"` -> `"id":"req-1",`
- `"a\"b"` -> `"id":"a\"b",`
- `{"params":{"id":999},"id":42}` -> `"id":42,`
- `null` -> `"id":null,`

### Verified `id` error and edge cases (Python probe against exported `.exe`)

| Request body | HTTP status | Returned JSON-RPC response | Rule for `COACH-004` / `COACH-005` |
| --- | --- | --- | --- |
| `{"jsonrpc":"2.0","id":1,"method":"ping"` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}` | Broken JSON always returns `-32700` with `"id":null` |
| `{"jsonrpc":"2.0","id":"abc` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}` | Unterminated string `id` returns `-32700` with `"id":null` |
| `{"jsonrpc":"2.0","method":"notifications/initialized"` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}` | Treat missing `id` as a notification (`202`) **only after** full JSON parse succeeds |
| `[{"jsonrpc":"2.0","id":1,"method":"ping"}]` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}` | Object-only parser rejects JSON-RPC batch arrays (why `2025-03-26` is dropped below) |
| `{"jsonrpc":"2.0","id":"a\q","method":"ping"}` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}` | String `id` is validated by full `JSON.new().parse()` (catches invalid escapes) |
| `{"jsonrpc":"2.0","id":{},"method":"ping"}` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"id must be a JSON string, number, or null"}}` | Object `id` -> `-32600` |
| `{"jsonrpc":"2.0","id":[],"method":"ping"}` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"id must be a JSON string, number, or null"}}` | Array `id` -> `-32600` |
| `{"jsonrpc":"2.0","id":true,"method":"ping"}` / `false` | `400 Bad Request` | `{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"id must be a JSON string, number, or null"}}` | Boolean `id` -> `-32600` |
| `{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}` | `200 OK` | `{"jsonrpc":"2.0","id":1,"result":{}}` | Duplicate top-level `id` keys take the first match |

---

## Criterion 3: Real held waits (45 s default and 300 s raised)

Every wait below was a real silent HTTP hold (no SSE, no `notifications/progress`, returning plain `application/json` when the timer elapsed).

| Agent | Setting | Requested wait | Measured `waited_ms` | Total CLI elapsed | Exit | Wire behaviour |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Claude Code `2.1.358` | Default (no `timeout`) | 45 s | `45,000` | `61,466 ms` | `0` | Kept `cid: 2` open; debug logged `still running (30s elapsed)` then `completed successfully in 45s` (window was minimised at `t ≈ 19.98 s` through `HOLD_END` at `t ≈ 51.87 s`) |
| Codex `0.180.0` | Default (no `tool_timeout_sec`) | 45 s | `45,000` | `57,865 ms` | `0` | Kept `cid: 2` open; completed normally |
| Claude Code `2.1.358` | `"timeout": 600000` (ms) in `~/.claude.json` | 300 s | `300,000` | `310,983 ms` | `0` | Debug confirmed `"timeoutMs":600000` (connection timeout stayed `30000ms`); logged `still running` every 30 s up to `270s`, then `completed successfully in 5m 0s`; connection closed cleanly after `309s` |
| Codex `0.180.0` | `tool_timeout_sec = 600` in `~/.codex/config.toml` | 300 s | `300,001` | `312,223 ms` | `0` | Kept `cid: 2` open the full 300 s (`HOLD_START` `10045` -> `HOLD_END` `310046`), returned `200 OK` |

### How the raised limit is configured

- **Claude Code:** set `"timeout": 600000` (milliseconds) in the server's JSON entry via `claude mcp add-json --scope user <name> -` (single command; confirmed in debug log as `"timeoutMs":600000`, while other HTTP servers stayed at `"timeoutMs":60000`). The startup/connection timeout stayed `30000ms`.
- **Codex:** set `tool_timeout_sec = 600` (seconds) under `[mcp_servers.<name>]` in `%USERPROFILE%\.codex\config.toml`. `codex mcp add` has no flag for either `tool_timeout_sec` or a literal header token (only `--bearer-token-env-var`).

### What Claude Code does after 2 minutes (120 s)

- **Tested live (`claude -p`, non-interactive stream-json mode):** With `"timeout": 600000`, Claude Code `2.1.358` did **not** move the call to a background task at 120 s. It logged `Tool 'hold_wait' still running (120s elapsed)`, kept the single TCP connection open in the foreground, and delivered the tool result synchronously at `300 s` (`num_turns: 3`: `ToolSearch` -> `hold_wait` -> final answer; `result: success`).
- **Important caveat (`-p` vs interactive):** Per official Claude Code docs, non-interactive `claude -p` does **not** auto-background long-running tasks unless `CLAUDE_AUTO_BACKGROUND_TASKS=1` is set. Therefore, the live `claude -p` 300 s test does **not** verify interactive auto-backgrounding at 120 s.
- **Official docs (interactive terminal mode):** In interactive sessions, Claude Code automatically moves any main-conversation MCP tool call running past `120000` ms (2 minutes) to a background task, keeps the terminal usable, and delivers the result back to Claude once the call finishes. The threshold is controlled by `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS` (default `120000`; `0` turns automatic backgrounding off in interactive sessions, since Claude Code v2.1.212). A separate variable, `CLAUDE_CODE_DISABLE_MCP_TASK_BACKGROUND=1` (since v2.1.304/v2.1.319), forces waiting on MCP task-protocol jobs.
- **Design consequence:** Keep **every** long call — both student waits (`wait_for_student`, `reply_to_student`) and engine tools (`check_line`, `save_lesson`) — under the 2-minute threshold via a shared partial-result cutoff (**`100 s`** when the raised limit is configured, **`45 s`** fallback when unconfigured; see Criterion 7 table). That avoids interactive auto-backgrounding completely without requiring an extra `settings.json` env var, while the raised `600 s` client timeout protects against slow delivery, jitter, or startup overhead. Answers are also persisted before delivery (spec §C4).

---

## Criterion 4: Smooth animation during held calls and large responses

Measured on the exported Windows build (`1280x800`, rotating bar + orbiting marker drawn in `_draw()`, `server_mode = thread`, default `OS.low_processor_usage_mode = false`). Frame gaps are wall-clock microsecond deltas (`Time.get_ticks_usec()`) inside `_process()`.

| Isolated benchmark phase (`anim_thread.json`) | Samples | Avg frame (ms) | p95 (ms) | p99 (ms) | Worst frame (ms) | Frames/s (last s) | HTTP latency (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle baseline (8 s) | 3,600 (ring cap) | 0.27 | 0.41 | 0.50 | **7.17** | 3,841 | — |
| During 10 s held call (`active_holds = 1`) | 3,600 (ring cap) | 0.25 | 0.30 | 0.37 | **6.90** | 4,035 | 10,032.30 |
| 5 back-to-back large JSON responses (313–523 KB) | 2,996 | 0.25 | 0.31 | 0.40 | **5.85** | 4,029 | 23.96–35.54 |

*Sampling window note:* `_frame_gaps_ms` is a 3,600-entry ring buffer, so `avg`, `p95`, and `p99` cover only the **last 3,600 frames** (~0.9 s at ~4,000 fps for the 8 s and 10 s phases), whereas `worst_frame_ms` covers the **full phase** since reset.

Exact large-response sizes verified valid JSON: `313,374 B` (`30.47 ms`), `365,598 B` (`32.30 ms`), `470,571 B` (`23.96 ms`), `522,736 B` (`31.63 ms`), `522,736 B` (`35.54 ms`).

*Secondary observation during concurrent agent runs:* When both `claude` and `codex` CLIs ran simultaneously alongside uncapped Godot windows on the same PC, worst OS scheduling frame gaps were `26.74 ms` (Claude 300 s run, 617–2,597 fps), `27.21 ms` (Codex 300 s run, 484–3,901 fps), `34.14 ms` (Codex 45 s run), and one `84.68 ms` spike (Claude 45 s run at `t = 19.98 s`). In `wire_claude_45s_default.log`, `worst_frame_ms` jumped from `57.74 ms` (`t = 11.97 s`) to `84.68 ms` in the same 1 s reporting sample (`t = 19.98 s`) where `window_mode` transitioned from `0` to `1` (minimised), which also coincided with Codex launching — so either the minimise transition, OS scheduling from Codex launching, or both could explain that single spike. The isolated benchmark shows the HTTP worker thread and ~523 KB writes add effectively zero main-thread stutter (`<= 6.90 ms` worst).

---

## Criterion 5: Background, covered, and minimised window

Tested against the real exported Windows build (`--position 3000,3000`) using Win32 `SetForegroundWindow(shell)` for unfocused/background, a topmost Windows Forms window covering the exact Godot window rect (with 20 px margin on every side) for fully covered, and `ShowWindow(hwnd, SW_MINIMIZE)` (verified via `IsIconic == true` and Godot `window_mode == 1`) for minimised.

### Part A: Live real agent calls (covered and minimised)

| Client | Window state | Win32 & Godot evidence | Tool calls | HTTP & wire result | CLI elapsed / exit |
| --- | --- | --- | --- | --- | --- |
| Claude Code `2.1.358` | **Covered** | Cover window `[1466, 715, 2802, 1594]` (topmost) over Godot `[1486, 735, 2782, 1574]`; `IsIconic=false`, `is_foreground=false`, `window_mode=0`, `3,309–3,715 fps` | `ping_echo("claude-covered")` | `200 OK`, raw `"id":"2"` | `10,807.5 ms` / exit `0` |
| Claude Code `2.1.358` | **Minimised** | `IsIconic=true`, rect `[-32000, -32000, -31840, -31972]`, `window_mode=1`, `145 fps` | `ping_echo("claude-minimised")` | `200 OK`, raw `"id":"2"` | `12,051.1 ms` / exit `0` |
| Claude Code `2.1.358` | **Minimised during 45 s hold** (Round 1 log) | `wire_claude_45s_default.log`: `window_mode=1` from `t ≈ 19.98 s` through `HOLD_END` at `t ≈ 51.87 s`, `145 fps` | `hold_wait(45s)` | `200 OK`, `waited_ms: 45,000`, raw `"id":"2"` | `61,466 ms` / exit `0` |
| Codex `0.180.0` (isolated `CODEX_HOME`, no `--approve-for-me`) | **Covered** | Cover window `[1466, 715, 2802, 1594]` (topmost) over Godot `[1486, 735, 2782, 1574]`; `IsIconic=false`, `is_foreground=false`, `window_mode=0`, `3,411–3,672 fps` | `ping_echo("codex-covered")` | `200 OK`, raw `"id":"2"` | `6,877.9 ms` / exit `0` |
| Codex `0.180.0` (isolated `CODEX_HOME`, no `--approve-for-me`) | **Minimised** (with 8 s hold) | `IsIconic=true`, rect `[-32000, -32000, -31840, -31972]`, `window_mode=1`, `145 fps` | `ping_echo("codex-minimised")` then `hold_wait(8s, "codex-minimised-8s")` | Both `200 OK`, raw `"id":"2"` and `"3"`, `waited_ms: 8,000` | `18,040.7 ms` / exit `0` |

### Part B: Server-mode and `low_processor_usage_mode` matrix (Python raw-socket probe `test_driver.py`)

| Mode & window state | `IsIconic` | `frames/s` (last s) | Avg / worst frame (ms) | `ping_echo` (ms) | `hold_wait 3s` (ms) | `large_payload ~366 KB` (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **Thread** (`low_proc=false`) — unfocused | `false` | 4,037 | 0.27 / 6.67 | 23.34 (200) | 3,030.85 (200) | 35.83 (200) |
| **Thread** (`low_proc=false`) — covered | `false` | 3,697 | 0.26 / 10.40 | 23.91 (200) | 3,034.06 (200) | 33.37 (200) |
| **Thread** (`low_proc=false`) — **minimised** | `true` | **145** | 6.94 / 31.34 | **28.03 (200)** | **3,054.28 (200)** | **22.48 (200)** |
| **Main-thread** (`low_proc=false`) — unfocused | `false` | 3,618 | 0.30 / 25.70 | 11.41 (200) | skipped* | 25.05 (200) |
| **Main-thread** (`low_proc=false`) — covered | `false` | 3,843 | 0.28 / 23.43 | 12.46 (200) | skipped* | 23.02 (200) |
| **Main-thread** (`low_proc=false`) — **minimised** | `true` | **143** | 7.03 / 48.42 | 25.63 (200) | skipped* | 47.57 (200) |
| **Thread** (`low_proc=true`) — unfocused | `false` | 145 | 6.90 / 14.51 | 22.14 (200) | skipped | 31.35 (200) |
| **Thread** (`low_proc=true`) — covered | `false` | 146 | 6.90 / 11.52 | 28.71 (200) | skipped | 46.41 (200) |
| **Thread** (`low_proc=true`) — **minimised** | `true` | **143** | 6.93 / 29.96 | 28.80 (200) | skipped | 38.93 (200) |

\* A held wait was skipped in `main` mode because blocking inside `_process()` freezes the window for the entire wait duration.

### Does Godot throttle `_process` when minimised?

**Yes.** With default settings (`OS.low_processor_usage_mode = false`), Godot `4.7.stable` throttles `_process()` from `~3,700–4,000` fps down to **`~143–145` fps** (`~6.9 ms/frame`, matching Godot 4's default `low_processor_usage_mode_sleep_usec = 6900` µs). Even though `_process()` did not halt completely on Windows, main-thread polling is still unacceptable because:
1. Any held wait (`wait_for_student`, `reply_to_student`) or slow engine call would freeze rendering and UI input.
2. Large responses (`366 KB`) stalled the main thread up to `48.42 ms` (`worst_delta_ms: 52.28 ms`).
3. Throttling/suspend policies vary by OS/window manager and power mode.

**Required server loop design:** run `TCPServer.listen()` accept loop on a dedicated background `Thread` (small `OS.delay_msec(5)` idle sleep) spawning a worker `Thread` per connection (so concurrent `tools/list` / `tools/call` / keep-alive connections never block one another). Never call `DisplayServer` or SceneTree APIs from worker threads; snapshot UI/state through a `Mutex` or `call_deferred()`. Write large bodies with `StreamPeerTCP.put_partial_data()` in a loop (loopback kernel send buffers can be smaller than 500 KB).

---

## Criterion 6: Tested PowerShell 5.1 setup commands (fresh directory, global scope)

Commands were executed via `powershell.exe -NoProfile -ExecutionPolicy Bypass` in Windows PowerShell 5.1 from unrelated fresh directories, then verified with `mcp get` and live tool calls.

### Claude Code `2.1.358` — single command (first-time setup)

```powershell
'{"type":"http","url":"http://127.0.0.1:<PORT>/mcp","headers":{"Authorization":"Bearer <TOKEN>"},"timeout":600000}' | claude mcp add-json --scope user p-chess-coach -
```

- **Reconnect / update token or port (remove-then-add, verified exit `0`):**
  ```powershell
  claude mcp remove --scope user p-chess-coach 2>$null | Out-Null; '{"type":"http","url":"http://127.0.0.1:<PORT>/mcp","headers":{"Authorization":"Bearer <TOKEN>"},"timeout":600000}' | claude mcp add-json --scope user p-chess-coach -
  ```
- Why stdin (`-`) instead of inline JSON: PowerShell 5.1 strips/mangles inner double quotes passed as command-line arguments to native `.exe`s. Piping a single-quoted JSON string to `-` avoids every quoting issue.
- Verified result in `%USERPROFILE%\.claude.json`: wrote `type: "http"`, `url`, `headers.Authorization`, and `"timeout": 600000` under top-level `mcpServers` (user scope, available in every folder, including an untrusted fresh folder). Reconnect test updated port from `47391` to `47392` cleanly (`claude mcp get` showed `Authorization: [REDACTED]`, `Timeout: 600000ms`).
- Removal: `claude mcp remove --scope user p-chess-coach`.
- Note: `claude mcp add --scope user --transport http ... --header "Authorization: Bearer <TOKEN>"` also works (tested in the 45 s default run), but does not set `"timeout"`.

**Observed Claude Code setup failure modes:**
1. **Re-running on an existing server name** fails with exit `1`: `MCP server pchess-coach-spike-r2 already exists in user config` (live-verified). Use the remove-then-add reconnect command above on `COACH-013` or whenever changing token/port.
2. **Running `add-json ... -` (stdin) from inside a Claude Code session** is refused by Claude Code for permission-auditing safety (`Reading the JSON from stdin is refused inside a Claude Code session...`). The student must run the command in a normal PowerShell terminal outside Claude Code. *(Honesty note: in our external test shell, setting only `CLAUDECODE=1` did not reproduce that refusal — it returned exit `0` and the test entry was immediately removed — so the check triggers only under a real active Claude Code session environment.)*

### Codex `0.180.0` — single idempotent command (no env var required)

```powershell
$d = Join-Path $env:USERPROFILE '.codex'; New-Item -ItemType Directory -Force $d | Out-Null; $f = Join-Path $d 'config.toml'; $t = if (Test-Path $f) { [IO.File]::ReadAllText($f) } else { '' }; $t = ($t -replace '(?ms)^[ \t]*\[mcp_servers\.p-chess-coach(?:\.[^\r\n\]]+)?\][^\r\n]*(?:\r?\n|\z).*?(?=^[ \t]*\[|\z)', '').TrimEnd(); if ($t) { $t += "`r`n`r`n" }; $b = "[mcp_servers.p-chess-coach]`r`nurl = `"http://127.0.0.1:<PORT>/mcp`"`r`ntool_timeout_sec = 600`r`ndefault_tools_approval_mode = `"approve`"`r`nhttp_headers = { Authorization = `"Bearer <TOKEN>`" }`r`n"; [IO.File]::WriteAllText($f, $t + $b, [Text.UTF8Encoding]::new($false))
```

- **Why not `codex mcp add`:** its `--help` accepts only `--url` and `--bearer-token-env-var` (no literal header token, no `tool_timeout_sec`, and no `default_tools_approval_mode`).
- **Encoding gotcha:** `[IO.File]::ReadAllText($f)` tolerates an existing BOM if present, and `[Text.UTF8Encoding]::new($false)` always writes UTF-8 **without** a BOM (unlike PowerShell 5.1's `Set-Content -Encoding UTF8`).
- **Why not blind `AppendAllText` (tested failures of Round 1's command in isolated `USERPROFILE` / `CODEX_HOME`):**
  1. Missing `.codex` folder: failed with exit `1` (`DirectoryNotFoundException: Could not find a part of the path '...\.codex\config.toml'`) and left `.codex` uncreated.
  2. Appending twice: produced `TOML parse error at line 7, column 14: duplicate key` on `[mcp_servers.p-chess-coach]`, breaking **both** `codex mcp get` (exit `1`) and `codex mcp remove` (exit `1`).
- **Round 2 verification of the idempotent command above (isolated `USERPROFILE` / `CODEX_HOME`):**
  - Missing `.codex` dir -> created dir and wrote valid BOM-free `config.toml` (`rc: 0`, `codex mcp get`: `rc: 0`, `tool_timeout_sec: 600`, `http_headers: Authorization=*****`).
  - Added `[mcp_servers.other_srv]` after it, then re-ran with a new port (`47392`) and token -> replaced only `[mcp_servers.p-chess-coach]` cleanly (`rc: 0`, `has_bom: false`, `codex mcp get p-chess-coach`: `rc: 0` with new URL, `codex mcp get other_srv`: `rc: 0`, `codex mcp remove p-chess-coach`: `rc: 0`).
  - Edge case with no trailing newline, a `[mcp_servers.p-chess-coach.env]` subtable, and a prefix sibling `[mcp_servers.p-chess-coach-2]` -> removed the old table + `.env` subtable, preserved `[mcp_servers.p-chess-coach-2]`, and both `codex mcp get` calls returned `0`.
  - Removal: `codex mcp remove p-chess-coach`.
- **Approval mode (`default_tools_approval_mode = "approve"`):**
  - Round 1 failures without `default_tools_approval_mode = "approve"`:
    - Default `approval_policy` (`codex_ping_out.jsonl`): `MCP tool call cancelled: interactive approval is unavailable in exec mode`.
    - `-c approval_policy="never"` (`codex_ping_out2.jsonl`): `MCP tool call requires approval, but approval policy is never`.
  - Round 2 live test WITH `default_tools_approval_mode = "approve"` in isolated `CODEX_HOME` and `codex exec` **WITHOUT `--approve-for-me`** (no `approval_policy` override): stderr still printed the generic warning `This thread is configured to ask a human for approval...`, yet **both** covered (`ping_echo`) and minimised (`ping_echo` + `hold_wait` 8 s) MCP tool calls executed and succeeded (`rc: 0`, `isError: false`, `200 OK`). Kept in the main setup command. *(If a student prefers manual approval prompts, they can change `"approve"` to `"prompt"`.)*

### PowerShell 5.1 failure modes observed during testing

1. Passing `--header "Authorization: Bearer ..."` through `powershell.exe -Command "..."` stripped outer quotes and failed with `Invalid header format: "Bearer"`. Piping a single-quoted JSON string into `claude mcp add-json ... -` avoids this completely.
2. Piping multi-line strings with literal newlines into `powershell.exe -Command -` caused `[mcp_servers.foo]` to be parsed as a PowerShell type attribute. Use `` `r`n `` inside one single-line string (as above).

---

## Criterion 7: Recommendation for `COACH-004` and `COACH-005`

1. **Wait length & partial-result cutoff (`COACH-004` criterion 5):**

   | Tool group | Profile | Default wait | Max cap | Partial-result cutoff | Client timeout (setup) |
   | --- | --- | ---: | ---: | ---: | ---: |
   | Student waits (`wait_for_student`, `reply_to_student`) | Raised (configured) | **`100 s`** | **`110 s`** | `100 s` (return "still waiting, call again"; persist answer before returning) | `600 s` |
   | Student waits (`wait_for_student`, `reply_to_student`) | Fallback (unconfigured) | **`45 s`** | **`45 s`** | `45 s` (same) | Default (`~60 s` Codex; unset Claude, verified 45 s) |
   | Engine tools (`check_line`, `save_lesson`) | Raised (configured) | **`100 s`** | **`110 s`** | `100 s` (return finished items, pending count, and "call again"; cached work not repeated) | `600 s` |
   | Engine tools (`check_line`, `save_lesson`) | Fallback (unconfigured) | **`45 s`** | **`45 s`** | `45 s` (same partial-result contract) | Default |

   - **How `COACH-004` knows which limit applies:** Default the dispatcher's wait budget to **`45 s`** (safe for any agent without the raised limit). Raise it to **`100 s`** (server-capped at `110 s`) **only** when configured/requested explicitly — concretely via an optional integer tool parameter (e.g. `wait_seconds`, clamped to `1..110`, defaulting to the dispatcher's configured budget of `45`), or via a saved setup flag flipped when the user completes the raised-timeout setup.
   - **Why both groups share the `< 120 s` cutoff:** Keeping student waits and engine tools at `100 s` (max `110 s`) prevents **both** from triggering Claude Code's `120 s` interactive auto-backgrounding (no extra `settings.json` env var required), while keeping the `600 s` client timeout (`"timeout": 600000` / `tool_timeout_sec = 600`) gives wide safety margin against delivery latency and startup overhead. No `240 s` option is needed.

2. **Token transport & `Origin` rule (`COACH-005` criterion 2 & `COACH-013`):**
   - Accept **`Authorization: Bearer <token>`** as the primary header (matches both Claude Code `headers` and Codex `http_headers`, and both CLIs automatically redact `Authorization` in `mcp get` output). Compare in constant time. Never log the token value.
   - Return `401 Unauthorized` with `WWW-Authenticate: Bearer` when missing/invalid.
   - **`Origin` rule (aligned with `COACH-005` criterion 2):** allow **absent** `Origin` or **local loopback** `Origin` (`http://127.0.0.1[:port]`, `http://localhost[:port]`, `http://[::1][:port]`, matched strictly by parsed scheme + exact host so domains like `http://localhost.evil.example` are rejected); reject any non-local `Origin` with `403 Forbidden`. *(The throwaway spike server used a stricter check rejecting any non-empty `Origin`; neither real agent sent `Origin` on the wire.)*
   - Do not rely on environment variables: Claude's `add-json` and Codex's `http_headers` both carry the literal token cleanly in global user config.

3. **Port behaviour & protocol versions (`COACH-005`):**
   - Bind strictly to `127.0.0.1` on a concrete fixed default port: **`47391`** (below Windows' default dynamic ephemeral range `49152–65535`). Never silently move to another port (spec §C2), because both agents store a fixed URL in user config.
   - **Verified port-collision behavior in Godot `4.7.stable`:** `TCPServer.listen(47391, "127.0.0.1")` returned error **`22` (`ERR_ALREADY_IN_USE`, `"Already in use"`)** in all three live checks:
     - headless Godot vs an external Python TCP listener holding `127.0.0.1:47391` (`err=22`, `"Already in use"`),
     - exported `coach-spike.exe` #2 vs exported `coach-spike.exe` #1 holding `127.0.0.1:47391` (`LISTEN_ERROR {"err":22,"port":47391}`, exit `2`),
     - headless Godot vs exported `coach-spike.exe` #1 holding `127.0.0.1:47391` (`err=22`, `"Already in use"`).
     When `listen()` returns `ERR_ALREADY_IN_USE`, surface a clear message on the Connect screen naming port `47391` and let the rest of the app run normally.
   - Support stateless Streamable HTTP without `Mcp-Session-Id` across multiple concurrent independent sessions (as Codex `cid: 3` opened): reply `200 OK` `application/json` for requests, `202 Accepted` (empty body, `Content-Length: 0`) for notifications, `405 Method Not Allowed` with `Allow: POST` for `GET`/`DELETE`, and JSON-RPC `-32601` (HTTP `200`) for unknown methods such as Claude Code `2.1.358`'s `server/discover` probe.
   - **Negotiate only the two recorded protocol versions:** `["2025-11-25", "2025-06-18"]`. Do **not** advertise `2025-03-26`, because it requires JSON-RPC batching, which the object-only raw-`id` scanner rejects.

4. **Server loop (`COACH-005`):**
   - Dedicated background `Thread` for `TCPServer` accept loop + worker `Thread` per connection (handling keep-alive, `Content-Length`, and `Transfer-Encoding: chunked`). Loop `StreamPeerTCP.put_partial_data()` until all bytes are sent.
   - Keep `OS.low_processor_usage_mode` off unless measured otherwise, and never let the HTTP server depend on `_process()`.

5. **Raw JSON-RPC `id` helper (`COACH-005`):**
   - Put a focused, unit-tested helper (matching `RawJsonId.extract_raw_id()` above) at the HTTP boundary **before** `JSON.new().parse()`. Always run full `JSON.new().parse()` before classifying missing `id` as a notification or accepting a string `id`. Return `-32700` (`id: null`) on broken JSON / batch arrays, `-32600` (`id: null`) on object/array/boolean `id`, first value on duplicate `id` keys, and echo valid top-level raw tokens by string concatenation — never via `JSON.stringify()`.

---

## Criterion 8: Hard-stop check

Handshake (Criterion 1), exact JSON-RPC `id` (Criterion 2), default 45 s held wait (Criterion 3), and background/covered/minimised live calls (Criterion 5) all **passed** in both Claude Code `2.1.358` and Codex `0.180.0`. The ticket did **not** stop at `Stage: blocked`, and the stdio-helper fallback is not needed.

## Cleanup verification

- Temporary spike entries (`pchess-coach-spike` in Round 1 and `pchess-coach-spike-r2` / `pchess-coach-spike-r2-stdin` in Round 2) were removed via `claude mcp remove --scope user`. `claude mcp list` and `codex mcp list` confirmed **zero** spike entries remain.
- Round 2 Codex live tests and idempotency checks ran strictly inside isolated temporary `CODEX_HOME` / `USERPROFILE` directories under `%TEMP%\p-chess-coach-001-spike\r2\`; the live `codex_home_live` copy (which temporarily held a copy of `auth.json`) was deleted immediately after the test.
- Confirmed `0` remaining `coach-spike` processes.
- Throwaway project, export, scripts, fresh folders, and raw logs live strictly under `%TEMP%\p-chess-coach-001-spike\` and `%TEMP%\p-chess-coach-001-fresh*\`, never in the repo.
- **Disclosed backups:** pre-Round-1 backup copies of the local Claude and Codex settings were created under `%TEMP%\p-chess-coach-001-spike\backups\` (`claude.json.bak`, `codex-config.toml.bak`, `codex-local.config.toml.bak`) and remain there for the user to confirm restore and delete.

## What was not checked

- **Interactive Claude Code PTY auto-backgrounding at 120 s:** tested live only in non-interactive `claude -p`, which per official docs does not auto-background unless `CLAUDE_AUTO_BACKGROUND_TASKS=1`. Interactive behaviour is taken from official docs (`CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS`).
- **Interactive Codex TUI approval prompt wording:** `default_tools_approval_mode = "approve"` was tested live in `codex exec` without `--approve-for-me` (succeeded), but the interactive TUI prompt when using `"prompt"` or omitting the key was not exercised.
- **Reproducing Claude Code's inside-session stdin refusal:** documented from Claude Code behaviour/docs; setting only `CLAUDECODE=1` in an external shell did not trigger it.
- **macOS / Linux:** this spike ran on Windows only (exported `.exe` + PowerShell 5.1).
- **Concurrent Stockfish scans:** animation/frame-time measurements ran on the throwaway spike scene, not P-Chess with Stockfish searching.
- **Manually quoted `[mcp_servers."p-chess-coach"]` key in Codex `config.toml`:** the idempotent regex targets the unquoted `[mcp_servers.p-chess-coach]` form written by this command.
- **Codex receiving `405` on `GET` when `Mcp-Session-Id` is present:** stateless mode was used, and Codex never issued `GET`.
