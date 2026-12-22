---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
name: VA Multi-Turn Chat Session
collection: world
summary: "How the Voice Assistant (VA) can support a multi-turn chat session paralleling the pi-coding-agent approach, for simple design conversations without tools"
slug: "07XjIf-VA-Multi-Turn-Chat-Session"
status: "draft"
type: "nameforma.md"
zuid: 07XjIf7t_UN9tvl5zZgJ6b
---

# VA Multi-Turn Chat Session

## A: Overview

VA today supports only a primitive zero-context chat: each submitted prompt is sent as a single user message and the reply arrives in one piece, with no memory of prior turns. The goal is to emulate the pi-coding-agent interaction (see the Pi Coding Agent LLM Interactions document) so that VA can hold a simple multi-turn design conversation with no tools, MCP, or agentic capabilities beyond a plain conversation loop.

The primary use case for multi-turn chat is an extended, thoughtful conversation having pauses for thinking before responding. Thinking takes time and users often find it helpful to "see the agent thought process" before the decisive response arrives. It is important to understand that a single turn will involve a stream of responses that enrich the user experience. We start by considering what happens during a single turn.

### AA: A single turn (`/v1/chat/completions`)

A single turn consists of a single user prompt (e.g., "capital of France") followed by a stream of LLM responses. The LLM responses can return primary content. In addition, LLM responses can also include reasoning content (i.e., "the stream of thought").

Note: Different LLM servers may return such content in slightly different ways, so the VA harness needs to handle different variations of the following example: 

| VA    | LLM | Payload                                                                                                                                                                                                                                                                                                                                                                            |
| :---- | --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AA1   | ->  | `POST /v1/chat/completions` — `{"model":"audiohacking/inkling-2-Mini-pi-oQ4e-mtp","messages":[{"role":"system","content":"You are IaPapo, a conversational voice assistant. …"},{"role":"user","content":"hello"},{"role":"assistant","content":"Hello — how can I help?"},{"role":"user","content":"Capital of France"}],"stream":true}` |
| <-    | AA2 | `data: {"choices":[{"delta":{"reasoning_content":"France is a country"}}]}` (reasoning flag — rendered gray)                                                                                                                                                                                                                                                                                |
| <-    | AA3 | `data: {"choices":[{"delta":{"content":"The capital of "}}]}`                                                                                                                                                                                                                                                                                                                              |
| <-    | AA4 | `data: {"choices":[{"delta":{"content":"France is Paris."}}]}`                                                                                                                                                                                                                                                                                                                     |
| <-    | AA5 | `data: {"choices":[{"delta":{},"finish_reason":"stop"}]}` `data: [DONE]`                                                                                                                                                                                                                                                                                                           |

Payloads in this exchange:

- AA1: **the request (`POST /v1/chat/completions`)**: the wire request — model, `stream: true`, and four messages in the body: (1) `system` — the global system prompt (see §DH): persona ("You are IaPapo, a conversational voice assistant"), style ("Answer directly in clear prose"), honesty ("never claim to have done something you have not") — sent with every request, so it stays short, and not stored in the transcript log (pi reconstructs it from config); (2) `user` ("hello") — the first turn's prompt, replayed as context; (3) `assistant` ("Hello — how can I help?") — the first turn's committed reply, replayed as context (committed on `done`; truncated on `length`; never on `error` / `aborted` — DB); (4) `user` ("Capital of France") — this turn's prompt, the only new message.
- AA2: **the reasoning delta** (`reasoning_content`): the reasoning flag, rendered gray (Phase 2).
- AA3: **the first content delta** ("The capital of "): foreground text streamed into the turn — not committed yet.
- AA4: **the second content delta** ("France is Paris."): foreground text, still in-turn.
- AA5: **the concluding chunk** (`finish_reason: stop` + `[DONE]`): the turn commits the assistant message to the transcript on `done` (DB).

The table reduces the exchange to two actors: one payload out, a reasoning delta (rendered gray), content deltas (foreground), and the concluding `stop` chunk with `[DONE]`.

The example is the second turn. Every request sends the system prompt plus the full replayed transcript — prior user/assistant messages — before the new user message (C1). The system prompt shown is the content in §DH.

### AB: The message log (most useful)

The session transcript — the actual wire reality — is a line-delimited JSON log at `~/.pi/agent/sessions/<project>/<timestamp>_<uuid>.jsonl` (also `$PI_SESSION_FILE`), the file pi replays for the LLM call:

- AB1: Line 1: `{"type":"session","version":3,"id":…,"cwd":…}`
- AB2: Then `model_change` and `thinking_level_change` entries
- AB3: Then one `message` entry per exchange

A user entry:

