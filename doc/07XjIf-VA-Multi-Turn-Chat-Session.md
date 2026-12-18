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

## 1. Overview

VA today supports only a primitive zero-context chat: each submitted prompt is sent as a single user message and the reply arrives in one piece, with no memory of prior turns. The goal is to emulate the pi-coding-agent interaction (see the Pi Coding Agent LLM Interactions document) so that VA can hold a simple multi-turn design conversation — the way this one works — with no tools, MCP, or agentic capabilities beyond a plain conversation loop.

## 2. Current VA state

- 2A1: `ContentView.submitPrompt()` builds a `ChatTurn` and sends only `[LLMMessage(user)]` to the provider; `currentTurn` is replaced on every submit, so history is discarded.
- 2A2: `OpenAICompletionsClient` posts the whole conversation in one request and returns `choices[0].message.content`; nothing streams.
- 2A3: `ChatTurn` already models the per-turn lifecycle (`new → thinking → replying → finished`), reply append/replace, summary, latency, and status — but nothing keeps the prior turns or replays a transcript.
- 2A4: The separate summary provider (`submitSummary`) sends the prompt alone to another provider; it is not part of the conversation.
- 2A5: The agent state machine (`VAAgent` + `VATransition`) already has `.thinking` and `.speaking`, so a reply lifecycle is expressible without new states.

## 3. The pi approach (reference)

The pi-coding-agent interaction keeps a transcript as the source of truth and drives turns through a loop:

- 3A1: The full transcript (system prompt + turns) is replayed on every request; prior thinking signatures are round-tripped when the wire supports them.
- 3A2: Replies stream via `streamSimple` (`openai-completions` SSE today); `.result()` returns the final assistant message.
- 3A3: The loop supports steering/follow-up messages queued mid-turn, auto-retry on transient failure (the failed attempt is omitted from model-visible history), and session persistence.
- 3A4: Context management is compaction (summarize old turns) — out of scope here.

## 4. Proposed design

### 4.1 Transcript as source of truth

A `ChatSession` (observable) holds the ordered `[LLMMessage]` transcript plus the current turn. The model-visible context is the transcript replayed each call; the UI shows the transcript. This is the only concept pi and VA share that matters for this use case.

### 4.2 Turn lifecycle

Each user input opens a turn (`ChatTurn` as today): `new → thinking → replying → finished`. The assistant reply is appended to the transcript when the stream ends — or continuously, if the wire supports it.

### 4.3 Streaming client

`OpenAICompletionsClient` gains an SSE streaming path (`stream: true`) that yields text deltas and a final message, paralleling pi's `streamSimple`. `ChatTurn.appendReply(_:)` already accepts deltas; the wire is the same `openai-completions` pi uses. Greedy sampling stays `temperature: 0`.

### 4.4 The agentic loop

Per user input: (1) send `.thinking` to the agent; (2) stream the reply; (3) append the assistant message to the transcript; (4) `.speaking` (voice) or `.idle`; (5) repeat. VA's `VAAgent` state machine is reused — no new states.

### 4.5 Error handling and retry

Failures show as error text in the turn, never as an assistant message in the transcript (pi omits the failed attempt from model-visible history). Auto-retry with backoff is a later phase.

### 4.6 Context management

Out of scope for this phase. The existing summary provider is the natural prototype for later compaction; do not truncate mid-design-conversation.

### 4.7 UI and voice

- 4A1: Conversation history view (all turns, not just `currentTurn`); `ChatTurnView` per turn; current turn highlighted.
- 4A2: Keep `speakSummary`-style speaking of the reply; the voice flow (idle/listening/thinking/speaking) is unchanged.
- 4A3: The low-vision primary user is served by the same history — no new interaction modes.

### 4.8 Explicitly out of scope

- 4B1: Tools, MCP, codemode, evals — none of this use case needs them.
- 4B2: Compaction and persistence — later phases; the transcript lives in memory for now.

## 5. Phased migration path

- 5A1: Phase 1 — in-memory transcript accumulation; `ContentView` appends user + assistant messages; no streaming.
- 5A2: Phase 2 — SSE streaming client; reply streams into the turn.
- 5A3: Phase 3 — history view + state-machine wiring (`.thinking` → stream → `.speaking`/`.idle`).
- 5A4: Phase 4 — steering/follow-up queues and auto-retry, mirroring pi.
- 5A5: Later — compaction, persistence.

## 6. Open questions

- 6A1: Where does the transcript live — in `ContentView` or a dedicated `ChatSession` actor?
- 6A2: Does the session carry a system prompt (e.g. a design-conversation framing)?
- 6A3: Does the voice flow speak each reply, or only summaries?
- 6A4: How much history to show by default (scrolling, collapse)?

## 7. References

- 7A1: doc/07Xj8x-Pi-Coding-Agent-LLM-Interactions.md — pi's interaction model.
- 7A2: VACore/Sources/VACore/LLMClient.swift — the stateless transcript-sending contract.
- 7A3: VACore/Sources/VACore/OpenAICompletionsClient.swift — current non-streaming client.
- 7A4: VACore/Sources/VACore/ChatTurn.swift — per-turn lifecycle.
- 7A5: VACore/Sources/VACore/LLMProvider.swift — provider + summary paths.
- 7A6: VA/VA/ContentView.swift — zero-context submit path.
- 7A7: VACore/Sources/VACore/VAAgent.swift + VATransition.swift — agent state machine.
