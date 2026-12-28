---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: {{author}}
collection: world
name: {{title}}
summary: {{description}}
slug: {{slug}}
status: {{status}}
type: "nameforma.md"
zuid: {{zuid}}
---

# {{title}}

*Replace the guidance text in each section. Write "None" rather than deleting a section.*

## A: Overview

Replace this with a short paragraph: what the source file is, its role in the system, and how this document is organized. API reference docs are inventory, not design: they list the public API, not rationale or decisions.

### AA: Source file

- AA1: path/to/source — what it contains and who uses it

## B: CLI

If the source is a command-line tool, document it here: the command line, its subcommands and options in brief, and where the detailed help lives. Write "None" if the source is not a CLI.

## C: API inventory

One subsection per category. Each (sub-)section holds at most one list of labeled items (e.g. CA1, CA2, …). Write "None" in a subsection the source does not have.

### CA: Initializer and Properties

- CA1: name — signature and what it does

### CB: Methods

- CB1: name(parameters) — what it does, what it throws

### CC: Types

- CC1: name — fields, shape, semantics

### CD: Errors

- CD1: case name — what triggers it

### CE: Other public API

Anything else the source exposes that does not fit CA–CD (e.g. protocols, constants, globals, extensions). Write "None" if there is none.

## Z: End Matter

### ZA: References

References are list items:

- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: path/to/source — what it contains
