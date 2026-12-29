---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
name: DirectoryGraph API
summary: "Public API surface of DirectoryGraph — the live projection of a directory onto an InMemoryGraph, exposed as a Graph conformance. Renamed from DirectoryWatcher."
slug: "07Xy0V-DirectoryGraph-API"
status: "reference"
type: "nameforma.md"
zuid: 07Xy0VkV4gPBaihVjiAf2X
---

# DirectoryGraph API

## A: Overview

`DirectoryGraph` is the live projection of a directory onto an `InMemoryGraph`: one node per directory and file, one `contains` edge from each parent to each child, kept in sync by a foreground-only poll loop. It is the class the app holds over the iCloud Snapshots folder behind the outline sidebar's Projects section.

It is a **live projection, not a store**. The graph is the directory's truth, reconciled incrementally on each scan — a changed file costs one node update, not a rebuild. The `Graph` conformance delegates to the internal graph, so mutations work locally but are **in-flight and non-durable**: the next reconcile overwrites or deletes them to match the directory.

Scan conventions (shared with the RootedTree-based scan and `DirectoryGraph`):
- labels are `Directory` / `File`
- edge type is `contains`
- `data` carries `path` (relative to the root), `kind`, `mtime` (ISO 8601) and `size` (files only)
- symlinks are skipped; hidden files are skipped when `hideHiddenFiles` is set; files whose size is unknown are treated as dataless iCloud placeholders and skipped
- the root is always present, always a `Directory` node named for the root's basename

The class exists: it was renamed from `DirectoryWatcher` and now exposes the `Graph` conformance. This document records the public surface; it was drafted as the handoff for that rename (see AA and AB).

### AA: Source file

- AA1: `VACore/Sources/VACore/DirectoryGraph.swift` — the source (renamed from `VACore/Sources/VACore/DirectoryWatcher.swift`).

### AB: Working context (handoff for the new session)

**Task list (in order):**
- AB1: Rename `DirectoryWatcher` → `DirectoryGraph` and `DirectoryWatcherError` → `DirectoryGraphError` in `VACore/Sources/VACore/DirectoryGraph.swift` (rename the file) and in `VACore/Tests/VACoreTests/DirectoryGraphTests.swift` (rename the file). **Done.**
- AB2: Add the `Graph` protocol conformance: `actor DirectoryGraph: Graph`, forwarding every `Graph` method to the internal `InMemoryGraph` (all-or-nothing `apply` is about the graph, not about durability). **Done.**
- AB3: Update the `DirectoryWatcher` row in `doc/07Xtci-Project-Overview.md` ("Other" table) to the new name. **Done.**
- AB4: This document is the handoff for the new session; do not start the rename without confirming the scope with the human. **Scope confirmed by the human; the rename executed.**

**Decisions made:**
- AB5: Live projection, incremental reconcile — never rebuild the graph on a change.
- AB6: Mutable via delegation; documented as in-flight/non-durable.
- AB7: Foreground-only polling; the app holds a single `DirectoryGraph` over the iCloud Snapshots folder, started by `OutlineModel` and stopped by `stop()`. Per-project graphs and stop-others are not implemented yet.
- AB8: One `contains` edge type; the tree is the graph's contains-edges rendered (no separate RootedTree artifact).
- AB9: No `FileTree` — the live projection is the only class.

**Decisions on the former open items:**
- AB10: `graph` is private; the `Graph` conformance is the only public surface. **Resolved** (2026-12-28).
- AB11: One `.directoryChanged` per pass that changed, as today. **Resolved** (2026-12-28).

## B: CLI

None — `DirectoryGraph` is a library, not a CLI.

## C: API inventory

### CA: Initializer and Properties

- CA1: `DirectoryGraph.init(root: URL, config: Config = .init())` — stores the root and config. Performs no I/O.
- CA2: `Config` — a `Sendable` struct: `interval: Duration` (default `.seconds(2)`), `hideHiddenFiles: Bool` (default `true`). Read on each pass, so changes apply at once.
- CA3: `root: URL` — the directory being tracked.
- CA4: `graph: InMemoryGraph` — the live projection, **private**; the app queries it via the `Graph` conformance.
- CA5: `events: VAEventStream` — the stream of change events emitted when a pass changes the graph. Finished by `stop()`.
- CA6: `lastError: DirectoryGraphError?` — `private(set)`; the error of the most recent failed pass, cleared on a successful pass.

### CB: Methods

- CB1: `start()` — starts the foreground poll loop. Does nothing if already running.
- CB2: `stop()` — stops the loop and finishes the events stream.
- CB3: `setInterval(_ interval: Duration)` — changes the poll interval; takes effect on the next tick.
- CB4: `setHideHiddenFiles(_ hideHiddenFiles: Bool)` — changes the hidden-file filter; takes effect on the next pass.
- CB5: `setForeground(_ foreground: Bool)` — the loop only scans while the app is foreground; backgrounding pauses polling, foregrounding resumes it on the next tick.
- CB6: `scanOnce() async throws -> Bool` — runs one reconcile pass; returns true when the graph changed. Used by tests and by the loop.
- CB7: The `Graph` conformance — all forwarding methods, listed in CE.

### CC: Types

- CC1: `Config` — `interval`, `hideHiddenFiles` (see CA2).
- CC2: `DirectoryGraphError` — see CD.

### CD: Errors

`DirectoryGraphError` — `Error, Equatable`.

- CD1: `notADirectory(String)` — the root is missing or not a directory.

### CE: Other public API

- CE1: `Graph` conformance — `actor DirectoryGraph: Graph`. Every method forwards to the internal `InMemoryGraph`: `createNode`, `getNode`, `updateNode`, `deleteNode`, `createEdge`, `updateEdge`, `getEdge`, `deleteEdge`, `edges(from:type:direction:)`, `countEdges(to:type:)`, `findNodes(filter:options:)`, `fullTextSearch(_:labels:limit:)`, `apply(_:)`.
- CE2: Mutations are in-flight and non-durable — the next reconcile overwrites or deletes them. The `Graph` protocol's ordering/refusal rules (ascending zuid order, protected-edge refusal, endpoint checks) hold exactly as the backing `InMemoryGraph` implements them.

## Z: End Matter

### ZA: References

- ZA1: `VACore/Sources/VACore/DirectoryGraph.swift` — the current implementation (renamed from `DirectoryWatcher.swift`).
- ZA2: `doc/07XwAT-Graph-API.md` — the Graph protocol this conformance implements.
- ZA3: `doc/07Xtci-Project-Overview.md` — the layout and the "Other" table row.
- ZA4: `doc/07XwJj-RootedTree-API.md` — the API reference precedent this document follows.
- ZA5: `doc/07XtSM-Snapshot-iCloud.md` — the iCloud sync design; the snapshot folders the graph tracks.
