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

Strategy: The purpose of ingesting an artifact as a graph is to represent the contents of that artifact in a graph that distills the content in a manner that affords efficient access and assimilation of knowledge by human or agent at different levels of detail on demand.
The ingestion produces consecutive Passage nodes for semantic units (e.g., header, paragraph) that comprise the document.  
Each Passage is generally associated with a brief, LLM-generated summary during ingestion.
Passage nodes are therefore atomic units of summary/data information that serve as the basis for creating arbitrary serializable knowledge graphs during future inference exploration.
Since node data is bijective with an exact portion of the ingested artifact, no information is lost.
Since the data is summarized, Passage.summary facilitates rapid conceptual alignment, while node.data provides a complete reference of the original passage in the source artifact.
The summary/data organization of passage nodes can therefore help reduce context bloat and facilitate a "tell me more" style of working with artifacts.

Example: in a SQL representation of the graph with one row for each node, passages can participate in graph search directly by permitting search of lemmas and/or summaries of nodes.

## Artifact node (Swift: implemented, not yet aligned with this design)

Note: the current `MarkdownIngester` implements the old mapping — `zuid`/`slug` from the front matter, `contentRef`/`contentHash`/`stale` in `data`. It is not yet aligned with this design.

`MarkdownIngester` (`VACore/Sources/VACore/MarkdownIngester.swift`) turns one file into one `Node`:

- `zuid` and `slug` are graph-side — assigned by the graph (or chosen by the caller). They are never required to come from the front matter; the document's own metadata is not the node's identity.
- `labels`: `Markdown`, `Artifact`.
- `summary`: the model's summary of the body. The YAML front matter is never summarized.
- `lemmas`: built from the summary with the caller-owned `Lemmatizer`. See `07XKsd-Graph-Search-with-Lemmas.md`.
- `data`: the YAML front matter — the document's own metadata, stored whole. The body is not in the artifact's `data`; it lives in the passage nodes.
- `dataSignature` (optional): a captured signature of the node's `data`, for validation. The granularity is an application concern.

The summary comes from `LLMProvider.summaryPrompt` (1–3 sentences, omitting data, greedy: deterministic, so the same input gives the same summary).

## Passage nodes (proposed, not implemented)

- Split the artifact body at blank lines. Each passage is one node. Its `summary` is an automated, LLM-generated summary of 1–3 sentences.
- Passages can be of different types (e.g., `Passage.YAML`, `Passage.text`, `Passage.Table`, etc.). The type is not yet defined.
- Its `data` is the passage's content — the text, stored whole.
- Passages are created when the artifact is loaded and are session-lifetime (ephemeral).
- Creation is top to bottom, so passage `zuid`s follow document order (see [[Edges and order]]).
- Open: short passages (headings, list items, table rows) and structural blocks (code blocks split by blank lines) need a rule. Not decided.
- Open: passage `slug`. Candidates are the ZUID prefix plus the first N words, or an embedded key term. Both fit the slug rule in the graph model.

## Edges and order (proposed)

- Edge: `Artifact → Passage`, one per passage. The edge type is not defined in the graph model. Open: a sketch-only type, or a model change first.
- Order: Artifact passage nodes zuids are comparable in ingested document order.
- The traversal — artifact root, then its passages in edge order — is the precise traversal that orders the collection of `data` records. Header, then each passage, in document order, is the bijection to the document.
- The ingested artifact graph will be a tree whose pre-order traversal (children in edge order) can be used to reproduce the original artifact.
- Open: cross-process order. Not needed for the current trial.

## Other ingesters (TBD)

- **TypeScriptIngester:** TBD. The TypeScript side has `ZUID` in `nx-nameforma` and no ingester for Markdown artifacts in this repo yet.
- **Other languages or formats:** TBD.

## Open questions

- Short-passage and block-boundary rule ([[Passage nodes]]).
- Passage `slug` form ([[Passage nodes]]).
- Edge type: sketch-only or model change ([[Edges and order]]).
- Whether a passage's handle must survive a reload ([[Passage nodes]] and [[Edges and order]] imply it does not).
- The exact shape of the artifact's `data` (parsed header vs. raw text) ([[Artifact node]]).
- The exact shape of the passage's `data` (string vs. map) ([[Passage nodes]]).
- Passage type: how passages are classified (e.g., `Passage.YAML`, `Passage.text`, `Passage.Table`) and where the type is stored (labels, `data`, or elsewhere) ([[Passage nodes]]).

## References

- `doc/07XHfd-Application-Graph-Model.md`: node and edge contract.
- `doc/07XNJx-ZUID-A-FuzzyID-for-Humans.md`: ZUID creation, ordering, bulk ingestion (§2.1, §6).
- `doc/07XKsd-Graph-Search-with-Lemmas.md`: lemma stream for node search.
- `doc/07XN1j-ChatTurns-and-Provenance.md`: artifact mapping and lemma-source decision.
- `doc/07XQ0b-Neo4j-Relate-GraphStore.md`: Relate trial and passage ideas.
- `VACore/Sources/VACore/MarkdownIngester.swift`: Swift artifact ingester.
- `scripts/summarize.sh`: development-time summary tool that uses `fm`, so agents can get a summary during development. The app does not use it; it calls the Swift API directly.
