---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "The ways pi-coding-agent can interact with a given LLM, with Inkling 2 Mini as the running example"
slug: "07Xj8x-Pi-Coding-Agent-LLM-Interactions"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-18
zuid: 07Xj8xPyVt5ConhhFAT0Pp
---

# Pi Coding Agent LLM Interactions

## A: Overview

`pi-coding-agent` (the `pi` CLI) is a coding agent harness. It is not an LLM by itself; it is a loop that can talk to any LLM through one of several wire protocols, driven by one of several runtime modes. Today's running example is **Inkling 2 Mini**, served locally by the `omlx-m5` provider (local network) over `openai-completions` — the same provider entry also lists classifier and chat variants of Qwen/Gemma models. This document covers every way pi can interact with a given LLM, using that model as the anchor case.

The stack, bottom to top:

- A1: **Model identity** — which model, on which provider, with which capabilities (context window, max tokens, reasoning, cost).
- A2: **Wire API** — which of pi's `api` protocols pi speaks to the endpoint.
- A3: **Provider** — which endpoint, credentials, and catalog the model comes from.
- A4: **Request options** — thinking level, tool choice, sampling parameters, strictness, session identity.
- A5: **Stream** — how the reply arrives (streamed events, or a completed message).
- A6: **Runtime mode** — interactive TUI, print, RPC, or JSON event stream, plus the agent loop that drives the turns.

## B: Chat: streaming or complete

Every chat interaction goes through pi-ai's `streamSimple` (default, installed by the SDK as the agent loop's `streamFn`) or the lower-level `stream`. Both return an `AssistantMessageEventStream`: a `start`/`text_delta`/`thinking_delta`/`toolcall_*`/`done`/`error` event sequence plus a `.result()` promise.

- B1: **Streaming**: events are pushed as they arrive; the TUI renders them live, and tool calls are parsed incrementally (`StreamingJsonParser`, `ToolCallArgumentsStream`).
- B2: **Complete**: `.result()` / `completeSimple()` / `complete()` await the same stream and return the final `AssistantMessage`. The SDK/programmatic API in `models.ts` uses this; print mode and the TUI both consume the stream through `session.prompt()` and event subscription.

## C: Wire protocols pi speaks

The `api` value selects the wire protocol. The 11 chat protocols:

| `api` | Wire format | Notes |
|---|---|---|
| `openai-completions` | `POST {baseUrl}/chat/completions` (OpenAI Chat Completions) | Most compatible; any OpenAI-compatible server (oMLX, Ollama, LM Studio, vLLM). **Inkling 2 Mini today**. |
| `openai-responses` | OpenAI Responses API | The current OpenAI chat protocol. |
| `azure-openai-responses` | Azure OpenAI Responses | Azure-flavored Responses. |
| `openai-codex-responses` | Responses over HTTP, with optional WebSocket | OpenAI Codex; carries `websocket_connection_limit_reached` handling. |
| `anthropic-messages` | Anthropic Messages | `POST /v1/messages`; strict tool limits, thinking blocks, cache retention. |
| `bedrock-converse-stream` | AWS Bedrock Converse Stream | AWS IAM credentials; `ConverseStream`. |
| `google-generative-ai` | Google Generative AI | `generateContent` / streaming. |
| `google-vertex` | Google Vertex AI | Vertex-flavored Google protocol. |
| `google-interactions` | Google Interactions | The newer Google protocol. |
| `mistral-conversations` | Mistral Conversations | Mistral wire format. |
| `pi-messages` | pi's own protocol | One POST of `{model, context, options}` to `<baseUrl>/messages`, then an SSE stream of serialized assistant-message events with a terminal `done`/`error`. Spoken by the Radius gateway; any backend implementing it can be used via a custom `models.json` provider. |

All of these are chat (`type: "chat"`) protocols: the model receives a `Context` (system prompt + transcript) and returns assistant content (text, thinking, tool calls). A model may carry an `api` override; the provider's `api` is the default.

## D: Tool use (function calling)

Chat models are called with tools declared as JSON schema (`toToolDeclaration`). pi supports:

