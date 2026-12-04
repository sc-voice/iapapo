---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XLkJ-WorkGraph-as-the-new-Chat"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-01
zuid: 07XLkJHeUEr9isyRv50W31
---

# WorkGraph as the new Chat

## Overview

A chat is linear. That was useful for the first generation of agent interfaces, but knowledge is better managed as a graph. The WorkGraph is the proposed replacement: the working artifact that grows over an interaction, with its own zid space. The chat transcript becomes one projection of it, not the store.

This doc records the framing and its consequences. The graph model is in [07XHfd](07XHfd-Application-Graph-Model.md). The native view is in [07XLe2](07XLe2-A2UI-for-Graph-Models.md). Search rules are in [07XKsd](07XKsd-Graph-Search-with-Lemmas.md).

## Why a graph instead of a chat

- **Structure.** A chat has one axis, time. A graph has typed relations, so a fact can connect to its source, its people, and its topic without repeating them.
- **Reuse.** A node written in one exchange can be linked from later ones, instead of being restated.
- **Projection.** The transcript is one view of the graph, ordered by ZUID. The graph stays the memory; the transcript is one view, as the graph model already says.

The first concrete step is archiving a finished `ChatTurn` as a node. See the ChatTurn section in [07XLe2](07XLe2-A2UI-for-Graph-Models.md).

## Growth

The WorkGraph grows incrementally over an interaction. Each new node gets a ZUID, and a zid when it is first shown. Growth is the normal case, not an exception, so the design has to hold up as the graph gets large.

## Zids

A zid is a short, case-insensitive handle to a ZUID. It is what a person or agent says or types to refer to a node.

- **Session-local.** A zid is a handle, not an identity. It is not stored in the graph, in `data`, or in `lemmas`. The ZUID is the identity.
- **Per WorkGraph.** Each WorkGraph has its own zid space, so zids stay short for that graph's size.
- **Lazy.** A zid is allocated when the node first appears in a view. The root of a tree gets one; its children get one when the user expands them.
- **Deterministic.** The candidate zid is a substring of the node's own ZUID timestamp, so it depends on the node, not on the view history. Only collisions depend on order. Given the same nodes and the same display order, a fresh session produces the same zids, so zids need not be persisted.
- **Not sortable.** The candidate comes from the low-order millisecond bits of the timestamp (characters 5–7 of the 10-character `timeId`), so zid text has no relation to creation order. A 3-character zid also wraps about every 262 seconds (2^18 ms). Order by ZUID, never by zid text. The zidspace may need a comparator for this case, so that any ordering it exposes is by ZUID.
- **Not preserved across invocations.** Consistent use produces consistent zids, but nothing is saved between sessions. The zid rules are first tested in a prototype, `ZidSpace` in `nx-scv/pkg/nameforma/src/zid-space.ts`. The prototype is not the reference: the Swift implementation is re-specified here and built to this spec, including the ZUID-ordering comparator.

## Context explosion

Context explosion is the main risk, for both the agent and the human. A larger graph has combinatorially more paths. Past a point, the agent can't fit the graph in context, and the human can't read a view of it.

Principles that follow from the design:

- **Focus.** Show and reason over a focus subgraph, bounded by a hop limit. Everything else stays out of context.
- **Bounded traversal.** Traversal has depth and row caps. This is the same argument for a deep-query primitive, and it is stronger now.
- **Summaries as compression.** A node's summary lets the agent read a neighborhood without reading every node in it.
- **Ranked results.** Search returns results ordered by lemma score, with a limit, so a large WorkGraph doesn't flood the view.
- **Lazy zids.** Only the nodes that have appeared get zids, so the zid index stays small for both human and agent.

## Open questions

- **Collisions.** Candidates repeat in two cases: nodes created within the same millisecond, and nodes created about 262 seconds apart (the low-order millisecond bits wrap). Collisions are resolved by extension, which reaches the sequence characters. Among displayed nodes they behave like birthday collisions, not as a structural problem. The rate is unmeasured; test it with batch-created and imported data before relying on short zids.
- **Allocation order.** To make zids fully deterministic, allocate a batch in ZUID order, not display order. This is a proposed rule, not yet implemented.
- **Release policy.** Keep a zid for the whole session, or release it when a node leaves the view. Releasing keeps the space small; keeping avoids a changed zid when the user returns to a node.
- **Focus rules.** How the focus node and hop limit are chosen, and whether the user or the agent sets them.
- **Minimum zid length.** The prototype defaults to 3. Pick a value explicitly in the Swift spec.
- **Swift port scope.** The spec needs: the candidate rule, the extension rule, the ZUID-ordering comparator, release policy, and the reverse lookup from zid to ZUID for spoken input. The prototype is a behavioral reference for tests, not a source to copy.

## References

- [Application Graph Model](07XHfd-Application-Graph-Model.md)
- [A2UI for Graph Models](07XLe2-A2UI-for-Graph-Models.md)
- [Graph Search with Lemmas](07XKsd-Graph-Search-with-Lemmas.md)
- `ZidSpace`: `nx-scv/pkg/nameforma/src/zid-space.ts`
