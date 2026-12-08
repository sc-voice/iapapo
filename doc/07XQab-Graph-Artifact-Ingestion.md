---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "How Markdown artifacts become graph nodes, passages, and edges"
slug: "07XQab-Graph-Artifact-Ingestion"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-04
zuid: 07XQabEMXgJD79EGf7uGdl
---

# Graph Artifact Ingestion

Status: draft. This doc tracks how a Markdown artifact becomes graph nodes, passages, and edges. It collects decisions that are documented elsewhere and marks open questions. Nothing here is decided unless it cites a decided doc.

## 1. Artifact node (Swift: decided, implemented)

`MarkdownIngester` (`VACore/Sources/VACore/MarkdownIngester.swift`) turns one file into one `Node`:

- `zuid` and `slug` come from the front matter; both are required.
- `labels`: `Markdown`, `Artifact`.
- `summary`: the model's summary of the body. The YAML front matter is never summarized.
- `lemmas`: built from the summary with the caller-owned `Lemmatizer`. See `07XKsd-Graph-Search-with-Lemmas.md`.
- `data`: `contentRef` (path), `contentHash` (SHA-256 of the file), `stale` (false), `name` (first `# ` heading), `summary`, and `updated` if present.

The summary comes from `LLMProvider.summaryPrompt` (three sentences, omitting data, greedy). The on-device path is `scripts/summarize.sh`, which uses `fm`; it is not identical to the app path, and the cause is unverified.

## 2. Passage nodes (proposed, not implemented)

- Split the artifact body at blank lines. Each passage is one node. Its `summary` is the passage text, since a passage is short enough to stand as its own summary.
- Passages are created when the artifact is loaded and are session-lifetime (ephemeral).
- Creation is top to bottom, so passage `zuid`s follow document order (see §3).
- Open: short passages (headings, list items, table rows) and structural blocks (code blocks split by blank lines) need a rule. Not decided.
- Open: passage `slug`. Candidates are the ZUID prefix plus the first N words, or an embedded key term. Both fit the slug rule in the graph model.

## 3. Edges and order (proposed)

- Edge: `Artifact → Passage`, one per passage. The edge type is not defined in the graph model. Open: a sketch-only type, or a model change first.
- Order: sort the artifact's edges by `to_zuid`. Passages are created in document order, and the default ZUID constructor is monotonic within one process, so this gives document order. No ordinal field is added.
- Open: cross-process order. Not needed for the current trial.

## 4. Bulk creation and uniqueness

- Passage IDs use the explicit path, `create(millis:sequence:signature:)`, with the artifact's signature and a locally stepped `(millis, sequence)`. This path takes no lock; the caller owns uniqueness and order. See `07XNJx-ZUID-A-FuzzyID-for-Humans.md` §6, "Bulk ingestion".
- The rule holds only if one process ingests each artifact.
- Throughput: the shared generator's lock serializes default `ZUID()` calls in one process. The bulk path avoids it. The cost of the lock is not measured.

## 5. Other ingesters (TBD)

- **TypeScriptIngester:** TBD. The TypeScript side has `ZUID` in `nx-nameforma` and no ingester for Markdown artifacts in this repo yet.
- **Other languages or formats:** TBD.

## 6. Open questions

- Short-passage and block-boundary rule (§2).
- Passage `slug` form (§2).
- Edge type: sketch-only or model change (§3).
- Whether a passage's handle must survive a reload (§2 and §3 imply it does not).
- Lock throughput under heavy concurrent ID creation (§4).

## References

- `doc/07XHfd-Application-Graph-Model.md`: node and edge contract.
- `doc/07XNJx-ZUID-A-FuzzyID-for-Humans.md`: ZUID creation, ordering, bulk ingestion (§2.1, §6).
- `doc/07XKsd-Graph-Search-with-Lemmas.md`: lemma stream for node search.
- `doc/07XN1j-ChatTurns-and-Provenance.md`: artifact mapping and lemma-source decision.
- `doc/07XQ0b-Neo4j-Relate-GraphStore.md`: Relate trial and passage ideas.
- `VACore/Sources/VACore/MarkdownIngester.swift`: Swift artifact ingester.