```json
{ "type": "message", "id": "…", "parentId": "…", "message": {
    "role": "user",
    "content": [{ "type": "text", "text": "Capital of France" }] } }
```

An assistant entry:

```json
{ "type": "message", "message": {
    "role": "assistant",
    "content": [
      { "type": "thinking", "thinking": "…", "thinkingSignature": "reasoning_content" },
      { "type": "text", "text": "The capital of France is Paris." }
    ],
    "api": "openai-completions", "provider": "omlx-m5",
    "model": "audiohacking/inkling-2-Mini-pi-oQ4e-mtp",
    "usage": { "input": 10, "output": 69, "cacheRead": 6056, "reasoning": 26, "totalTokens": 6135 },
    "stopReason": "stop", "responseId": "chatcmpl-…", "durationMs": 3561 } }
```

The log is similar to — not identical to — what VA's transcript would be: VA's `LLMMessage` holds one `content` string, while the pi log stores thinking blocks, usage and IDs. The log is still a linear, replayable sequence of user/assistant messages, and the `thinkingSignature: "reasoning_content"` confirms the reasoning flag on our wire.

## B: Current VA state

- B1: `ContentView.submitPrompt()` builds a `ChatTurn` and sends only `[LLMMessage(user)]` to the provider; `currentTurn` is replaced on every submit, so history is discarded.
- B2: `OpenAICompletionsClient` posts the whole conversation in one request and returns `choices[0].message.content`; it sends no `stream` field, decodes no `finish_reason`, and nothing streams — a reply cut off at the token limit looks complete.
- B3: `ChatTurn` already models the per-turn lifecycle (`new → thinking → replying → finished`), reply append/replace, summary, latency, and status — but nothing keeps the prior turns or replays a transcript.
- B4: The separate summary provider (`submitSummary`) sends the latest user prompt alone to another provider — not the committed reply — and is not part of the conversation.
- B5: The agent state machine (`VAAgent` + `VATransition`) already has `.thinking` and `.speaking`, so a reply lifecycle is expressible without new states.

## C: The pi approach (reference)

The pi-coding-agent interaction keeps a transcript as the source of truth and drives turns through a loop:

- C1: The full transcript (system prompt + turns) is replayed on every request. On `openai-completions`, prior reasoning round-trips as `reasoning_details` / `reasoning_opaque` (pi §DE) when the wire supports it; VA neither sends nor reads reasoning today, so Phase 1 drops it (see DC).
- C2: Replies stream via `streamSimple` (`openai-completions` SSE today); `.result()` returns the final assistant message.
- C3: The loop supports steering/follow-up messages queued mid-turn, auto-retry on transient failure (the failed attempt is omitted from model-visible history), and session persistence.
- C4: Context management is compaction (summarize old turns) — in VA, replaced by artifact handoff (see DF).

## D: VA design

### DA: Transcript as source of truth

A `ChatSession` (observable) holds the ordered transcript — messages only, represented as graph nodes (DA) — plus the current turn. The transcript is working memory, not the team output: each completed turn is appended to the md as it commits (the session header is written at session end). The model-visible context is the transcript replayed each call; the UI shows the transcript. The durable artifact (the md) is the cross-session handoff. This is the only concept pi and VA share that matters for this use case.

### DB: Turn lifecycle

Each user input opens a turn (`ChatTurn` as today): `new → thinking → replying → finished`. Streamed deltas stay in the turn only; the assistant reply commits to the transcript on `done` — on `error` or `aborted`, partial text never reaches the transcript (pi §9a.5).

### DC: Streaming client

`OpenAICompletionsClient` gains an SSE streaming path (`stream: true`) that yields text deltas and a final message, paralleling pi's `streamSimple`. It decodes `finish_reason` and accepts the reasoning field variants pi uses — `reasoning_content`, `reasoning`, `reasoning_text` — emitting one thinking stream and counting a duplicated field only once (pi `openai-completions.ts` for dedupe; field variants in `openai-completions-reasoning.ts`). A `length` finish (token limit) is flag-and-commit: the partial reply commits with a `truncated` marker, the flag shows in the turn, and the agent does not auto-continue (pi §9a.5). Greedy sampling stays `temperature: 0`. Reasoning display (gray, per §DA) lands in Phase 2, when the stream is parsed; reasoning replay stays deferred. Phase 2 targets Inkling 2 Mini on `omlx-m5` (`openai-completions`): `reasoning: true` but `supportsReasoningEffort: false`, so no reasoning effort is sent.

### DD: The agentic loop

Per user input: (1) send `.thinking` to the agent; (2) stream the reply; (3) append the assistant message to the transcript; (4) `.speaking` (voice) or `.idle`; (5) repeat. VA's `VAAgent` state machine is reused — no new states.

### DE: Error handling and retry