- D1: **Declared tools** — the model sees tool descriptions and call schemas and returns tool-call blocks; the agent executes them and replays the results as a transcript.
- D2: **Strict / structured output** — `constrained-sampling.ts` makes schemas strict-safe; unsupported keywords are rejected or dropped, and Anthropic/Bedrock fallback logic (`strict-tool-limits.ts`) degrades a session's strict tools when the provider rejects too many.
- D3: **Grammar-constrained arguments** — `openai-completions` supports `grammar`-constrained tool input (e.g. JSON-schema-constrained generation).
- D4: **Tool choice** — the core `ToolChoice` is `auto` / `none` (`types.ts:142`). Providers extend it: Anthropic adds `any` and `{ type: "tool", name }` (`anthropic-messages.ts:527`); `pi-messages` adds `required` and `{ type: "function", function: { name } }` (`pi-messages.ts:38`).
- D5: **Tool-call arguments streamed incrementally** and parsed leniently as they arrive.

Tool results come back as `toolResult` messages and are appended to the transcript, which is what the next request sends.

## E: Reasoning / thinking levels

For reasoning-capable models, pi sends a thinking level: `minimal` / `low` / `medium` / `high`, plus opt-in `xhigh` / `max` when the model maps them to a string. `off` is the floor (`packages/ai/src/models.ts:1355`, `:1363`). Each level is mapped per provider. The wire format varies:

