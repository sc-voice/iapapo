---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "ChatTurn is the atomic graph node for all assistant queries as it represents the the assistant's contact with new information. ChatTurn is perhaps the atomic unit of cognition that binds a short phrase (the prompt) with a larger context. And that larger context, the provenance of the answer, comprises the graph model itself as well as the replies of one ore more information providers. In a graph model, provenance comprises all the links to the individual provider nodes."
slug: "07XN1j-ChatTurns-and-Provenance"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-02
zuid: 07XN1jzdJBeC7KxFTBFhcG
---

# ChatTurns and Provenance

## Overview

A ChatTurn is the atomic node for every assistant query. It is where the assistant takes in new information from the user. A short prompt binds to a larger context, and that context is the answer's provenance.

The user sees one assistant. To the user, a prompt is a way to get information, whether the answer comes from the graph, from one provider, or from several.

This doc covers how turns relate to their sources, how knowledge becomes durable, and how search and compaction use that structure. The ChatTurn fields and error handling are in [07XLe2](07XLe2-A2UI-for-Graph-Models.md).

## The ChatTurn as a unit

- **Prompt.** The short phrase the user typed, kept as typed.
- **Answer.** The reply from the defaultProvider, and the summary from the summaryProvider.
- **Context.** The links that say where the answer came from.

A ChatTurn is the unit of cognition: a prompt bound to its answer and its sources.

## Provenance has three sources

1. **The graph itself.** A prior ChatTurn that answers the same question. A repeated question reuses it unless the user asks again on purpose.
2. **The summaryProvider.** A small local model answering from its own knowledge, or summarizing the reply when it has no knowledge of the prompt.
3. **The defaultProvider.** The main model, which produces the full reply.

These are different kinds of source, so they are recorded differently.

## Inherited provenance

Provider identity is inherited, not linked per turn.

- **Chat membership.** A ChatTurn belongs to a Chat, so it is implicitly linked to the providers that were active in that Chat. The Chat node holds the two provider ids as fields. No Provider node is needed; one is added only if providers need durable identity of their own.
- **Graph provenance is conditional.** A turn is linked to the graph only when retrieval actually used it. An implicit link to the graph would be false for turns that did not retrieve.
- **Chat membership is a weak signal of importance.** It is not a link to knowledge. Many turns in a Chat suggest an active topic.

This keeps per-turn link counts low. Explicit links are added only where they carry meaning, as the next sections describe.

## Reuse and proxies

- **Reuse** is an edge from the new turn to the original turn. The new turn is a proxy for the original, as decided in the ChatTurn section of [07XLe2](07XLe2-A2UI-for-Graph-Models.md).
- **A proxy marks a critical fact.** The original is the node someone relied on, so the edge is a real signal.
- **Hubs are derived.** A hub is a node with many incoming proxy or derived edges. It is a count over existing edges, not stored state.
- **Proxies do not compete in search.** A proxy has no `lemmas` and carries the `Proxy` label.

## Durable knowledge

Chats are ephemeral. They can be compacted or deleted, so anything that must outlive them has to be promoted into its own nodes.

### Artifact nodes

Durable knowledge takes several forms, and each form is an artifact node:
- **Markdown.** A document written during an interaction, such as the notes in this repo.
- **SourceFile.** A source file in a project. A project maps to many SourceFile nodes through the membership rule.
- **Others.** Images, documents, and similar artifacts can follow the same pattern.

An artifact node is a representation of its content. It holds what search and linking need: a name, a summary, `lemmas`, and a reference to the content. It records a content hash or version, so a change to the content can be detected.

### Levels of durability

1. **Ephemeral.** Chat and ChatTurn. These are conversation and can be compacted.
2. **Crystallized.** Markdown and SourceFile nodes. They are durable and outlive the chat that produced them.
3. **Content.** The artifact itself, such as a file on disk or in a repo. It can be much larger than its node, and the graph does not need to hold it.

### Derived-from edges

A crystallized node links to the turns and Chat it came from with derived-from edges. A document comes from a few turns, so this adds few edges, and it is the durable provenance.

### Staleness

When an artifact's content changes, the node and its derived-from edges can describe old content. The node is marked stale until it is re-derived. The re-derivation rule is open.

## Search returns a set

Graph search can match several nodes, unlike a single provider's reply. Results can mix Markdown nodes, SourceFile nodes, ChatTurns, and proxies, so ranking needs more than the lemma score.

- **Derived-from collapses duplicates.** If a turn is derived from a document, the document is the result, and the turn is supporting evidence.
- **Proxies are excluded.** They carry the `Proxy` label and do not appear as results.
- **Hubs break ties.** When scores are close, a node with many incoming proxy or derived edges ranks higher.

