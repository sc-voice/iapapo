---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: {{author}}
collection: iaapapo
name: {{title}}
summary: {{description}}
slug: {{slug}}
status: {{status}}
type: "iapapo.md"
zuid: {{zuid}}
---

# Markdown Design Template

## A: Overview
This is the template for `iapapo.md` engineering design documents. Labelling, list and diagram rules are those of the Markdown Template (ZA1). Replace the guidance text in each section, and write "None" rather than deleting a section.

### AA: Abstract
The design in two or three sentences, followed by any terms and abbreviations used throughout.

### AB: Problem Statement
Who needs what, and why the current system does not provide it.

### AC: Scope
- AC1: What the design covers.
- AC2: Non-goal: what it deliberately leaves out, and why (e.g., YAGNI).

## B: Constraints
What the design cannot change. Keep solutions out of this section.

### BA: Facts
- BA1: A property of the platform, protocol or dependency, with how it is known (documented, measured or assumed).

### BB: Invariants
- BB1: A rule the design must always satisfy, stated so that it can be checked.

## C: Design

### CA: Actors and Event Flow

| Actor 1 | Actor 2 | Actor 3 | Payload |
| :------ | :------ | :------ | :------ |
| CA1 | -> | -> | what is sent |
| <- | <- | CA2 | what is returned |

- CA1: The first event, and the section that details it.
- CA2: The response.

### CB: Data Layout
What is stored or exchanged, where, and in what format.

| Name | Content |
| :--- | :------ |
| path or field | meaning, format, lifetime |

### CC: COMPONENT_OR_STEP_NAME
One subsection per component or lifecycle step (CC, CD, …).

- CC1: Preconditions.
- CC2: Behavior.
- CC3: Result and side effects.

## D: Failure Modes
State what every failure leaves intact, then list each one.

| Label | Condition | Result | Recovery |
| :---- | :-------- | :----- | :------- |
| D1 | what goes wrong | error or behavior seen | what the user or system does |

## E: Verification

### EA: Current State
- EA1: What is implemented.
- EA2: What is tested, and by which tests.
- EA3: What is not yet implemented or not tested.

### EB: Open Questions
- EB1: An unresolved decision or unverified assumption.

## Z: End Matter

### ZA: References

- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: path/to/source — what it contains

### ZB: Design Review

Review status: pending.

#### ZBA: REVIEWER_NAME Review

Current review status per section (✅ approved, ❌ needs change, ⚠️ question)

- ZBA1: A: Overview — pending
- ZBA2: B: Constraints — pending
- ZBA3: C: Design — pending
- ZBA4: D: Failure Modes — pending
- ZBA5: E: Verification — pending
- ZBA6: ZA: References — pending