Failures show as error text in the turn, never as an assistant message in the transcript (pi omits the failed attempt from model-visible history). Auto-retry with backoff is a later phase.

### DF: Context management

No automatic compaction — it is an anti-pattern for this use case. Do not truncate mid-design-conversation. Instead, detect the context-overflow error from the provider message and show a clear message in the turn (pi §11.2: detection only, no truncation). The recovery path is not compaction but the durable artifact. The md handoff is specified: each completed turn is appended to the md as it commits — one `### <turn>` per turn, user/assistant lines, written to the session archive (git-managed via Snapshot) — and the session header is written at session end. The current session archives the md; the next session may load the md as its initial context — chat continuity is a user choice, not a default. The durable md is the primary artifact: the best practice is to work with VA to create durable, thoughtfully authored markdown artifacts for future reference. The md is capped at half the context window: Inkling 2 Mini on `omlx-m5` has `contextWindow: 300000` and `maxTokens: 65536` (`~/.pi/agent/models.json`), so the cap is 150000 tokens; when the next turn would exceed the cap, the current session archives the md and a new session starts automatically — never a truncation. Apple Foundation Models stays as the default summary provider — not the only one (e.g. a Qwen non-thinking model) — for per-reply summaries (§DG).

### DG: UI and voice

- DG1: Conversation history view (all turns, not just `currentTurn`); `ChatTurnView` per turn; current turn highlighted.
- DG2: Speak the summary of the committed reply (not the raw prompt); until the summary provider summarizes the committed reply, speak the reply itself — or nothing when Speak Summary is on. The summary provider is AFM by default — not the only one (e.g. a Qwen non-thinking model). The voice flow (idle/listening/thinking/speaking) is unchanged.
- DG3: The low-vision primary user is served by the same history — no new interaction modes.

### DH: System prompt

One global system prompt is the only prompt source in Phase 1 — stored with the app's settings (`AppSettings` / `UserDefaultsSettings` in `UserDefaults`) and sent with every request, alongside the replayed transcript (§DA). It is sent as `system` — `LLMClient.Role` is `system | user | assistant`, no `developer` role (Inkling `supportsDeveloperRole: false`, pi §14.4; check the `compat` flags before adding any role). A per-model `ModelPrompt` is deferred until `ModelPrompt` exists (DB). Fields, in order:

- DH1: **Persona:** "You are IaPapo, a conversational voice assistant."
- DH2: **Style:** "Answer directly in clear prose" (not "think out loud" — reasoning display is gray in Phase 2, not content).
- DH3: **Thoroughness/conciseness:** "be thorough but concise."
- DH4: **Honesty:** "never claim to have done something you have not."
- DH5: **Length:** sent with every request, so short.

The system prompt is not stored in the transcript log — pi reconstructs it from config.

The content: `You are IaPapo, a conversational voice assistant. Answer directly in clear prose; be thorough but concise; never claim to have done something you have not.`

### DI: Explicitly out of scope

- DI1: Tools, MCP, codemode, evals — none of this use case needs them.
- DI2: No automatic compaction (anti-pattern); the transcript is ephemeral working memory, appended to the md as each turn commits; the durable artifact is the md.

## E: Phased migration path

- E1: Phase 1 — in-memory transcript accumulation; `ContentView` appends user + assistant messages; no streaming; no durable artifacts; overflow detection shown in the turn; raw-prompt summary path gated off.
- E2: Phase 2 — SSE streaming client; reply streams into the turn; gray reasoning display (field-variant acceptance + dedupe); tested against Inkling 2 Mini on `omlx-m5`.
- E3: Phase 3 — history view + state-machine wiring (`.thinking` → stream → `.speaking`/`.idle`); until the summary provider summarizes the committed reply, Phase 3 speaks the reply itself — or nothing when Speak Summary is on (raw-prompt path gated off); revisit when the agent loop works.
- E4: Phase 4 — follow-up queues and auto-retry, mirroring pi. With no tools there is no mid-turn steer insertion point, so a steer is defined as a follow-up sent after the current reply finishes (pi §9c.1); a mid-turn steer queue is dropped.
- E5: Later — graph-backed artifact exploration (`MarkdownIngester`); durable artifact store (SQLite planned, Relate deferred).

## F: Open questions

- F1: Where does the transcript live — in `ContentView` or a dedicated `ChatSession` actor? The transcript is ephemeral working memory (messages only), archived as md — each completed turn is appended as it commits, the session header is written at session end; the durable artifact is the md, not the transcript.
- F2: Does the session carry a system prompt? Yes — spec in §DH.
- F3: Does the voice flow speak each reply, or only summaries? §DG answers it: speak the summary of each committed reply (summary provider, not the raw prompt) — until the summary provider summarizes the committed reply, speak the reply itself or nothing when Speak Summary is on.
- F4: How much history to show by default (scrolling, collapse)?