## Compaction

Compaction moves knowledge from ChatTurns into crystallized nodes and keeps the derived-from edges. Hubs and crystallized nodes are what survive. A Chat's own turns can be compacted once their knowledge is crystallized.

Compaction ranks by reuse, but it never deletes a turn on zero reuse alone. A turn with no proxies may still be the source of a later summary.

## Open questions

- **Fixed providers per Chat.** Inherited provenance holds only if a Chat keeps the same providers throughout. A provider change should start a new Chat.
- **Retrieval before generation.** Whether a prompt always searches the graph first, and how a close match is offered to the user.
- **Reuse threshold and freshness.** When a prior answer is close enough to reuse, and when it is too old to reuse.
- **Re-derivation of stale nodes.** When and how a changed artifact is re-derived, and what happens to its derived-from edges.
- **Full-text search over large artifacts.** A node's `lemmas` come from its summary, so a term that appears only deep in a file does not match. Whether to index full content is open.

## Attention and windows (draft)

Status: draft. "Attention" is not yet defined precisely. This section records the direction, not a settled design.

- **Provenance as a window.** Provenance may be what was attended to within a span of time: a Chat, a day, or a week. A node belongs to the windows in which it was attended to, instead of storing a link to each source.
- **Windows are durable.** A Chat is the first window, not the only one. A window must outlive its Chat, so a Chat is promoted to a durable window node when it ends.
- **Attention decays and is reinforced.** A node's relevance is a function of how recently it was attended to and how often it was reinforced. Decay is computed at query time, so it changes without a write.
- **Reinforcement comes from inspection and reuse.** Viewing a node, or reusing it through a proxy, is reinforcement. This resembles interval-based memorization: each reinforcement extends the interval before decay matters again.
- **Attention belongs to a user.** Windows and reinforcement are per user, so the same node can be relevant to one user and cold for another. A node's shared structure is common; its attention state is per user.
- **Hubs emerge from attention.** A hub is a node reinforced heavily across many windows.

Open:
- Whether reinforcement events are graph data or log data. They are the attention record, but at high volume.
- Whether to store a count per node per window, which keeps storage small but loses the timing that decay needs.
- Whether the windows can answer "what was attended to last week?" from window membership alone.
- The decay function itself.

## Self-validation: docs as artifacts

The GraphStore prototype is validated by loading the docs in `doc/` as artifact nodes. The test checks how well the model represents itself.

### Setup
- Each doc becomes a Markdown artifact node. The zuid and slug come from its front matter, `contentRef` is its path, `contentHash` is its file hash, and `stale` starts as false.
- Labels are `Markdown` plus the artifact label. The lemma source for artifacts is the stored summary (see below).
- Markdown links and References entries become authored `REFERENCES` edges.
- This conversation is loaded as a Chat with its ChatTurns, so the ChatTurn design is tested too.

### Acceptance questions
The store must answer these. Nothing is read off the docs by hand.
1. Does each doc's front-matter ZUID parse, and does `getNode(bySlug:)` resolve each slug?
2. Does a search for "Proxy" return the ChatTurn doc and the graph model doc, and exclude nodes with the `Proxy` label?
3. Does `deleteNode` refuse a doc that has incoming references or derived-from edges?
4. After editing a doc, does its `contentHash` change and its `stale` flag become true?
5. After a replayed sequence of reuses and derivations, do incoming usage-edge counts match the replay, and does search tie-breaking follow them?
6. Are authored `REFERENCES` edges counted separately from usage edges, so authorship does not inflate hub rank?

Hubs are not declared. Question 5 asks whether they emerge from the replayed usage.

### Gaps the test is expected to expose
- **Slug prefix (resolved).** 6 characters, because the slug is the filename. The test checks that each doc's slug equals its filename stem.
- **Lemma source for artifacts (resolved).** The stored summary. One source, no union logic — adding the heading (or the body) to the lemma input later is a small ingester change if search proves inadequate. Trade-off: search quality depends on the model's summary, so proper nouns or exact titles may not survive it, and a term that appears only deep in a file does not match (see "Full-text search over large artifacts").

## References

- [A2UI for Graph Models](07XLe2-A2UI-for-Graph-Models.md), ChatTurn section
- [Application Graph Model](07XHfd-Application-Graph-Model.md)
- [Graph Lemmatizer](07XKsd-Graph-Lemmatizer.md)
- [WorkGraph as the new Chat](07XLkJ-WorkGraph-as-the-new-Chat.md)
