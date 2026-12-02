---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XLcv-A2UI-Google-Agentic-UI"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-01
zuid: 07XLcvLiBwhAk2WP8254on
---

# A2UI Google Agentic UI

## Overview

A2UI is an open protocol from Google for agent-driven user interfaces. An agent describes a UI as declarative JSON, and a client app renders it with its own native components. The wire format carries data, not executable code: the agent names registered components and functions, and the renderer decides how to draw and run them.

For this app, A2UI is a candidate for letting an agent propose a view over graph results (for example, a list of matching relatives) while the app keeps control of rendering and of which functions can run. It sits on top of the data layer in [Application Graph Model](07XHfd-Application-Graph-Model.md).

Sources: the v1.0 specification page at https://a2ui.org/specification/v1.0-a2ui, read in part on 2026-12-01, and the launch and 1.0 announcements (see References). Items marked **[summary]** come from a model-extracted summary of the page, not verbatim text.

## Versions and dates

- **Launch:** December 2025, as an open project (launch post).
- **v0.9 / v0.9.1:** a property-based component discriminator (`"component": "Text"`) replaced the wrapper format.
- **v1.0:** the spec page shows "Status: Current," created Nov 20, 2025, last updated Jun 8, 2026. The 1.0 announcement is dated Nov 11, 2026 by search summary. **These dates conflict and are unresolved.**
- **v0.9 to v1.0 changes** (page intro): bidirectional function calls; `createSurface` can embed components and data; branding and theme removed (a v1.0 `createSurface` with `theme` is invalid); catalog functions become object maps with `$schema` and `$id`; UAX #31 naming enforced; `@` reserved for system context; envelopes renamed to `agent_to_renderer` and `renderer_to_agent`; `@path` and `@call` replace the earlier binding and call keys.

## Message protocol (v1.0)

Every message carries `"version": "1.0"` and exactly one message key.

**Agent to renderer:**
- `createSurface` (required: `surfaceId`). Optional: `catalogId`, `sendDataModel` (default false), `components`, `dataModel`, `metadata`. Creating a surface adds an implicit `Surface` container with `"child": "root"`. Reusing a `surfaceId` without `deleteSurface` is an error (`INTEGRITY_ERROR`). `surfaceId` and the default `catalogId` are fixed; reconfiguring means delete and recreate.
- `updateComponents` (required: `surfaceId`, `components`). A flat list using ID references. Exactly one component must have `"id": "root"`. Only targets an existing surface.
- `updateDataModel` (required: `surfaceId`, `value`). `path` is a JSON Pointer, default `/`. Setting `value` to `null` deletes the key. **[summary]** described as upsert at the path.
- `deleteSurface` (required: `surfaceId`). Removes the surface, its components, and its data.
- `callRendererFunction` (required: `functionCallId`, `callFunction`). `callFunction` has `@call` (name), `catalogId` (required; missing means reject), and optional `args`. The renderer must reply with `rendererFunctionResponse` even for void results. Only functions with `allowedCallers` of `agentOnly` or `rendererOrAgent` are callable by the agent.
- `agentFunctionResponse` (required: `functionCallId`; `value` or `error` with `code` and `message`). Answers a renderer-initiated `callAgentFunction`.

**Renderer to agent:** `action`, `callAgentFunction`, `rendererFunctionResponse`, `error`. Only `rendererFunctionResponse` (`functionCallId` plus `value` or `error`) was read verbatim. **[summary]** `action` carries `event` (name, userMessage, context) or `functionCall`.

Ordering: envelopes are processed in arrival order. Surface changes before a call take effect first. Asynchronous call execution does not block the stream.

**Inconsistency noted in the spec:** the intro says the agent-to-renderer protocol has "four message types," but the envelope lists six keys.

## Components and catalogs

