---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
name: Markdown Template
collection: world
summary: "Template for Markdown documents generated and maintained by Voice Assistant (VA)"
slug: "07XkU6-Markdown-Template"
status: "draft"
type: "iapapo.md"
zuid: 07XkU6FUKWOBxy3r1XZjZQ
---

# Markdown Template

## A: Overview 
Markdown documents are commonly used to share information between humans and AI agents.
This is the Markdown Template for `iapapo.md` documents.
### AA: Problem Statement
In any formal documentation system, labelling information is critical for reference and citation. Traditionally, labels are numeric with a hierarchical separator (e.g.,  section AA would be numbered 1.1). Unfortunately, traditional labels are quite cumbersome in modern daily use and lead to absurdities of detail with labels such as (1.2.3.4.5). Numeric labels are even more awkward given that they are not easily selected in any modern editor or viewer. Simply put, double-click is useless in label selection.
### AB: Investigation
It is useful to consider two kinds of labels: sections and list items.  Sections provide organization. List items provide enumeration. 

Labels typically conform to an alphanumeric system with various separators providing information about structure or purpose.  

Double-click selection implementations vary, but in general  an alphanumeric sequence is an atomic double-click unit. Some systems allow "_" or "-" as part of that selection, while others do not.
### AC: Abstract
The `iapapo.md` labels sections by letter (A-Z) and list items by section label and item number. All labels are followed by a colon.
## B: Sections
Sections are identified by letter (A-Z) not by number. At any level, there can be at most 26 sections. Restricting the number of sections encourages authors to organize documents hierarchically. Identifying sections by letter also allows provides new sections to be appended as end matter (i.e., Z: End Matter) for deferred reference.
### BA: Nested Sections
Sections can be nested.
Subsections are lettered by parent section + subsection letter: AA/AB for the A section's subsections, BA for B's first subsection, GA for G's first subsection, …

## C: List Items
Each (sub-) section may have at most one list with labeled items.
List item labels consist of the section label followed by the ordinal number of that list item within the section.

- C1: First item in section C
- C2: Second list item in section C
### CA: Subsection List Items
- CA1: First item in subsection CA
- CA2: Second item in subsection CA

## D: Best Practices
### DA: Diagrams
#### DAA: Event Diagrams
Event diagrams with a large number of actors are should not be crammed into a markdown document. However, it may prove useful to document simple even diagrams having 2 or 3 actors  by using a Markdown Table annotated with list items:

| VA    | LIM | SUM | Payload                |
| :---- | --- | --- | ---------------------- |
| DA1   | ->  | ->  | `{request:"hello"}`    |
| <-    | DA2 |     | `{response:"welcome"}` |
| <-    |     | DA3 | `{error:"busy"}`       |
| (DA4) |     |     | `{timer:"Bread"}`      |
- DA1: an initial request from Voice Agent  (VA) broadcast to the other actors
- DA2: standard response from Local Inference Model (LIM)
- DA3: exception response from Summarizer (SUM)
- DA4: Voice Agent self-notification timer event
## Z: End Matter

End Matter holds References and Design Review.

### ZA: References

References are list items:
- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: VACore/Sources/VACore/Example.swift — a reference to source code

### ZB: Design Review

This is an example of a review section that is added and maintained by individual reviewers — one subsection per reviewer.

#### ZBA: REVIEWER_NAME Review

Reviews are conducted by section
Current review status per section (✅ approved, ❌ needs change, ⚠️ question)

- **ZBA1: A: Overview** ✅
- **ZBA2: B: Section Two** ✅
- **ZBA3: C: Section Three** ❌: §CB1 correct spelling of "second"
- **ZBA4: ZA: References** ❌: Correct spelling of "nmbered"

#### ZBB: OTHER_REVIEWER Review

Reviews are conducted by section
Current review status per section (✅ approved, ❌ needs change, ⚠️ question)

- **ZBB1: A: Overview** ✅
- **ZBB2: B: Section Two** ✅
- **ZBB3: C: Section Three** ✅
- **ZBB4: ZA: References** ✅