- E1: OpenAI-compatible servers: `reasoning_effort` (or none, when `compat.supportsReasoningEffort` is false — Inkling 2 Mini's compat flag, so pi sends no reasoning effort).
- E2: Token-budget providers (`thinkingBudgets`, `thinkingTokenBudgetField`).
- E3: Anthropic: `thinking` blocks with `display` settings.
- E4: Chat-template servers: `chatTemplateKwargs`, applied as `chat_template_kwargs` on the openai-completions wire (e.g. `enable_thinking: false`, set in the local Gemma chat entry's `compat.chatTemplateKwargs` in the provider config).
- E5: Replay metadata: thinking signatures are round-tripped on the next request (`thinkingSignature`). For OpenAI-compatible servers this carries `reasoning_details` and `reasoning_opaque` (`packages/ai/src/api/openai-completions.ts:240-252`), so the model sees its prior reasoning without re-sending it as prose.

Inkling 2 Mini is configured `reasoning: true`, so the agent loop passes a thinking level even though the server does not accept `reasoning_effort` — pi clamps to what the wire supports.

## F: Non-chat model types: classifier and image

A `models.json` model may carry `type: "classifier"` or `type: "image"` instead of chat. pi interacts with them as dedicated protocols:

### FA: Classifier (decisions)

| `api` | Backend | Wire |
|---|---|---|
| `openai-decisions` | OpenAI-compatible decision server | `POST /v1/decisions` with `{ model, input, questions }` |
| `pi-decision` | pi's own decision protocol | `POST <baseUrl>/decision` with `{ model, context, options: { sessionId? } }`; `200 OK` returns `{ answers, usage?, responseId? }` |
| `typesafe-system-one` | Typesafe System One | System One transport: `POST` with the shared wire payload |
| `cloudflare-workers-ai-system-one` | Cloudflare Workers AI System One | System One transport on the Workers AI REST endpoint |
| `llama-cpp-classify` | llama.cpp `llama-server` | Not a decision endpoint: each question becomes one chat prompt and the answer is a softmax over label-token log-probabilities (`/tokenize`, `/apply-template`, `/completion`) |

A classifier answers typed questions about JSON state (and sometimes images). It is not a chat model: pi sends `ClassifierContext` (questions + state) and reads `ClassifierResult` (`answers` by question ID). Inkling's provider entry carries `mlx-community/Qwen3.5-4B-MLX-4bit` and `gemma-4-e4b-it-OptiQ-4bit` as `type: "classifier"` with `api: "openai-decisions"`.

### FB: Image

| `api` | Backend | Wire |
|---|---|---|
| `pi-image` | pi's own image protocol | `POST <baseUrl>/image` with `{ model, context, options: { aspectRatio?, size?, sessionId?, metadata? } }`; `200 OK` returns `{ output, usage?, responseId? }` |
| `openrouter-images` | OpenRouter images | OpenRouter image generation |
| `openrouter-chat-images` | OpenRouter chat | Chat-style image output |

## G: Codemode: the LLM writes code that runs against the tools

With the `codemode` tool enabled, the model does not call tools directly. Instead it writes a **JavaScript script** (QuickJS sandbox, no Node/filesystem/network) that calls `tools.<name>(args)`, `models.classify(...)` / `models.generateImages(...)`, `api(...)` / `describeTool(...)` for discovery, `store(...)` / `load(...)` for small JSON state, and `image(...)` for outputs. Only the script's output reaches the model — so it can parallelize calls and filter large results before the model sees them.

This is a distinct interaction mode: the model's "response" is code, not a message. Enabled via settings (`codemode.mode`, `codemode.inlineBudget`); scripts run in the sandbox via `InlineCodemodeSandbox`, a worker-thread `CodemodeSandbox`, or a `RemoteCodemodeSandbox` (over a `CodemodeRemote` RPC), with a hard `timeout_ms` and an `max_output_tokens` budget.

## H: The pi-messages protocol and the Radius gateway

The Radius gateway is pi's own backend: `pi-messages` (chat), `pi-decision` (classifier), `pi-image` (image). A model with `api: "pi-messages"` sends one POST of `{model, context, options}` to `<baseUrl>/messages` and streams an SSE event log; it can also carry a server-side message rewrite (e.g. a gateway policy) whose impact pi surfaces (`PiMessagesRewriteImpact`: token/message count changes, system-prompt changes). The `Radius` provider refresh-catalogs models from the gateway and reports billing pools (`x-radius-credit-pool`: `plan` vs `payg`) via `handleRadiusBillingResponse`.

Any backend implementing pi-messages can be used by pointing a `models.json` custom provider at it.

## I: Auth and credentials

Before any request, pi-ai's `resolveProviderAuth` resolves auth for the provider:

- I1: **API key** — stored in `auth.json` (`~/.pi/agent/auth.json`), from an environment variable (`apiKey` in the provider entry, or provider-specific env such as `OPENAI_API_KEY`), or from a custom command. The Inkling provider's entry carries a plain-text `apiKey` in `models.json` — provider-scoped.
- I2: **OAuth** — stored as a canonical `OAuthCredential` (`refresh`/`access`/`expires`), refreshed on expiry inside the credential store's `modify` (serialized per provider).
- I3: **Keyless local** — `baseUrl` with an empty or missing key (`lmstudio`/`ollama` entries use a placeholder key).
- I4: **Env / provider-scoped values** — `env` (e.g. Cloudflare account/gateway ids) resolved from the credential.

The result is a `ModelAuth` (`apiKey`, `headers`, `baseUrl`) plus provider-scoped `env`. The `models.json` custom provider is the simplest form; pi also supports `authHeader` and `headers` overrides.

## J: Runtime modes (how pi is driven)

The same model, same API, same loop — the driving harness differs:

| Mode | How | When |
|---|---|---|
| **Interactive TUI** | Full-screen interactive session with streaming render, tool calls, session persistence | Default, TTY stdin/stdout |
| **Print** | One-shot prompt, output to stdout, exits | Non-TTY, `--print`, piped stdin |
| **JSON event** | `--mode json`: a print-mode variant (`modes/print-mode.ts`), events streamed as JSON lines | Scripts/CI |
| **RPC** | `--mode rpc`, JSON on stdin/stdout | Embedded by other applications |

All modes run the same agent loop (`agentLoop` in `pi-agent-core`) with `streamSimple` as the default `streamFn` (installed by `core/sdk.ts`). The loop supports **steering** and **follow-up** messages (queued mid-turn), **auto-retry** on provider errors, **compaction** (summarizing old transcript to fit the context window — disabled in this session's settings), and **session persistence** (the `.jsonl` transcript the LLM call replays).

### JA: Turn cycle (verified in source)

`runLoop` in `lab/pi/packages/agent/src/agent-loop.ts` (line 172, called by `runAgentLoop` at line 111) runs one turn per model call:

- JA1: `prepareNextTurn` (may swap model or thinking level, or compact), then poll steering messages.
- JA2: Append queued steering or prepared messages to the context.
- JA3: `prepareRequest` (may replace context, model, or thinking level).
- JA4: `streamAssistantResponse`: `transformContext` → `convertToLlm` → resolve API key via `getApiKey` → `streamFn(model, normalizedContext, options)`. Partial events update the last context entry and emit `message_update`.
- JA5: Stop reason `error` or `aborted` ends the run. Stop reason `length` (output token limit) fails every tool call in that message with a "re-issue with complete arguments" error, because arguments may be truncated. Otherwise `executeToolCalls` runs.
- JA6: `finishTurn`, `turn_end`, poll steering. Loop while tool calls or steering remain; then poll follow-ups, which start another outer iteration; otherwise `agent_end`.

### JB: Tool batch execution (verified in source)

- JB1: Default mode is **parallel** (`lab/pi/packages/agent/src/agent.ts:266`).
- JB2: The batch runs **sequentially** if `config.toolExecution === "sequential"`, or if any called tool declares `executionMode: "sequential"`.
- JB3: Parallel: each call is prepared in order and emits `tool_execution_start`; execution runs concurrently; finalization is awaited with `Promise.all` and `toolResult` messages are appended in the original call order, so the transcript order is deterministic.
- JB4: Tool errors are returned to the model as error results, not thrown.

### JC: Mid-run input and retry (verified in source)

- JC1: `steer()` (`lab/pi/packages/coding-agent/src/core/agent-session.ts:2483`) is delivered after the current turn's tool calls, before the next model call. `followUp()` (`agent-session.ts:2499`) is delivered only when the agent would otherwise stop.
- JC2: Session-level auto-retry (`agent-session.ts:4050-4080`): checks `settings.maxRetries`, waits `retryDelayMs(...)` (abortable), emits `auto_retry_start`, and omits the failed attempt from model-visible history while keeping it in raw history.
- JC3: Provider-level retry: the Anthropic adapter disables SDK retries (`maxRetries: 0`) and wraps the request in `retryProviderRequest` (`lab/pi/packages/ai/src/api/anthropic-messages.ts:782`).

## K: RPC mode: the programmatic surface

`--mode rpc` is the deepest programmatic way to interact with the LLM. Commands arrive as JSON on stdin; events and responses go to stdout. Commands include:

- K1: Prompting: `prompt`, `steer`, `follow_up`, `abort`, `clear_queue`, `new_session`
- K2: Model: `set_model`, `cycle_model`, `get_available_models`
- K3: Thinking: `set_thinking_level`, `cycle_thinking_level`, `get_available_thinking_levels`
- K4: Compaction/retry: `compact`, `set_auto_compaction`, `set_auto_retry`, `abort_retry`
- K5: Session: `get_state`, `get_session_stats`, `export_html`, `switch_session`, `fork`, `clone`, `get_fork_messages`, `get_entries`, `get_tree`, `get_last_assistant_text`, `set_session_name`, `get_messages`, `get_commands`
- K6: Bash: `bash`, `abort_bash`

Each command carries an `id` for correlation; responses are `{ type: "response", command, success, data?/error? }`.

## L: Context management and retry

Between requests, pi transforms the transcript for the wire:

- L1: **Compaction** — old messages are summarized into a compaction summary entry; the wire transcript then fits the context window.
- L2: **Overflow detection** — `packages/ai/src/utils/overflow.ts` (`isContextOverflow`, `getOverflowPatterns`) only detects context-overflow errors from provider messages. It does not truncate. Truncation and summarization are done by compaction.
- L3: **Thinking replay** — prior thinking blocks are replayed with signatures, so the model's own reasoning continues across turns.
- L4: **Retry** — provider requests retry transient failures (`utils/retry.ts`, `provider-retry.ts`).

## M: Evals

The `pi-evals` package drives the same agent loop in Docker with task plans, `--provider`/`--model` selection, and runs per variant (default 1, `packages/evals/src/cli.ts:80`), producing a comparison report (`report.ts`). This is a way to interact with a model for measurement, not for coding.

## N: MCP and extensions

pi exposes tools from MCP servers (`core/mcp-servers.ts`) and TypeScript extensions (`core/extensions/`). Tools the model calls may be built-in (`read`, `bash`, `edit`, `write`, `grep`, `find`, `ls`), MCP tools, or extension tools. The model is unaware of the distinction — it sees the same tool-call schema; the executing host differs.

## O: The Inkling 2 Mini anchor case

Today, pi interacts with Inkling 2 Mini exactly as:

- O1: **Provider**: `omlx-m5` (local network)
- O2: **API**: `openai-completions` → `POST /v1/chat/completions`.
- O3: **Model**: `audiohacking/inkling-2-Mini-pi-oQ4e-mtp` — `contextWindow 300000`, `maxTokens 65536`, `reasoning: true`, `input ["text", "image"]`, `compat: { supportsDeveloperRole: false, supportsReasoningEffort: false }`.
- O4: **Invocation**: the agent loop streams via `streamSimple`; with `supportsDeveloperRole: false` the system prompt is sent as a `system` message; with `supportsReasoningEffort: false` no `reasoning_effort` is sent even though the model is `reasoning: true`.
- O6: **Runtime**: interactive TUI (TTY), with tools `read`, `bash`, `edit`, `write`, `grep`, `find`, `ls`, and an extension (`~/dev/iapapo/pi/extensions/summary.ts`).
- O6: **Session**: the transcript lives in the `.jsonl` session file; `PI_SESSION_FILE` is set by the harness.

The same model can be driven through any of the other ways above: print mode, RPC mode, `openai-completions` non-streaming, codemode, or as a non-chat classifier (the provider already lists Qwen/Gemma classifiers alongside it).

## Z: End Matter

End Matter holds References and Design Review.

### ZA: References

- ZA1: `lab/pi/packages/ai/src/types.ts` — `KnownApi`, `KnownProvider`, `KnownImageApi`, `KnownClassifierApi`
- ZA2: `lab/pi/packages/ai/src/api/` — per-protocol implementations
- ZA3: `lab/pi/packages/ai/src/models.ts` — `Models`, `streamSimple`/`completeSimple`, auth application
- ZA4: `lab/pi/packages/agent/src/agent-loop.ts` — the agent loop
- ZA5: `lab/pi/packages/agent/src/agent.ts` — default `toolExecution` mode
- ZA6: `lab/pi/packages/coding-agent/src/core/agent-session.ts` — steer/follow-up queues, auto-retry
- ZA7: `lab/pi/packages/ai/src/api/anthropic-messages.ts` — provider-level retry
- ZA8: `lab/pi/packages/coding-agent/src/modes/` — interactive / print / rpc / json
- ZA9: `lab/pi/packages/coding-agent/src/core/sdk.ts` — `streamSimple` install, `setDefaultStreamFn`
- ZA10: `lab/pi/packages/codemode/src/` — the codemode sandbox
- ZA11: `~/.pi/agent/models.json` — the custom-provider config that hosts Inkling 2 Mini

### ZB: Design Review

#### ZBA: Inkling Review

Review of this document against the pi source (2026-12-18, second pass). Status per section — ✅ approved; every ❌ marker from the first pass was verified against the source in the second pass (line-by-line for C/D/E/F/G/I/J/L/M/N, plus the `models.json`/`settings.json` anchor-case claims).

- **ZBA1: A: Overview** ✅ approved. Framing only; no source check of its own, but every stack layer it names is verified in C/D/E/F/G/I/J/L/M/N.
- **ZBA2: B: Chat** ✅ approved.
- **ZBA3: C: Wire protocols** ✅ approved. All 11 chat `api` values confirmed in `types.ts` (lines 68–78); secondary rows read line-by-line: openai-responses/azure-openai-responses (OpenAI Responses wire), openai-codex-responses (HTTP + optional WebSocket, `websocket_connection_limit_reached` handling, `openai-codex-responses.ts:56,753`), anthropic-messages (Anthropic beta messages), bedrock-converse-stream (`ConverseStreamCommand`), google-generative-ai/google-vertex (`generateContentStream`), google-interactions (`POST <baseUrl>/interactions:createPerUserQuota`), mistral-conversations (`v1/chat/completions`), pi-messages.
- **ZBA4: D: Tool use** ✅ approved. D1 declared tools (`toToolDeclaration`, `utils/transcript.ts:123`), D2 strict/structured output (`constrained-sampling.ts` strict-safe schemas; `strict-tool-limits.ts` degrades strict→prefer on Anthropic/Bedrock rejection) and D5 lenient incremental parsing (`StreamingJsonParser`/`ToolCallArgumentsStream`, `utils/streaming-json.ts:109,452`) read line-by-line; D3/D4 verified in the first pass.
- **ZBA5: E: Reasoning / thinking** ✅ approved. E2 token budgets (`thinkingBudgets`, `types.ts:410`; `thinkingTokenBudgetField` for vLLM/Qwen/DashScope/SGLang/llama.cpp, `compat-schema.ts:24,305`) and E3 Anthropic thinking blocks (`thinkingEnabled`/`thinkingBudgetTokens`/`thinkingDisplay`, adaptive vs budget-based, `anthropic-messages.ts:476-514`) read line-by-line; E1/E4/E5 verified in the first pass.
- **ZBA6: F: Classifier and image** ✅ approved. System-one transport internals read: `typesafe-system-one.ts` (POST `<baseUrl>/systemone`, assets, opt-in header) and `cloudflare-workers-ai-system-one.ts` (POST `run`, `{model, input}`, result unwrapping) both delegate to shared `classifySystemOne`. `openai-decisions` (POST `/decisions`, `{model, input, questions}`), `pi-decision` (POST `<baseUrl>/decision`, `{model, context, options:{sessionId?}}`) and `llama-cpp-classify` (`/tokenize`, `/apply-template`, `/completion`, softmax) confirmed. Classifier model names verified in `~/.pi/agent/models.json` (Qwen3.5 + Gemma 4 OptiQ, both `type: classifier`, `api: openai-decisions`).
- **ZBA7: G: Codemode** ✅ approved. Read in the repo: `tools.<name>`, `api()`/`describeTool()`, `store()`/`load()`, `image()`, `console.log()`, `exit()`, `// @options` (`max_output_tokens`/`timeout_ms`, `source.ts`); `InlineCodemodeSandbox`, `CodemodeSandbox` (worker thread + QuickJS), `RemoteCodemodeSandbox`; settings `codemode.mode` (on/only) and `codemode.inlineBudget`. One nuance: the `models.classify(...)`/`models.generateImages(...)` globals are host-appended grouped globals (`globalsJson` in `prelude-source.ts`; `discovery.ts:66`), not built into the codemode package itself — the doc's phrasing is accurate; the global is host-wired.
- **ZBA8: H: pi-messages / Radius** ✅ approved.
- **ZBA9: I: Auth and credentials** ✅ approved. `resolveProviderAuth` (`auth/resolve.ts:33`) read: stored credential wins, OAuth refresh serialized per provider via `credentials.modify` with double-checked re-check under the lock (5-minute minimum validity, 15s refresh timeout, persisted before lock release), api_key from stored credential or ambient env only when nothing is stored, no silent env fallback after failed refresh.
- **ZBA10: J: Runtime modes** ✅ approved. `compaction.enabled: false` confirmed in `~/.pi/agent/settings.json`; the tools list (`read`/`bash`/`edit`/`write`/`grep`/`find`/`ls`) and the `~/dev/iapapo/pi/extensions/summary.ts` extension also confirmed in that file.
- **ZBA11: JA: Turn cycle** ✅ approved.
- **ZBA12: JB: Tool batch execution** ✅ approved.
- **ZBA13: JC: Mid-run input and retry** ✅ approved.
- **ZBA14: K: RPC** ✅ approved.
- **ZBA15: L: Context management** ✅ approved. L1 compaction (`core/compaction/compaction.ts` — summarizes old messages into a compaction summary entry) and L3 thinking replay (`thinkingSignature` round-trip; `types.ts:457`, `openai-completions-reasoning.ts`, Anthropic replay in `anthropic-messages.ts:1631-1658`) checked line-by-line; L2 verified in the first pass.
- **ZBA16: M: Evals** ✅ approved. `docker.ts` (buildImages, createDockerContext, discoverCases, requireEvalAuthFile, runTask), `plan.ts` (createTaskPlan, alternating variants per run), `cli.ts` (`--provider`/`--model`, default 1 run/variant) and `report.ts` (comparison report) all read.
- **ZBA17: N: MCP and extensions** ✅ approved. `core/mcp-servers.ts` read (validates/stores registrations; MCP tools `mcp__<server>__<tool>` + resource tools; exposures codemode/deferred/direct/hidden); `core/extensions/` read (TS modules registering LLM-callable tools, commands, shortcuts, CLI flags). Built-in tools: read/bash/edit/write/grep/find/ls (+ powershell).
- **ZBA18: O: Inkling 2 Mini anchor case** ✅ approved. Verified against `~/.pi/agent/models.json` and `~/.pi/agent/settings.json`: model id, contextWindow 300000, maxTokens 65536, reasoning:true, input [text,image], compat (supportsDeveloperRole:false, supportsReasoningEffort:false), api openai-completions (POST `/v1/chat/completions`), tools list and extension path.
- **ZBA19: ZBA: Inkling Review** ✅ approved (this section).
- **ZBA20: ZBB: Claude Review** ✅ approved. Its three actionable recommendations (per-provider tool choice in D4, the Gemma example in E4, the 29→33 command count) have been applied. Its "not checked" notes (F model names, I OAuth flow, J compaction setting, L1/L3, M docker details, N, O) are now verified in this second pass.
- **ZBA21: ZA: References** ✅ approved.

#### ZBB: Claude Review

Reaction to the Inkling review above, checked against `lab/pi` source.

Status of each section, checked against `lab/pi` source:

Legend: ✅ approved, ❌ needs change. Sections without an icon were not checked.

- **ZBB1: A: Overview** not checked.
- **ZBB2: B: Chat** ✅
- **ZBB3: C: Wire protocols** ✅ All 11 chat `api` values exist in `types.ts`.
- **ZBB4: D: Tool use** ✅ D4 now matches source: the core `ToolChoice` is `"auto" | "none"` (`types.ts:142`), with provider extensions.
- **ZBB5: E: Reasoning** ✅ The `compat.chatTemplateKwargs` schema (`compat-schema.ts:285`) and its `chat_template_kwargs` wiring (`openai-completions.ts:825-832`) are verified. The claim that the Gemma chat entry sets `enable_thinking: false` depends on the user's `models.json`, which I did not read.
- **ZBB6: F: Classifier and image** ✅ Inkling's model names come from the user's `models.json` and were not checked.
- **ZBB7: G: Codemode** ✅
- **ZBB8: H: Radius / pi-messages** ✅
- **ZBB9: I: Auth** ✅ for the spot-checked items (escape rules, `authHeader` location). `resolveProviderAuth` and the OAuth flow were not checked.
- **ZBB10: J: Runtime modes** ✅ "Compaction disabled in this session's settings" depends on user settings I did not read.
- **ZBB11: JA: Turn cycle** ✅
- **ZBB12: JB: Tool batch** ✅
- **ZBB13: JC: Retry** ✅ The session retry range is `4050-4080` in my reading and `4053-4085` in Inkling's; both cover the same code.
- **ZBB14: K: RPC** ✅ All 33 command names are in `rpc-types.ts`. My earlier count of 29 was wrong.
- **ZBB15: L: Context management** ✅ except L1 (compaction) and L3 (thinking replay), which were not checked.
- **ZBB16: M: Evals** ✅ for the default run count. Docker and task-plan details were not checked.
- **ZBB17: N: MCP and extensions** not checked.
- **ZBB18: O: Inkling anchor case** not verifiable from this repo. The values come from `~/.pi/agent/models.json`.
- **ZBB19: ZBA: Inkling Review** ✅ Its ZBB note is stale — it lists 16.2/16.4 as inaccurate, but the ZBB rewrite removed those items, and the underlying evidence (the `model-schema.ts` path) was confirmed by its own E evidence. E4 was partly applied at the time of that note; it is now fully applied (the example cites the model config that sets `enable_thinking: false`).
- **ZBB20: ZBB: Claude Review** ✅ This list replaces my earlier items 16.1 to 16.14.
- **ZBB21: ZA: References** ✅
