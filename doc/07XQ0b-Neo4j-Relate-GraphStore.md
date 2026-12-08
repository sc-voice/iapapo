---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XQ0b-Neo4j-Relate-GraphStore"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-04
zuid: 07XQ0b2O5plDVOs8UyIMwn
---

# Neo4j Relate GraphStore Trial

## Overview

Trial: use Relate (the embedded, Cypher-queryable property-graph engine,
[the Relate repository](https://github.com/relatedb/relate)) as a local store, and see what it takes
to ingest this project's `doc/` tree. This is not the application's
`GraphStore` — it is a separate graph over the document tree, used to learn
what Relate offers and costs.

### What was done (2026-12-04)

- Built the `relate` CLI from source at [github.com/relatedb/relate](https://github.com/relatedb/relate)
  (`cargo build --bin relate`, v1.4.1, toolchain 1.99.1).
- Built the `fs-to-graph` extension crate
  (`cargo build -p relate-fs-to-graph --bin fs-to-graph`) and installed it
  locally via the documented `extension install --from` tier:
  `lab/relate-ext/fs-to-graph/` (a local package dir: the committed
  `extension.json` manifest plus the built `fs-to-graph` executable).
- Created the store directory `lab/db-relate/` (gitignored under `lab/`).
- Ingested the document tree:
  `relate run fs-to-graph doc --database lab/db-relate`
  → `imported 1 folders, 14 files (14 CONTAINS edges) into the store`.
- Verified by query: `MATCH (f:File) RETURN count(f) AS files` → 14;
  `MATCH (f:File) RETURN f.path ORDER BY f.path` lists all 14 docs;
  fulltext works:
  `MATCH (f:File) SEARCH f IN (FULLTEXT INDEX file_content FOR 'graph' LIMIT 3) RETURN f.path`
  → 3 hits (the Lemmatizer and Application Graph Model docs among them).

### Store layout

`lab/db-relate/` is a Relate store directory: `.relate/`, `wal/`, `nodes/`,
`relationships/`, `manifest.json`, plus `.cypherlite.lock` /
`.cypherlite.writer`. Durable through an fsync'd WAL with Parquet-style
checkpoints; a single `.rl` bundle is also possible (`-d friends.rl`).

### Observations

- Relate is single-process, one graph per store, in-memory under the hood,
  with one graph per statement — not a server, not multi-tenant.
- It is a document/tree store with a fulltext index, not the application's
  Node/Edge graph: `(:File)`/`(:Folder)`/`[:CONTAINS]`, not `Node`/`Edge`.
  Our `Node` (zuid, labels, slug, summary, lemmas, data) would need an
  adapter and a Cypher mapping — not a drop-in `GraphStore`.
- The importer is an extension that must be built and installed first;
  the documented install tier for local sources is `--from DIR`.
- The CLI prints a telemetry notice: anonymous usage metrics are collected
  by default (opt out with `relate telemetry off`). Not disabled here.
- `lab/` is gitignored in this repo, so the store and the extension package
  dir never enter the tree.

### Verdict

Relate works well for what this trial needed — a durable, searchable local
graph of `doc/` — and it is a credible later deep-query backend (multi-hop
queries, pattern queries). It is not, today, the application's graph store:
the schema, identity rules, batching semantics, and deletion rules differ
from the graph model. GraphStoreSQLite remains the first implementation;
Relate stays deferred until multi-hop queries outgrow SQL.

### Follow-up: in-app embedding

- Correction to the verdict above: Relate is embeddable in an Apple app. It
  ships a Swift client (`clients/swift/`, with tests) built on the
  `relate-ffi` C FFI library; `docs/design/swift-apple-platforms.md` marks it
  implemented under ADR-0433. Relate is therefore a candidate in-app
  `GraphStore` backend, not only a server or CLI.
- Costs noted in that design doc:
  - Binary size: about 74 MB static archive per iOS slice before dead-stripping (parquet and arrow included).
  - Durability on iOS: the barrier falls back to `sync_all` (`F_FULLFSYNC`), slower than the macOS `F_BARRIERFSYNC` path.
- Unchanged: the schema, identity, batching, and deletion rules differ from the `Node`/`Edge` model, so an adapter is still required.
- Thoughts:
  - SQLite stays the first implementation. It is smaller, native to Apple platforms, and already behind `GraphStore`.
  - Relate becomes worth a prototype if multi-hop queries become the bottleneck, or if its native graph queries and fulltext outweigh the binary size and iOS fsync cost.
  - Next step, if pursued: build an adapter spike against the `GraphStore` protocol and measure binary size, iOS fsync latency, and the `=~` and `CONTAINS` search paths on real lemma data.

### Trial results: passages and graph queries (2026-12-04)

A second store, `lab/gs-relate/db`, was built as a sketch of the `GraphStore` node and edge model.

- **Nodes:** 11 artifact nodes (`Node:Markdown:Artifact`), each with a summary, a lemma stub, and a content hash. 133 passage nodes (`Node:Passage`) from two artifacts: `07XNJx` (85 passages) and `07XHfd` (48 passages).
- **Edges:** one `passage` edge from each artifact to each of its passages, 133 in total. Edge order is by `to_zuid`, which follows document order because passages are created top to bottom with the explicit-field path.
- **Passage slugs:** the 5 characters of the passage `timeId()` after the 6-character prefix, then the first 4 words of the passage text, column headers for tables, or heading text for headings.

Queries that ran, all in Cypher:
- Token search on the lemma stub: `zuid` matches 41 nodes; `graph` matches 18.
- Two-term AND: `zuid` and `graph` together match 4 passages, all from the Graph Model artifact.

  ```cypher
  MATCH (n:Node)
  WHERE n.lemmas CONTAINS ' zuid ' AND n.lemmas CONTAINS ' graph '
  RETURN labels(n) AS labels, n.slug
  ORDER BY n.slug
  ```

- One-hop traversal from passage back to artifact, returning the same 4 passages with their artifact:

  ```cypher
  MATCH (a:Artifact)-[:passage]->(p:Passage)
  WHERE p.lemmas CONTAINS ' zuid ' AND p.lemmas CONTAINS ' graph '
  RETURN a.slug AS artifact, p.slug AS passage
  ORDER BY artifact, passage
  ```
- Prefix lookup on slug: `WHERE p.slug STARTS WITH 'sx0X4'` returns one passage with its summary.

What the trial showed:
- Summary-text search and token-stub search returned different sets. A case-sensitive search for `' ZUID '` in summaries found 11 passages, while the token stub for `zuid` found more, because the stub also matches words next to punctuation.
- Traversal is the step that tied the answer back to its source document. The artifact matched no term itself, so it appeared only through the edge.
- The lemma stub has known gaps. It keeps inflected forms as written, so `ZUIDs` does not match `zuid`. It lowercases IDs inside the text, which can merge IDs that differ only in case. Summaries stand in for lemmas until a real lemmatizer is used.
- Slug suffixes repeat about every 15 seconds of ID time. The lab loader's IDs advance by sequence, not wall clock, so a collision needs about 62 million passages from one artifact. A production bulk path that follows wall clock would need its ingestion to stay under about 15 seconds, which is not yet measured.

Not measured by this trial: binary size, iOS fsync latency, and lemma-stream quality on real text. Those are the costs in the follow-up above.

Open for a later discussion: ZUIDs inside lemma streams lose their case, which merges IDs that differ only in case. ZidSpace (`nx-scv/pkg/nameforma/src/zid-space.ts`) may help with that, but zids are session-local and are not stored in `lemmas` (see `doc/07XLkJ-WorkGraph-as-the-new-Chat.md`), so it is not a direct fix. Not decided.

Decision still open: whether Relate's query strengths outweigh its size and durability costs. Until that is decided, `GraphStoreSQLite` remains the first implementation.

Agent-written queries: Cypher suits agents better than SQL for graph patterns, but the first backend cannot run it. Any agent access should be read-only, with row, hop, and time limits, and writes should stay behind `GraphStore`. The model would need updating before that is built.

## References

- [Relate repository](https://github.com/relatedb/relate): README, `docs/limitations.md`, `docs/adr/0157-fs-to-graph-import.md`, `docs/api/extensions/install.md`
- `doc/07XHfd-Application-Graph-Model.md` — the graph model contract (Node/Edge, schema, deferred deep-query backend)
- `doc/07XPz2-GraphStoreSQLite-Application-Graph-Model.md` — GraphStoreSQLite design (the app's store)
- `lab/db-relate/` — the trial store (gitignored)