- A component has `id` (required) and `component` (type name). Its other properties sit directly on the object.
- `@`-prefixed envelope mixins: `@catalogId` (per-component override), `@accessibility` (`label`, `description`, `live`, `hidden`), `@metadata`, `@checks`.
- **Catalog resolution** **[summary]:** the component's `@catalogId` (or the call's `catalogId`), then the surface's `catalogId`. If neither resolves, the component is not rendered. No fallback to renderer capabilities.
- **Progressive rendering:** missing references render placeholders; updates buffer until `root` exists; invalid references are skipped. **[summary]**
- **Composition:** `allowedParents` and `allowedChildren`, with `"Surface"` as the reserved top-level parent. Violations emit `UNALLOWED_PARENT` or `UNALLOWED_CHILD`. **[summary]**

**Catalog rules (verbatim):**
- Only these root keys: `$schema`, `$id`, `protocolVersion`, `title`, `description`, `catalogId`, `instructions`, `metadata`, `components`, `functions`, `$defs`.
- Each component is a flat `type: "object"` schema whose `component` property is a `const` equal to its key. No root-level `oneOf`, `anyOf`, or `allOf`.
- Functions declare `@call` (const), optional `args`, `returnType` (string, number, boolean, array, object, validationResult, any, void), and `allowedCallers` (`rendererOnly` default, `agentOnly`, or `rendererOrAgent`).
- Only certain external `$ref` targets are allowed (ComponentId, Child, ChildList, the Dynamic* types, AccessibilityAttributes, CheckRule, Checkable, Action, DataBinding, FunctionCall). Other external refs make a catalog invalid, and renderers must not fetch them.
- Component names follow UAX #31 (`^[\p{XID_Start}_][\p{XID_Continue}]*$`). `Surface` is reserved.
- Deprecation: `deprecated: true` with `x-deprecated-reason`.

**Basic catalog** (verbatim list): components are Text, Image, Icon, Video, AudioPlayer, Row, Column, List, Card, Tabs, Divider, Modal, Button, CheckBox, TextField, DateTimeInput, ChoicePicker, Slider. Functions are `@index`, required, regex, length, numeric, email, formatString, formatNumber, formatCurrency, formatDate, pluralize, openUrl, and, or, not.

## Data binding

- `{"@path": "/..."}` uses RFC 6901 JSON Pointers. `{"@call": "...", "args": {...}}` is a function call. The Dynamic* types accept a literal, a binding, or a function call.
- Missing values are `undefined` during streaming.
- **[summary]** Coercion for interpolation: numbers and booleans become strings; null and undefined become ""; objects and arrays become JSON strings. A ValidationResult coerces to its `valid` field.
- **[summary]** Escaping: keys starting with `@` are reserved; a literal is written by doubling the prefix (`@@path` means `@path`).
- **[summary]** `formatString` uses `${...}`, escaped as `\${`.
- **[summary]** Two-way binding: input components (TextField, CheckBox, Slider, ChoicePicker, DateTimeInput) write to the local model immediately and create missing paths. Typing does not contact the agent. Data reaches the agent only with an action, through `context`.

## Security and trust model (verbatim unless marked)

- **Enforced by the renderer, not the agent.** The `allowedCallers` boundary and `requiresUserActivation` are checked at runtime by the renderer app.
- **Rejection.** The renderer must return `INVALID_FUNCTION_CALL` when a function is `rendererOnly`, unregistered, fails argument validation, or needs a user gesture that is absent. This applies to nested `@call` and `${...}` functions too.
- **Nesting.** Static nested `@call` objects are checked before arguments run. Exceeding the nesting depth returns `EXECUTION_ERROR`.
- **User activation.** Functions with `requiresUserActivation: true` (such as `openUrl`) must be `rendererOnly`. They run only from a user gesture, such as a component action. In a passive binding or a `CheckRule.condition` they are blocked with `EXPRESSION_ERROR`.
- **`agentOnly`** functions cannot be bound to component properties or run from UI actions.
- **`@index`** outside a list template fails with `EXECUTION_ERROR`.
- **No raw code.** Only named, registered functions cross the wire.

