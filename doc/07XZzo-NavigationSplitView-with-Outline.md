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

## Application User Experience (UX)

The application relies on three columns as the primary user experience as a means of interacting with a general knowledge graph.
The primary user is the low-vision user.

Given that the primary user is low-vision, the UX will rely on touch/voice as primary inputs. 
Although keyboards (virtual or physical) may be needed for precise entry, proofreading assistance is a key challenge that must be addressed.

For presentation, UX must rely on progressive disclosure for display and audio summarization. 
Monolithic comprehensive views with massive detail are therefore avoided entirely in favor of expand/collapse views having nimble multi-modal navigation support switching between related micro-contexts.

### Fish-eye interaction

Overall, a "fish-eye" view of the world with zoomed-in detail and peripheral context controls provides a good balance for presentation/navigation. 
But the fish-eye principle also applies to selected/focused items, which are rendered larger for visual emphasis and readability.
For the user, this implies a "touch zoom" mechanic that provides rapid feedback with immediate visual assistance. 
For voice assistance, naming an object provides a corresponding "name-it zoom" experience as well.

### Visual Layout

The application organizes work into 3 columns:

- The left sidebar outline view provides hierarchical perspective of a designated AnchorNode that allows the user to choose a distinguished descendant PivotNode as the context for the main work
- The center detail view is the primary 2.5D work area where the user can arrange work spatially
- A dismissable right sidebar can be used for secondary concerns related to the content detail view

The 3 columns will not always be visible. 
On iPhone, only one column is visible at a time; on iPad, the layout shows the outline and detail side by side with the right pane dismissible.
However, conceptually, information is shown as 3 columns, screen size permitting.

## Implementation

The primary control will be a 2-column SwiftUI NavigationSplitView (NSV) with a dismissible right-bar inspector.
The NSV adapts to the screen — on iPad it renders the outline and detail side by side with the inspector as a third pane; on iPhone it collapses to a single column with navigation push — so the same control serves both without separate layout code.
NSV does have a 3-column view that supports Finder-style UX, but that UX is oriented towards "detail on the right" rather than collapsible right sidebar.

SwiftUI is the preferred library for controls given that accessibility is addressed extensively in that library.
For example, NSV inherently provides strong support for vision a11y via VoiceOver and that assistance matters a lot more than precise control over dramatic presentations provided by UIKit.
However, UIKit may be needed for addressing accessibility exceptions that cannot be handled in SwiftUI.

### Dynamic Agent UI (A2UI)

Since the app is a voice assistant, A2UI is supported for data exchange with the assistant agent.
A2UI supports custom controls which may well be required for low-vision assistance if the standard A2UI components do not address a11y needs.

## References

- [Application Graph Model](07XHfd-Application-Graph-Model.md) — graph model: nodes, edges, endpoint states
- [ZUID — A FuzzyID for Humans](07XNJx-ZUID-A-FuzzyID-for-Humans.md) — speakable mnemonics, mnemonic nicknames
- [WorkGraph as the new Chat](07XLkJ-WorkGraph-as-the-new-Chat.md) — zidspace, zids: short handles for speaking/typing references
- [A2UI Google Agentic UI](07XLcv-A2UI-Google-Agentic-UI.md) — A2UI protocol
- [A2UI for Graph Models](07XLe2-A2UI-for-Graph-Models.md) — A2UI for graph models; custom components
