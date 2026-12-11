---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XLe2-A2UI-for-Graph-Models"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-01
zuid: 07XLe2ByzLA9kF3kthlkZT
---

# A2UI for Graph Models

## Overview

The harness UI has no provision for viewing or editing the graph. This doc records the analysis of whether [A2UI](07XLcv-A2UI-Google-Agentic-UI.md) could provide that surface: agent-proposed views over the graph model, with the app keeping control of rendering, functions, and writes.

Conclusion so far: build a native `WorkGraphView` first, since the app is native and has no graph view. A2UI is the later rendering and agent-interaction layer, for when the agent must propose graph views. Its built-in components can't show a graph, so that later step needs a custom component and catalog. The graph data layer does not change.

## Context

- The app's own UI shows lists, sheets, outlines, and forms. It doesn't render node-edge structure, and it doesn't render the `data` payload as key-value fields. Two codebases are in play: VA, in this repo, and [scv-app](https://github.com/sc-voice/scv-app), a separate repo. Outline rendering (`OutlineGroup`) is verified in [scv-app](https://github.com/sc-voice/scv-app), not in this repo.
- The graph model ([07XHfd](07XHfd-Application-Graph-Model.md)) defines nodes, edges, endpoint states, and a `GraphStore` API. Search is caller-side lemmatized ([07XKsd](07XKsd-Graph-Search-with-Lemmas.md)).
- Undo is scoped to the loaded workgraph, and deletes return before-images.

## What A2UI gives us (from the lab copy)

Source: `lab/A2UI`, the google/A2UI repository, read on 2026-12-01.

- **Renderer.** The Swift renderer is `swift/swiftui`, with `A2UISwiftUI` (core) and `BasicCatalog` (components). Each component is a `ComponentImplementation(api:)` closure, so custom components register the same way the built-ins do.
- **Basic catalog (v1).** 18 components: Text, Image, Icon, Video, AudioPlayer, Row, Column, List, Card, Tabs, Divider, Modal, Button, CheckBox, TextField, DateTimeInput, ChoicePicker, Slider. Functions include `formatString`, `formatDate`, `pluralize`, `openUrl`, `required`, and `regex`.
- **Other catalogs.** `vegachart` provides `VegaChart` for charts. `mcp` provides `McpApp` with functions such as `callMcpTool`, `transformData`, and `updateDataModel`. Neither represents graph structure.
- **Collections.** `List` renders its child IDs in a `LazyVStack` or `LazyHStack` inside a `ScrollView`. `ChoicePicker` and `Tabs` use `ForEach`.
- **Hierarchy.** Only through nesting `Column`, `Row`, `Card`, and `List`. There is no recursive tree component.
- **Data model.** Used for bindings, not rendered as objects. Two-way binding on inputs writes straight back to the data model.
- **Security.** Enforced by the renderer: `allowedCallers` (`rendererOnly`, `agentOnly`, `rendererOrAgent`), and `requiresUserActivation` for functions like `openUrl`.

Dynamic list templates are expanded in `A2UICore`, in `swift/core/Sources/A2UICore/Resolution/NodeResolver.swift` (`templateCounts`, `nodesByTemplatePath`). Whether a list can bind to an unbounded graph is still open.

## Mapping the graph model onto A2UI

| Graph concept | A2UI representation | Notes |
|---|---|---|
| Node | A data-model entry at `/nodes/<zuid>`, with `labels` and `data` | `lemmas` is search-only and is excluded from every surface's data model. |
| Edge | A data-model entry at `/edges/<zuid>`, with `from_zuid`, `to_zuid`, `type`, and `data` | Endpoint states are not stored on the edge. The surface computes each endpoint's state (known, unknown, or not loaded) from the loaded nodes. |
| Node list | `List` over node IDs | Lazy. Use the node ZUID as the stable ID, not the array index. |
| Node detail | `Column` of `Text` and `TextField` bound to `data` paths | Two-way binding gives edit without any new mechanism. |
| Graph canvas | New `GraphCanvas` custom component | Renders nodes and edges from the data model. Not in the basic catalog. |
| Search | `TextField` bound to a query path, plus an `@call` that calls `GraphStore.fullTextSearch` | Read-only, so `agentOnly` or `rendererOrAgent`. |
| Delete | `Button` with an action | Needs user activation. Undo uses the before-image returned by `deleteNode`. |

### List example (A2UI v1.0)