### FA: Transcript Storage
The transcript is represented by graph nodes. Each active chat session is associated with an in-memory transcript graph; each completed turn is appended to the session's md as it commits (the session header is written at session end), and the md is the durable artifact handed to the next session. A durable GraphStore backup of the graph is a possible later addition — the implementation of GraphStore and the md handoff are out of scope for this document and will be addressed separately.

Notes: During a chat session, an in-memory knowledge graph lets the conversation branch out from the transcript to related ideas, which may crystallize as durable artifacts of their own or be discarded as dead ends. When the graph is backed by a persistent store, it is either SQLite or Relate — slight preference for SQLite, but the lack of Cypher may be critical; the VA Agent Loop work will inform the choice of durable store. Graph nodes have summaries that guide exploration. Edges can define new or existing relationships between nodes. The Snapshot class provides support for change management on-device and is compatible with git for single-user, single-device work.
### FB: Session Prompts
One global system prompt is the only prompt source in Phase 1 — stored with the app's settings (UserDefaults) and sent with every request, alongside the replayed transcript. A per-model `ModelPrompt` (additional guidance per LLM model) is deferred until `ModelPrompt` exists — `ModelPromptCache` in the source is prompt caching, unrelated.

## G: Implementation

### GA: Phase 1 Implementation

Phase 1 (E1): in-memory transcript accumulation, no streaming, no durable artifacts. Work order:

- **GA1: System prompt settings** — add the global system prompt (§DH content) to `AppSettings` / `UserDefaultsSettings` in `UserDefaults`; send it as the first `system` message with every request.
- **GA2: Transcript accumulation** — `ContentView` keeps an ordered in-memory transcript (messages only); each submit sends `[system] + transcript + [new user message]`; on `finish`, append the committed assistant reply to the transcript. Error/aborted replies never enter it.
- **GA3: Provider path** — `LLMProvider` gains a transcript-taking call; `ContentView` calls it instead of `send(text, model:)`. Non-streaming — no `stream` field.
- **GA4: Summary gating** — the raw-prompt summary path is gated off; the summary provider summarizes the committed reply; the reply itself is spoken only until the summary arrives — or nothing when Speak Summary is on.
- **GA5: Overflow detection** — detect the context-overflow error from the provider message and show it in the turn; no truncation.

Deferred to later phases: md handoff, GraphStore archival, user-involved compaction/export. Auto-compaction is deferred; the user is involved in compaction.

Acceptance criteria:

- GA6: The second turn's request body includes the prior user/assistant messages plus the system prompt
- GA7: Error/aborted replies never appear in the transcript
- GA8: No streaming anywhere (no `stream` field, no SSE) and no md writes in Phase 1
- GA9: Overflow is shown in the turn; no truncation

## Z: End Matter

### ZA: References

- ZA1: doc/07Xj8x-Pi-Coding-Agent-LLM-Interactions.md — pi's interaction model.
- ZA2: VACore/Sources/VACore/LLMClient.swift — the stateless transcript-sending contract.
- ZA3: VACore/Sources/VACore/OpenAICompletionsClient.swift — current non-streaming client.
- ZA4: VACore/Sources/VACore/ChatTurn.swift — per-turn lifecycle.
- ZA5: VACore/Sources/VACore/LLMProvider.swift — provider + summary paths.
- ZA6: VA/VA/ContentView.swift — zero-context submit path.
- ZA7: VACore/Sources/VACore/VAAgent.swift + VATransition.swift — agent state machine.

### ZB: Design Review

#### ZBA: Claude Design Review

Current review status per section (✅ approved, ❌ needs change, ⚠️ question)

- **ZBA1: A: Overview** ✅
- **ZBA2: B: Current VA state** ✅
- **ZBA3: C: The pi approach (reference)** ✅
- **ZBA4: D: VA design** ✅: §DF md cap checked against the Inkling 2 Mini config (300000-token context window).
- **ZBA5: E: Phased migration path** ✅
- **ZBA6: F: Open questions** ✅: F4 remains open
- **ZBA7: ZA: References** ✅

#### ZBB: Inkling Design Review (2026-12-19)

Current review status per section (✅ approved, ❌ needs change, ⚠️ question)

- **ZBB1: A: Overview** ✅
- **ZBB2: B: Current VA state** ✅
- **ZBB3: C: The pi approach (reference)** ✅
- **ZBB4: D: VA design** ✅
- **ZBB5: E: Phased migration path** ✅
- **ZBB6: F: Open questions** ✅: F4 remains open (acceptable for a draft)
- **ZBB7: ZA: References** ✅
- **ZBB8: ZB: Design Review** (pending)