The spec gives no separate security section; these rules are the security model.

## Validation **[summary]**

- `@checks` holds `CheckRule` objects with `condition` (a binding or function call) and optional `message`.
- ValidationResult has `valid` (required), `code`, `message`, and `severity` (`error` default, `warning`, `info`).
- The spec's "prompt-generate-validate loop" and the capabilities and renderer data model sections were not read.

## Transport

- **Transport-agnostic.** The contract is reliable, in-order delivery; message framing (JSONL, WebSocket frames, or SSE events); metadata support (needed for `sendDataModel` and capability exchange); and a return channel for actions (optional for one-way streams).
- **Named bindings:** AG-UI, the A2A extension, and MCP (tool calls, tool outputs, or resource subscriptions). Also SSE with JSON-RPC, WebSockets, and plain REST.
- **Request-response (HTTP POST):** the agent cannot push. The renderer POSTs an action; the agent replies with `callRendererFunction`; the renderer POSTs `rendererFunctionResponse`; the agent replies with `updateComponents`.
- **Streaming (WebSocket, gRPC, SSE):** either side sends asynchronously, one envelope per JSONL line.

## Renderers

- **Web:** React, Angular, Lit.
- **Flutter:** mobile, web, and desktop.
- **Apple:** SwiftUI for iOS. Relevant to this app.
- **Android:** Jetpack Compose. The 1.0 announcement says v0.9.1 at the time, with v1.0 "coming soon." Check current status.

## Adoption

The 1.0 announcement names Atlassian, Alation, Bloomberg, and ByteDance.

## Relevance to this app

- **Graph results as the data model.** A surface could bind to output from `findNodes`, `edges(from:)`, or `fullTextSearch`. The agent describes a view without holding the graph.
- **Catalog as the allowlist.** A small catalog (for example, list, card, picker) keeps agent-generated screens inside the app's design.
- **Function guardrails match ours.** The `allowedCallers` and `requiresUserActivation` rules fit the graph model's read-only-by-default approach. A surface should expose only `agentOnly` or `rendererOrAgent` functions that wrap read queries. Any write should go through a user-activated action.
- **Two-way binding stays local.** Input edits don't reach the agent until an action fires, which suits the workgraph model: nothing reaches the world graph until the user commits.
- **SwiftUI renderer.** Matches the iOS target. Verify it against the current release.

## Open questions

- **Date conflict.** Resolve the v1.0 release date (spec page says Nov 2025 created, Jun 2026 updated; announcement says Nov 2026).
- **Unread spec sections.** Capabilities, renderer data model, the validation loop, and most of the transport detail were not read verbatim. Read the rest of the spec and its sub-pages before design decisions.
- **Message-type count.** The spec's own intro (four types) disagrees with its envelope (six keys).
- **SwiftUI renderer and Android status.** Confirm stability and supported components.
- **License and governance.** Not checked.
- **Version pinning.** Binding syntax changed between v0.9.1 and v1.0. Pin a version and plan migration.

## References

- Specification v1.0: https://a2ui.org/specification/v1.0-a2ui
- Evolution guide (v0.9 to v1.0): https://a2ui.org/specification/v1.0-evolution-guide/
- Schemas: https://a2ui.org/specification/v1.0/schemas/
- Basic catalog: https://a2ui.org/specification/v1.0-basic-catalog-implementation-guide/
- A2A extension: https://a2ui.org/specification/v1.0-a2ui-extension-specification/
- Concepts: https://a2ui.org/concepts/messages/ , /concepts/data-binding/ , /concepts/actions-and-functions/ , /concepts/catalogs/
- Launch post: https://developers.googleblog.com/en/introducing-a2ui-an-open-project-for-agent-driven-interfaces/
- 1.0 post: https://developers.googleblog.com/en/a2ui-1-0-generative-ui
- Repository: https://github.com/google/A2UI
- AG-UI: https://docs.ag-ui.com/introduction
