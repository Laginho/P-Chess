# COACH-001: MCP Streamable HTTP connection spike

**Result: SPIKE_PASSED** (all mandatory checks passed on Windows; hard-stop Criterion 8 was not triggered).

Research date: 2026-12-31, on Windows. All experiments ran against a throwaway Godot `4.7.stable.official.5b4e0cb0f` project exported with the `Windows Desktop` release preset (`4.7.stable`, `x86_64`, `embed_pck=false`, `debug/export_console_wrapper=1`, `codesign/enable=false`) outside the repository, tested with the real `claude` and `codex` binaries installed on the machine.

Sources: live wire logs and CLI runs recorded during this spike, official CLI `--help` output, and official documentation for [Claude Code MCP](https://code.claude.com/docs) (timeouts and `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS`), [OpenAI Codex `config.toml`](https://developers.openai.com/codex) (`tool_timeout_sec`, `http_headers`, `default_tools_approval_mode`), and the [MCP Streamable HTTP transport specification](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports#streamable-http). No Plymentor source code was read (ADR 0002).

Personal paths, tokens, session/thread IDs, and unrelated MCP config entries are redacted as `<USERPROFILE>`, `<TOKEN>`, `<SESSION_ID>`, etc.

## Environment and versions

| Component | Version / Detail |
| --- | --- |
| OS | Windows (PowerShell 5.1) |
| Godot Engine & export template | `4.7.stable.official.5b4e0cb0f` (`windows_release_x86_64.exe`) |
| Throwaway server export | `coach-spike.exe` (109,160,448 B) + `coach-spike.pck` (34,748 B), outside repo |
| Claude Code | `2.1.358 (Claude Code)` (`User-Agent: claude-code/2.1.358 (sdk-cli)`) |
| Codex CLI | `codex-cli 0.180.0` (`User-Agent: codex-mcp-client/0.180.0`) |
| Bind address & security | `127.0.0.1` only; rejects non-empty `Origin` (`403`); requires `Authorization: Bearer <TOKEN>` or `X-Coach-Token: <TOKEN>` (`401`); answers `application/json`; returns `405` with `Allow: POST` for `GET`/`DELETE` |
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
| Extra non-interactive note | `claude -p` needs `--allowedTools "mcp__<name>__<tool>"` (and `--` before the prompt because `--allowedTools` is variadic). | `codex exec` rejects custom MCP tool calls unless approved (`default_tools_approval_mode = "approve"` in `config.toml` or `--approve-for-me` on the CLI). |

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
   - Note: During the 300 s raised-timeout run, Codex also opened a second connection (`cid: 3`) to re-issue `tools/list` before running `hold_wait` on `cid: 2`, confirming the server should support concurrent keep-alive connections cleanly.

### Additional HTTP security checks (raw socket probe against exported `.exe`)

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
3. Build the JSON-RPC envelope by string concatenation so `id` never passes through `JSON.stringify()`:
   ```gdscript
   "{\"jsonrpc\":\"2.0\",\"id\":" + raw_id + ",\"result\":" + result_json + "}"
   ```
   (And if `id` is absent, treat the message as a notification and return `202 Accepted` with no body.)

Note: Both real agents also rely on exact integer/string `id` tokens (`"server-discover-probe-1"`, `0`, `1`, `2`), and all were echoed verbatim on the wire.

### Wire verification against exported `.exe` (8 / 8 exact)

Every case below returned `HTTP/1.1 200 OK` with exact byte-for-byte `"id"` match (no `1.0`, no `9007199254740992`):

- `1` -> `"id":1,`
- `0` -> `"id":0,`
- `9007199254740993` -> `"id":9007199254740993,`
- `-9007199254740993` -> `"id":-9007199254740993,`
- `"req-1"` -> `"id":"req-1",`
- `"a\"b"` -> `"id":"a\"b",`
- `{"params":{"id":999},"id":42}` -> `"id":42,`
- `null` -> `"id":null,`

---

## Criterion 3: Real held waits (45 s default and 300 s raised)

Every wait below was a real silent HTTP hold (no SSE, no `notifications/progress`, returning plain `application/json` when the timer elapsed).

| Agent | Setting | Requested wait | Measured `waited_ms` | Total CLI elapsed | Exit | Wire behaviour |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Claude Code `2.1.358` | Default (no `timeout`) | 45 s | `45,000` | `61,466 ms` | `0` | Kept `cid: 2` open; debug logged `still running (30s elapsed)` then `completed successfully in 45s` |
| Codex `0.180.0` | Default (no `tool_timeout_sec`) | 45 s | `45,000` | `57,865 ms` | `0` | Kept `cid: 2` open; completed normally |
| Claude Code `2.1.358` | `"timeout": 600000` (ms) in `~/.claude.json` | 300 s | `300,000` | `310,983 ms` | `0` | Debug confirmed `"timeoutMs":600000` (connection timeout stayed `30000ms`); logged `still running` every 30 s up to `270s`, then `completed successfully in 5m 0s`; connection closed cleanly after `309s` |
| Codex `0.180.0` | `tool_timeout_sec = 600` in `~/.codex/config.toml` | 300 s | `300,001` | `312,223 ms` | `0` | Kept `cid: 2` open the full 300 s (`HOLD_START` `10045` -> `HOLD_END` `310046`), returned `200 OK` |

### How the raised limit is configured

- **Claude Code:** set `"timeout": 600000` (milliseconds) in the server's JSON entry via `claude mcp add-json --scope user <name> -` (single command; confirmed in debug log as `"timeoutMs":600000`, while other HTTP servers stayed at `"timeoutMs":60000`). The startup/connection timeout stayed `30000ms`.
- **Codex:** set `tool_timeout_sec = 600` (seconds) under `[mcp_servers.<name>]` in `%USERPROFILE%\.codex\config.toml`. `codex mcp add` has no flag for either `tool_timeout_sec` or a literal header token (only `--bearer-token-env-var`).

### What Claude Code does after 2 minutes (120 s)

- **Tested live (`claude -p`, non-interactive stream-json mode):** With `"timeout": 600000`, Claude Code `2.1.358` did **not** move the call to a background task at 120 s. It logged `Tool 'hold_wait' still running (120s elapsed)`, kept the single TCP connection open in the foreground, and delivered the tool result synchronously at `300 s` (`num_turns: 3`: `ToolSearch` -> `hold_wait` -> final answer; `result: success`).
- **Official docs (interactive terminal mode — not PTY-automated in this spike):** In interactive sessions, Claude Code automatically moves any main-conversation MCP tool call running past `120000` ms (2 minutes) to a background task, keeps the terminal usable, and delivers the result back to Claude once the call finishes. The threshold is controlled by `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS` (default `120000`; `0` turns automatic backgrounding off in interactive sessions, since Claude Code v2.1.212). A separate variable, `CLAUDE_CODE_DISABLE_MCP_TASK_BACKGROUND=1` (since v2.1.304/v2.1.319), forces waiting on MCP task-protocol jobs.
- **Does it break a lesson wait?** Even if backgrounded in an interactive session, the server finishes the HTTP call and the result is delivered later, and answers are persisted before delivery (spec §C4). However, to keep the student's guided reply loop completely synchronous without requiring an extra `settings.json` env var, keeping each `wait_for_student` / `reply_to_student` call under 2 minutes (recommended: **90–110 s**) avoids triggering interactive auto-backgrounding altogether while the raised `600 s` limit protects slow engine checks (`save_lesson`, `check_line`).

---

## Criterion 4: Smooth animation during held calls and large responses

Measured on the exported Windows build (`1280x800`, rotating bar + orbiting marker drawn in `_draw()`, `server_mode = thread`, default `OS.low_processor_usage_mode = false`). Frame gaps are wall-clock microsecond deltas (`Time.get_ticks_usec()`) inside `_process()`.

| Isolated benchmark phase (`anim_thread.json`) | Samples | Avg frame (ms) | p95 (ms) | p99 (ms) | Worst frame (ms) | Frames/s (last s) | HTTP latency (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle baseline (8 s) | 3,600 (ring cap) | 0.27 | 0.41 | 0.50 | **7.17** | 3,841 | — |
| During 10 s held call (`active_holds = 1`) | 3,600 (ring cap) | 0.25 | 0.30 | 0.37 | **6.90** | 4,035 | 10,032.30 |
| 5 back-to-back large JSON responses (313–523 KB) | 2,996 | 0.25 | 0.31 | 0.40 | **5.85** | 4,029 | 23.96–35.54 |

Exact large-response sizes verified valid JSON: `313,374 B` (`30.47 ms`), `365,598 B` (`32.30 ms`), `470,571 B` (`23.96 ms`), `522,736 B` (`31.63 ms`), `522,736 B` (`35.54 ms`).

*Secondary observation during concurrent agent runs:* When both `claude` and `codex` CLIs ran simultaneously alongside uncapped Godot windows on the same PC, worst OS scheduling frame gaps were `26.74 ms` (Claude 300 s run, 617–2,597 fps), `27.21 ms` (Codex 300 s run, 484–3,901 fps), `34.14 ms` (Codex 45 s run), and one `84.68 ms` spike (Claude 45 s run at `t = 19.98 s`, coinciding with Codex launching). The isolated benchmark shows the HTTP worker thread and ~523 KB writes add effectively zero main-thread stutter (`<= 6.90 ms` worst).

---

## Criterion 5: Background, covered, and minimised window

Tested against the real exported Windows build (`--position 3000,3000`) using Win32 `SetForegroundWindow(shell)` for unfocused/background, a topmost Windows Forms window covering the exact Godot window rect for fully covered, and `ShowWindow(hwnd, SW_MINIMIZE)` (verified via `IsIconic == true` and Godot `window_mode == 1`) for minimised.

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

Both commands were executed via `powershell.exe -NoProfile -ExecutionPolicy Bypass -File` from a fresh unrelated directory (`%TEMP%\p-chess-coach-001-fresh`), then verified against a second fresh unrelated directory (`%TEMP%\p-chess-coach-001-fresh-verify`) with real MCP tool calls.

### Claude Code `2.1.358` — single command

```powershell
'{"type":"http","url":"http://127.0.0.1:<PORT>/mcp","headers":{"Authorization":"Bearer <TOKEN>"},"timeout":600000}' | claude mcp add-json --scope user p-chess-coach -
```

- Why stdin (`-`) instead of inline JSON: PowerShell 5.1 strips/mangles inner double quotes passed as command-line arguments to native `.exe`s. Piping a single-quoted JSON string to `-` avoided every quoting issue and exited `0`.
- Verified result in `%USERPROFILE%\.claude.json`: wrote `type: "http"`, `url`, `headers.Authorization`, and `"timeout": 600000` under top-level `mcpServers` (user scope, available in every folder, including an untrusted fresh folder).
- Removal: `claude mcp remove --scope user p-chess-coach`.
- Note: `claude mcp add --scope user --transport http ... --header "Authorization: Bearer <TOKEN>"` also works (tested in the 45 s default run), but does not set `"timeout"`.

### Codex `0.180.0` — single command (no env var required)

```powershell
[IO.File]::AppendAllText("$env:USERPROFILE\.codex\config.toml", "`r`n[mcp_servers.p-chess-coach]`r`nurl = `"http://127.0.0.1:<PORT>/mcp`"`r`ntool_timeout_sec = 600`r`nhttp_headers = { Authorization = `"Bearer <TOKEN>`" }`r`n", [Text.UTF8Encoding]::new($false))
```

- Why not `codex mcp add`: its `--help` accepts only `--url` and `--bearer-token-env-var` (no literal header token and no `tool_timeout_sec`).
- Encoding gotcha: always use `[Text.UTF8Encoding]::new($false)` (**no UTF-8 BOM**), not PowerShell 5.1's `Set-Content -Encoding UTF8` (which writes a BOM).
- Verified with `codex mcp get` from a second fresh directory: showed `transport: streamable_http`, `url`, `http_headers: Authorization=*****`, and completed a real 300 s tool call.
- Removal: `codex mcp remove p-chess-coach` (or delete the `[mcp_servers.p-chess-coach]` table).
- Shortest optional improvement for `COACH-013`: if `%USERPROFILE%\.codex` might not exist yet on a clean machine, prefix `New-Item -ItemType Directory -Force "$env:USERPROFILE\.codex" | Out-Null; `, and warn the student not to paste the snippet twice (or have the connect screen replace an existing `[mcp_servers.p-chess-coach]` block / provide a two-step command if they prefer editing `config.toml`). Also note Codex prompts for tool approval unless the user approves or adds `default_tools_approval_mode = "approve"` under `[mcp_servers.p-chess-coach]`.

### PowerShell 5.1 failure modes observed during testing

1. Passing `--header "Authorization: Bearer ..."` through `powershell.exe -Command "..."` stripped outer quotes and failed with `Invalid header format: "Bearer"`. Piping a single-quoted JSON string into `claude mcp add-json ... -` avoids this completely.
2. Piping multi-line strings with literal newlines into `powershell.exe -Command -` caused `[mcp_servers.foo]` to be parsed as a PowerShell type attribute. Use `` `r`n `` inside one single-line string (as above).

---

## Criterion 7: Recommendation for `COACH-004` and `COACH-005`

1. **Wait length (`COACH-004`):**
   - Keep `wait_for_student` and `reply_to_student` default timeout at **90–110 seconds** (e.g., **100 s**), with a server-side cap. That cuts empty model turns in half compared with 45 s while staying safely under Claude Code's 2-minute interactive auto-background threshold (`120000 ms`), so the lesson loop stays synchronous with no extra env var needed.
   - Still keep the raised **600 s** client timeout in the setup commands (`"timeout": 600000` / `tool_timeout_sec = 600`) so multi-position `check_line` / `save_lesson` calls complete in a single call, and allow an optional longer wait parameter (up to e.g. `240 s`) when a client opts in.
   - Still persist every student answer before returning it (spec §C4) so a closed connection or user cancellation never loses work.
2. **Token transport (`COACH-005` & `COACH-013`):**
   - Accept **`Authorization: Bearer <token>`** as the primary header (matches both Claude Code `headers` and Codex `http_headers`, and both CLIs automatically redact `Authorization` in `mcp get` output). Compare in constant time. Never log the token value.
   - Return `401 Unauthorized` with `WWW-Authenticate: Bearer` when missing/invalid, and `403 Forbidden` whenever a non-empty `Origin` header is present (neither agent sends `Origin`).
   - Do not rely on environment variables: Claude's `add-json` and Codex's `http_headers` both carry the literal token cleanly in global user config.
3. **Port behaviour (`COACH-005`):**
   - Bind strictly to `127.0.0.1` on a fixed default port (never silently move to another port — spec §C2), because both agents store a fixed URL in user config. If `TCPServer.listen()` fails (port taken), surface a clear message on the Connect screen showing the port number.
   - Support stateless Streamable HTTP without `Mcp-Session-Id`: reply `200 OK` `application/json` for requests, `202 Accepted` (empty body, `Content-Length: 0`) for notifications, `405 Method Not Allowed` with `Allow: POST` for `GET`/`DELETE`, and JSON-RPC `-32601` (HTTP `200`) for unknown methods such as Claude Code `2.1.358`'s `server/discover` probe. Negotiate `protocolVersion` against at least `["2025-11-25", "2025-06-18", "2025-03-26"]`.
4. **Server loop (`COACH-005`):**
   - Dedicated background `Thread` for `TCPServer` accept loop + worker `Thread` per connection (handling keep-alive, `Content-Length`, and `Transfer-Encoding: chunked`). Loop `StreamPeerTCP.put_partial_data()` until all bytes are sent.
   - Keep `OS.low_processor_usage_mode` off unless measured otherwise, and never let the HTTP server depend on `_process()`.
5. **Raw JSON-RPC `id` helper (`COACH-005`):**
   - Put a focused, unit-tested helper (matching `RawJsonId.extract_raw_id()` above) at the HTTP boundary **before** `JSON.new().parse()`. Echo the exact top-level raw token (`1`, `0`, `9007199254740993`, `"req-1"`, `"a\"b"`, `null`) by string concatenation, never via `JSON.stringify()`.

---

## Criterion 8: Hard-stop check

Handshake (Criterion 1), exact JSON-RPC `id` (Criterion 2), default 45 s held wait (Criterion 3), and background/covered/minimised calls (Criterion 5) all **passed** in both Claude Code `2.1.358` and Codex `0.180.0`. The ticket did **not** stop at `Stage: blocked`, and the stdio-helper fallback is not needed.

## Cleanup verification

- `claude mcp remove --scope user pchess-coach-spike` removed the test entry. Diff against pre-spike backup confirmed `top_added=[]`, `top_removed=[]`, `mcp_added=[]`, `mcp_removed=[]`, `mcpServers exact match backup: True`, and `project mcpServers mismatched vs backup: 0`. Confirmed clean with `claude mcp list`.
- Codex `config.toml` was restored byte-identically from backup (matching SHA-256) and confirmed clean with `codex mcp list`.
- Confirmed `0` remaining `coach-spike` processes.
- Throwaway project, export, scripts, fresh folders, and raw logs live strictly under `%TEMP%\p-chess-coach-001-spike\` and `%TEMP%\p-chess-coach-001-fresh*\`, never in the repo.

## What was not checked

- **Interactive Claude Code PTY auto-backgrounding at 120 s:** tested live in `claude -p` (stayed foreground for 300 s); interactive terminal behavior was taken from official Claude Code docs (`CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS`).
- **Codex interactive TUI approval prompt UX:** tested in `codex exec` with `--approve-for-me`; interactive approval prompt wording and `default_tools_approval_mode = "approve"` in `config.toml` were not exercised interactively.
- **macOS / Linux:** this spike ran on Windows only (exported `.exe` + PowerShell 5.1).
- **Concurrent Stockfish scans:** animation/frame-time measurements ran on the throwaway spike scene, not P-Chess with Stockfish searching.
- **Fresh machine without `%USERPROFILE%\.codex\` directory** or existing duplicate `[mcp_servers.p-chess-coach]` entry.
- **Codex receiving `405` on `GET` when `Mcp-Session-Id` is present:** stateless mode was used, and Codex never issued `GET`.
