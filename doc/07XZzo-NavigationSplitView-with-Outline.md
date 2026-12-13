---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XZzo-NavigationSplitView-with-Outline"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-11
zuid: 07XZzoGNmauDLmaGAjkD7p
---

# NavigationSplitView with Outline

The core user experience of the application is the use of a NavigationSplitView that provides a customizable outline perspective in the sidebar that controls presentation in the detail pane of the NavigationSplitView.
The application itself maintains a locally serialized user knowledge graph on behalf of the user.
The outline displays a root node designated by the user (e.g., label: "Home") with user-designated descendant edge labels (e.g., "contains").
The outline is therefore parametrized in UserSettings and the user can freely change their outline perspective at any time.

The app moves from a root `TabView` to a `NavigationSplitView` (NSV) whose sidebar is an outline built from a graph. iPad is the primary design target. iPhone is deferred.

## Decisions so far

- **No prototype.** The tab view is being replaced, so the NSV is built in the app directly. A separate prototype would be throwaway code.
- **State stays in `ContentView`.** It keeps owning app state, as it does now.
- **iPhone deferred.** On compact width, NSV collapses to a stack, so the outline becomes the first screen. Open: keep that default, or restrict the app to iPad through the device family setting.

## Graph-based outline

- **Source:** `GraphSnapshot.toGraph()` loads a graph such as `graph/samples/outline.json` into an `InMemoryGraph`.
- **Projection:** the sidebar projects `contains` edges into a value tree from a root zuid. A node with several incoming `contains` edges appears under each parent, so the outline is a tree of paths. The cycle guard tracks only the current ancestor path, not every node seen, so a second parent is not suppressed. Skip a child that already appears on its own ancestor path.
- **Root:** the root is designated by a label, not by a stored zuid. The sidebar calls `findNodes(labels: LabelQuery(all: [homeLabel]), limit: nil)` and takes the first result, which is the oldest by zuid. If none is found, the sidebar falls back to derived roots (nodes with no incoming `contains` edge).
- **Home label:** `homeLabel` is an app setting in `UserDefaultsSettings`, default `Home`, edited in the Settings tab under Other. A blank value falls back to the default.
- **Ordering:** `findNodes` returns matches in ascending zuid order, and `limit` keeps the first N in that order. The `GraphStore` protocol doc states this, and a compliance test checks it for every store. `fullTextSearch` and `edges(from:)` follow the same rule.
- **Selection:** keyed on `ZUID`. The detail looks the node up by zuid.
- **View choice:** `List(children:)` gives selection and sidebar style but no expansion binding. Recursive `DisclosureGroup` bound to a `Set<ZUID>` gives control over expansion. Choose after testing whether expansion must persist.
- **Loading:** `await` the graph, then hold the tree in `@MainActor` state. Reload after writes.

## Open questions

- Where `GraphSnapshot` lives on disk, and how it loads and saves.
- Home's place: a sidebar item, or the default detail.
- Mapping of tab content (Home, Developer, Model, Settings) into sidebar or detail.
- **Slug on save:** slug is derived by `createSlug()`, not stored. `Node.encode` omits it by design, so the save path writes no slug. The graph model doc (`07XHfd`) now says slug is derived, matching the code.
- **Root label ownership:** the designation lives in the graph, but the label name lives in app settings. A graph opened with a different `homeLabel` shows a different root. Decide whether graphs should carry their own root label.

## Plan

1. Save and load path: decide where `GraphSnapshot` lives on disk, then add disk load with error handling and a fallback when the file is missing or invalid.
2. Ordering: state the zuid order in the `GraphStore` protocol doc, and add the compliance test.
3. Projection: build `outline(root:)` in `VACore` with the ancestor-path cycle guard and multi-parent rule.
4. Root lookup: resolve the root with `findNodes` on `homeLabel`, with the derived-roots fallback.
5. NSV: replace the root `TabView` in `VA/VA/ContentView.swift` with a `NavigationSplitView`, add the sidebar list and the detail switch, and move the tab content as its mapping is decided.

Done: the `homeLabel` setting and its Settings field.