An ingredients list in the v1.0 message format. The format follows [child-list-template.json](https://github.com/google/A2UI/blob/main/catalogs/basic/v1/examples/child-list-template.json) in the google/A2UI repository. The `List` expands its `children` template once per item at `/ingredients`, and each row binds `@path` to that item's fields.

```json
[
  {
    "version": "1.0",
    "createSurface": {
      "surfaceId": "ingredientView",
      "catalogId": "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json",
      "sendDataModel": true
    }
  },
  {
    "version": "1.0",
    "updateComponents": {
      "surfaceId": "ingredientView",
      "components": [
        { "id": "root", "component": "Card", "child": "i8tColumn" },
        { "id": "i8tColumn", "component": "Column", "children": ["i8tTitle", "i8tList"], "align": "stretch" },
        { "id": "i8tTitle", "component": "Text", "text": "### Ingredients" },
        { "id": "i8tList", "component": "List", "children": { "componentId": "i8tRow", "path": "/ingredients" } },
        { "id": "i8tRow", "component": "Row", "children": ["i8tName", "i8tAmount"] },
        { "id": "i8tName", "component": "Text", "text": { "@path": "name" } },
        { "id": "i8tAmount", "component": "Text", "text": { "@path": "amount" } }
      ]
    }
  },
  {
    "version": "1.0",
    "updateDataModel": {
      "surfaceId": "ingredientView",
      "value": {
        "ingredients": [
          { "name": "Flour", "amount": "2 cups" },
          { "name": "Eggs", "amount": "3" },
          { "name": "Milk", "amount": "1 cup" }
        ]
      }
    }
  }
]
```

Adding an ingredient changes only the data model, not the component tree.

## Plan: A2UI tab in the iOS app

Goal: show the ingredient surface in the app before any graph view or chat archive work. The first step is one A2UI tab that renders a single surface from JSON.

1. **Dependency.** Add the A2UI Swift package as a remote package, pinned to tag `0.12.0+swift` at `https://github.com/google/A2UI`. The lab checkout's `Package.swift` at that tag exposes the products needed: `A2UISwiftCore`, `A2UISwiftUI`, and `BasicCatalogSwiftUI`. The package is statically linked into the app, so only used code adds to the binary, before dead-stripping.
2. **Tab.** Add an "A2UI" tab to the `TabView` in `VA/VA/ContentView.swift`, next to Home, Developer, and Settings.
3. **View.** Add an `A2UIView` that holds a `MessageProcessor` built with the basic catalog, feeds it the ingredient messages with `processMessages`, and renders the `recipe`-style surface through `Surface.makeWithBasicCatalogs(viewModel:)`.
4. **Data.** The first payload is the ingredient JSON from the List example, embedded as a string constant. No network or storage yet.

Open checks before building:
- SwiftPM must accept the `+swift` build metadata in the tag. If it rejects it, pin a revision instead.
- The Xcode project needs the package reference and product dependencies added by hand in `project.pbxproj`. The app target uses a synchronized folder, so new Swift files need no project edits.

Later steps, in order: render a `ChatTurn` as an A2UI surface, then a whole chat. The `ChatTurn` section below describes the record that would feed them.

## WorkGraphView (native)

`WorkGraphView` is the app's interactive view of the workgraph. It is a native SwiftUI view. It renders nodes and edges, and supports create, read, update, and delete.

- **Drawing.** Use SwiftUI `Canvas` or `Path` for edges and nodes. A WKWebView SVG is heavier and harder to make accessible. The lab's `SVGPathParser` (`swift/swiftui/Sources/BasicCatalog/SVGPathParser.swift`) is precedent if path data is used.
- **Hit testing.** Each node needs its own tap target, through `contentShape` or an overlaid view. Canvas alone gives no per-node taps.
- **Layout.** Computed in Swift. Agent-supplied coordinates aren't needed for the native view.
- **CRUD.** Tap empty space to create a node. Tap a node to read or edit its fields. Drag from one node to another to create an edge. Delete goes through a confirmation and uses the before-image for undo.
- **Endpoint states.** Edges to unknown or not-loaded endpoints are drawn differently, following the graph model.
- **Accessibility.** Canvas content isn't accessible by default. Each node needs an accessibility element with its label and actions, or VoiceOver users can't operate the graph.
- **Scale.** Hit testing and layout cost more as nodes grow. The workgraph keeps the loaded set small.

## Proposed custom component

Deferred until the agent must propose graph views. `GraphCanvas` is a sketch, not a spec.

- **Properties.** `nodes` (a binding to a node list), `edges` (a binding to an edge list), `selection` (a two-way binding to a selected ZUID), and `layout` (a string such as `force` or `radial`).
- **Behavior.** Renders nodes and edges. Tapping a node writes `selection`. Edges to unknown or not-loaded endpoints are drawn differently, following the endpoint rules in the graph model.
- **Catalog.** Declared in a separate catalog JSON with `GraphCanvas` under `components`. Its functions are declared under `functions` with `allowedCallers` set. Only catalog components and functions can be emitted by the agent.

## Guardrails

- **Reads are agent-callable.** Read-only queries, such as `findNodes`, `edges(from:)`, and `fullTextSearch`, are wrapped as functions with `allowedCallers` set to `rendererOrAgent`.
- **Writes need user activation.** Create, update, and delete actions are `rendererOnly` with `requiresUserActivation`, so the agent cannot write unprompted.
- **Edits stay local until committed.** Two-way binding changes the local data model. Nothing reaches the world graph until a user action fires, which matches the workgraph model.
- **Before-images for undo.** Delete actions use the before-image that `GraphStore` returns, so undo replays it without a second read.
- **Lemmas never leak.** The `lemmas` field is excluded from every surface's data model, so it isn't shown or editable.

## Decisions

- **Native first (proposed).** Build `WorkGraphView` as a native SwiftUI view in the app, not as an A2UI component. The harness UI is native and has no graph view, so this solves that directly. A2UI comes later, when the agent must propose graph views. At that point `GraphCanvas` becomes the generic catalog component, and `WorkGraphView` is a composition over it. If the catalog route is taken, one custom component is leaner than several. Confirm before the prototype.

## Open questions

- **Unbounded lists.** Template expansion is in `A2UICore`, but whether a list can bind to a graph of unbounded size is open.
- **Graph layout.** Whether `GraphCanvas` computes layout in Swift or receives coordinates from the agent. Agent-supplied coordinates would need validation.
- **Scale.** A canvas is practical only for small subgraphs. The workgraph model already limits the loaded set, so the canvas should render only the loaded nodes.
- **Sync.** Surfaces show local state. How a surface refreshes after a sync is still open, tied to the sync question in the graph model.
- **Version pinning.** The A2UI protocol changed between v0.9.1 and v1.0. Pin `v0.12.0+swift`, the latest Swift tag in the lab copy.
- **Platform.** Confirm SwiftUI renderer stability for iOS, and whether the Android renderer's status affects the plan.
- **Function target.** Who implements `fullTextSearch` and `getNode`: the harness or the renderer. This is the security-boundary question. A renderer-side implementation would give the renderer data access the harness doesn't control.
- **Surface lifecycle.** Is a surface created once per turn, or once per query. Per-turn keeps history; per-query keeps surfaces small.
- **Schema generation.** Write the catalog JSON by hand, or generate it from `Node` and `Edge`. Generation keeps the schema in sync with the model but adds a build step.
- **WorkGraph in A2UI.** The native `WorkGraphView` already represents the workgraph. For the agent surface, decide whether the workgraph needs a custom catalog component (for undo depth and the dirty flag), or whether basic-catalog composition with the workgraph kept in app state is enough. Pending a decision.

## Next steps

1. Prototype `WorkGraphView` natively on a small fixed workgraph, with CRUD and no agent involved.
2. Confirm the hit-testing and accessibility approach on device.
3. Later, when the agent must propose graph views: confirm list-binding behavior in `NodeResolver.swift` for a list over an unbounded graph, then build `GraphCanvas` as a catalog component.
4. Add an agent-driven surface once the read functions are wrapped.
5. Decide whether editing happens through surfaces or stays in the app's own UI.

## References

- [A2UI for the app](07XLcv-A2UI-Google-Agentic-UI.md)
- [Application Graph Model](07XHfd-Application-Graph-Model.md)
- [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md)
- [WorkGraph as the new Chat](07XLkJ-WorkGraph-as-the-new-Chat.md)
- Lab copy: `lab/A2UI` (google/A2UI repository)
- Specification v1.0: https://a2ui.org/specification/v1.0-a2ui

## ChatTurn Proof of Concept

Goal: archive a finished `ChatTurn` as a graph node, so chat history is searchable and sits in the same model as other data. This is the first concrete node type, and it tests the write path before any surface is built.

Sources read: `VACore/Sources/VACore/ChatTurn.swift` and `VA/VA/ContentView.swift` (lines 416–469).

### What a ChatTurn is

- **Identity.** `id` is a `ZUID`, time-ordered and immutable. It becomes the node's `zuid`.
- **Fields.** `userPrompt`, `agentResponse`, and `agentSummary` (optional). The summary can arrive after the turn finishes.
- **Streaming state.** `status`, `agentLatency`, and the thinking and replying states are UI state. They are not archived.
- **Two producers.** The reply comes from the default provider. The summary comes from a separate summary provider, which runs only when it differs from the default. Both call `resolvedDefaultModel` at send time.
- **Error text.** A failure writes `"Error: …"` into the reply or the summary. Error text must not be archived or lemmatized as an answer.

### Decisions

1. **The class stays graph-unaware.** `ChatTurn` is a `@MainActor` view model. It exposes a snapshot, and it holds no store reference.
2. **A value type defines what is archived.** `ChatTurnRecord` is Codable and Sendable. It holds the ZUID, prompt, reply, summary, and errors. Fields not in the record are not archived.
3. **An archiver owns the graph rules.** It maps a record to a `Node`, computes `labels` and `lemmas`, creates the membership edge to a conversation node, and writes through `GraphStore`.
4. **Write once, at finish.** Create the node when the turn finishes, with whatever is known at that moment. The summary task runs in parallel, so the summary may not exist yet. A summary that arrives later is an `updateNode` call on the summary field in `data`, and it re-lemmatizes the node per decision 6.
5. **Operational detail stays out of the graph.** Provider and model details are not stored on the node. On the node, success or failure is recorded only by `replyError` and `summaryError`.
6. **Lemmas come from the prompt and the summary.** `lemmas` = lemmatized(userPrompt + summary), using the caller-side lemmatizer. Including the prompt makes the turn searchable as soon as a reply exists, before any summary arrives. Until the summary exists, `lemmas` = lemmatized(userPrompt + agentResponse) (proposed). `lemmas` is derived data, so every edit to the prompt, the reply, or the summary re-lemmatizes the node. Limit: words that appear only in the reply are searchable only before the summary exists.
7. **The slug is derived from the prompt.** The `<zuid-prefix>-<title>` form, where the title is the cleaned prompt, truncated. The prompt is the only title available at creation. `createSlug()` derives it on demand — the store never stores it.
8. **Chat history is world data.** It is not part of the workgraph. Creation is append-only, but a late summary updates an existing node, so the history is not strictly append-only.
9. **Node shape.** Labels are `[ChatTurn]`. `data` holds `userPrompt`, `agentResponse`, `agentSummary`, and any errors. The provider ids live on the Chat node, not on each turn. The membership edge points at the Chat node.
10. **Summary source.** The summary is an accurate, brief answer to the prompt. The summaryProvider initializes it from its own knowledge. If the summaryProvider has no direct knowledge of the prompt, it summarizes `agentResponse` instead.
11. **Summaries are editable.** The user can edit the summary at any time, including after the reply and the provider summary have been populated. Each edit re-lemmatizes the node.
12. **Proxies.** When a prompt reuses a prior answer, the new turn is a proxy for the original. A proxy is a node with the `ChatTurn` label and a `Proxy` label, which may be shared by other kinds of proxy. It has its own ZUID and keeps the user's prompt in `data`, so it sits in the transcript in order. It has an edge to the original turn, and it has no `lemmas` and no answer text of its own. Search excludes nodes with the `Proxy` label, so only the original answers.

### Sketch

```swift
/// Stored on the node: the user-facing message only.
struct ChatTurnError: Codable, Equatable, Sendable {
  let message: String
}

extension ChatTurnError {
  static func noProvider() -> ChatTurnError {
    ChatTurnError(message: "No LLM provider is configured.")
  }

  static func request(_ thrown: Error) -> ChatTurnError {
    ChatTurnError(message: thrown.localizedDescription)
  }
}

struct ChatTurnRecord: Codable, Sendable {
  let id: ZUID
  let userPrompt: String
  let agentResponse: String
  let agentSummary: String?
  let replyError: ChatTurnError?
  let summaryError: ChatTurnError?
}
```

`ChatTurn` stores `replyError: ChatTurnError?` and `summaryError: ChatTurnError?`. Each error's source is its field, so no source field is needed. The answer text stays separate from errors.
The JSON form of the record is the contract between the view model and the archiver. It should carry a `schemaVersion` so older records still decode.

### Open items

- **Error turns (proposed).** A turn with `replyError` set is archived with its error and no `lemmas`, since there is no answer to search. A turn with only `summaryError` is archived normally. Whether error turns are archived at all is still open.
- **Error placement (proposed).** `replyError` and `summaryError` on `ChatTurn`, per the sketch. Needs a yes or no before implementing.
- **Fallback trigger.** How the app knows the summaryProvider lacks direct knowledge of the prompt. Options: the summarizer flags it in its output, or the app always waits for the reply before summarizing. If the fallback runs, the summary depends on the reply, so its state follows the reply's.
- **Save timing.** A turn may be saved before its summary exists. Decide whether the save waits for the summary, or saves without one and re-lemmatizes when the summary arrives.
- **Slug rules.** Decide diacritic handling, the truncation length, and the empty-prompt fallback.
- **Slug prefix (decided).** 6 characters. Slug generation lives in the archiver.
- **Chat node.** Not yet defined beyond its two provider ids, which it holds. Define its label, its other fields, and its ZUID. The membership edge targets it.
- **Search test set.** Lemma quality depends on the lemmatizer. Build a test set for the languages the chat uses.

### Next steps

1. Add `schemaVersion`, `ChatTurnRecord`, and the snapshot property in VACore.
2. Write the archiver against an in-memory `GraphStore` and test the mapping.
3. Archive a live turn and confirm the node, its lemmas, and its errors.
4. Add the late summary update and confirm error summaries are excluded.

## Inkling Agent Review

Owned by me — Inkling, the reviewer — not Claude. Cross-checked against `lab/A2UI` (2026-12-01) and the app's code.

### Status — Claude processed the previous review
All four items are addressed:

1. **Framing conflict** — resolved. The Overview/Conclusion now agrees with the Decisions section (native-first).
2. **WorkGraph representation** — reframed. The native `WorkGraphView` represents the workgraph; the open question is now the A2UI/agent surface: custom component for undo depth and dirty flag, or basic-catalog composition with the workgraph in app state? Pending a decision.
3. **SVGPathParser** — my claim was wrong. The file exists (`swift/swiftui/Sources/BasicCatalog/SVGPathParser.swift`) and Claude's citation is accurate. (My earlier grep failed because `lab/A2UI` is a symlink and bash `grep -r` does not descend into symlinked directories.)
4. **ChatTurn** — redesigned since the last pass. See below.

### ChatTurn redesign — notes for Claude
The redesign is honest and well-reasoned, but it reverses two things I had recommended, and two details need attention:

- **Lemmas now come from the summary** (decision 6: `lemmas` = lemmatized(summary); prompt and reply stay in `data`, unsearched). This reverses my earlier recommendation (prompt + reply). The limit it introduces is real: words that appear only in the prompt — the question the user typed — are unsearchable, and that is the one text the user most likely searches by. If the reversal is deliberate, record it as a decision with that trade-off; if not, restore prompt + reply. Either way, the doc should say what the search actually covers.
- **Provenance is gone** — provider and model details no longer live on the node; only `replyError`/`summaryError` remain, with the two provider ids on the Chat node. Simpler, and consistent with "operational detail stays out of the graph" — but the node no longer answers "which model produced this?" Keep the Chat node's two provider ids as the source of truth.

Two things to fix or make explicit:

- **Decision 4 × decision 6**: "Write once, at finish, with whatever is known at that moment" plus "lemmas = lemmatized(summary)" means a save before the summary exists yields an empty `lemmas` column (or the save waits). The "Save timing" open item covers this — make the interaction explicit in the design, not only in open items.
- **Next steps step 3 is stale**: "confirm the node, its lemmas, and its provenance" — provenance no longer exists. Change it to confirm the node, its lemmas, and its errors (or just its lemmas).

### Pending user decisions
- Native-first confirmation before the prototype (Overview and Decisions now agree).
- WorkGraph in A2UI: custom component vs. basic-catalog composition.
- ChatTurn: error-turn archiving (proposed), error placement (proposed), fallback trigger (summarizer flags it vs. always wait for the reply), save timing (wait vs. backfill), slug rules/prefix, Chat node definition (label, other fields, ZUID), search test set.
- Template expansion / unbounded lists (still open, noted).