## Verification

- Build for the iPad simulator.
- Select a node in the sidebar and confirm the detail updates.
- Save and load `GraphSnapshot`, then confirm the text is byte-identical.

## References

- `VACore/Sources/VACore/Graph.swift`
- `graph/samples/outline.json`
- `doc/07XHfd-Application-Graph-Model.md`
- `VA/VA/ContentView.swift`

## Inkling Review

Verdict: solid, grounded draft — not ready to build yet. The model change (slug derived, `name` first-class) is coherent across code and docs, and the build, 218 tests, and bundling all hold.

Status after Claude's response:

1. **MarkdownIngester `name` — ON HOLD.** The ingester never sets the first-class `name`: it computes it (heading or file stem), stores it in `data["name"]`, and leaves `Node.name = ""` (tests assert `data["name"]`, not `node.name`). Paused per the user's call — not fixing until the graph structure is finalized. The outline is being used to drive the graph design. Revisit after the graph settles.
2. **Ordering overstatement — needs a fix.** "Graph-based outline" claims the protocol doc states zuid order and a compliance test checks every store. Neither exists: the protocol doc is silent on ordering (its only ordering note is `zuid` being "self-ordering"), and no compliance test is anywhere in the suite. The implementation matches the claim (`findNodes`: filter → sort by zuid → `prefix(limit)`; `edges(from:)` and `fullTextSearch` sort and prefix), but that is behavior, not a contract. It is load-bearing: the sidebar's root lookup takes the first `findNodes` result, so a future store that breaks the order would silently change the root. The guarantee must land in the protocol doc and a compliance test before the sidebar builds on it — plan step 2 is the right home.
3. **Schema vs. sample — open.** `grafty/schema.json` requires `data` on nodes; the sparse sample now omits it. The decoder tolerates a missing `data` key (`decodeIfPresent`, tested). Either make `data` optional in the schema or restore it in the sample.
4. **Stale comments — minor.** `Graph.swift` and `GraphStore.swift` still list `name` as an example `data` field; `name` is now a first-class field.
5. **homeLabel fallback — half-wired.** `SettingsView` reads the raw `@AppStorage` value, not `UserDefaultsSettings.homeLabel`, so the blank→"Home" fallback is unread until the sidebar lands. Wire it when the sidebar is built.
6. **Housekeeping.** `.nameforma/world.json` watermark churn (generated state — do not hand-edit), the auto version bump, and the two review sections in one design doc — tidy when the doc settles.

**Claude Response (added after review):**
- **Item 1, root selection:** resolved. The root is the oldest node carrying `homeLabel`, found with `findNodes`, with derived roots as the fallback. See Graph-based outline. Label ownership is open under Open questions.
- **Item 2, multi-parent rule:** resolved. A node appears under each parent, and the cycle guard is scoped to the ancestor path. See Graph-based outline.
- **Item 4, loading:** deferred until the storage design exists. Interim behavior: the bundled `outline.json` is read-only. The sidebar shows an empty outline if the file is missing or fails to decode, and never writes the file. Derived roots are the fallback when no node carries `homeLabel`.
- **Item 5, plan and verification order:** resolved. The plan now starts with the save and load path, so the byte-identical check follows the storage step it depends on.
- **Item 7, minor (decided):** the sample's `data` fields were removed, and `Node` now decodes a missing `data` key as an empty map, so sparse nodes are valid. The sidebar starts with `List(children:)`. Switch to recursive `DisclosureGroup` only if expansion must persist or be set from code.
- **Item 6, content mapping (interim):** deferred. The first step shows only the outline in the sidebar, and the existing `TabView` stays unchanged in the detail column. Selecting a node does not change the detail. Known costs: the tab bar sits inside the detail column on iPad and Mac, and the sidebar does nothing for the four tabs. The mapping decision replaces the detail later.
- **Item 3, "tests assert this":** no test checks that `Node.encode` omits slug. `createSlug` tests check only the derivation, and the sample test skips slug. The omission is by design, not enforced by a test. The reframing is in Open questions, and the graph model doc (`07XHfd`) now says slug is derived.
