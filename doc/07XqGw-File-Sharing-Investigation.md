---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
name: File Sharing Investigation
collection: world
summary: "Investigation: file sharing between the VA iPadOS app and the Mac — user-initiated Snapshot sync with .gitignore semantics"
slug: "07XqGw-File-Sharing-Investigation"
status: "draft"
type: "iapapo.md"
zuid: 07XqGwwwXCmD_SHvJBkHce
---

# File Sharing Investigation

## A: Overview
One of the primary use cases for agentic work is working with the same content on different devices. For MacOS devices capable of synchronizing work directly is trivial via existing technology such as Git. However, iOS devices operate in a much more restrictive environment with limited capability (ZA5). Applications such as iSH are kept on a tight security leash, and iSH cannot use JIT compilation because generating code on the fly is not intended for use by third-party applications — it requires entitlements that cannot be used when uploading to App Store Connect (as is necessary for distribution via TestFlight). These restrictions, actual or foreseen, lead us to consider  carefully the ways in which our iOS application support work across MacOS/iOS devices. However, the iSH project also suggest the our iOS application might benefit from file-sharing. Indeed iSH itself is an Apple iOS File Provider.
### AA: Problem Statement
The VA app runs on iPadOS; the git project lives on this Mac (macOS 27+). The iPad must be able
to work with the project offline, then sync back. Code is the lesser portion of agentic work —
most time is investigating, brainstorming, and planning. The iPad is an offline editor, not a
code-authoring device: there is no verification of source changes on the iPad, and the Mac
remains the source of truth for code.

### AB: Investigation
The use case is a user-initiated Snapshot sync of a project on home Wi-Fi:

1. **Initial sync-from-host** — the iPad receives a copy of the project, mediated by Snapshot,
   following .gitignore semantics.
2. **iPad changes** — edits happen locally on the iPad (text-first: investigation, brainstorm,
   planning).
3. **Sync-to-host** — user-initiated on home Wi-Fi; iPad → Mac merge via Snapshot.

Auto-sync is deferred (YAGNI). The lifecycle may later grow a background update of some sort,
but nothing in this document requires it.

- AB1: Live direct editing of Mac files on home Wi-Fi — out of scope; replaced by the
  user-initiated Snapshot sync lifecycle.
- AB2: iCloud Drive — async, not live; unsuitable as the primary channel.
- AB3: Finder file sharing — read-only browsing; not an editing channel.
- AB4: SMB — the Files app can browse shares; the VA app itself cannot write to a share without
  its own client.
- AB5: Document Picker — fine for one-off exports; clunky as a lifecycle.
- AB6: Transport for Snapshot sync — open (see B).
- AB7: Background auto-sync — deferred; the lifecycle is user-initiated.

### AC: Abstract
A user-initiated Snapshot sync lifecycle with .gitignore semantics: sync-from-host → offline iPad
editing → sync-to-host. The iPad is an offline editor for text/planning content, not a code device.

## B: Options

### BA: Transport for sync
- BA1: Local HTTP endpoint on the Mac — iPad talks to the Mac directly over home Wi-Fi; custom
  code on both sides. Verdict: open.
- BA2: SMB share — Files app browses natively, but the VA app cannot write to it without its own
  client. Verdict: open.
- BA3: SSH/SFTP — the app speaks to the Mac directly; well-understood transport, real
  implementation cost. Verdict: open.
- BA4: In-app — the app and Mac exchange Snapshot stores over whatever local channel the OS
  provides. Verdict: open.

## D: Best Practices

### DA: Sync
- DA1: Initial sync follows .gitignore semantics, mediated by Snapshot.
- DA2: No auto-sync; sync is user-initiated.
- DA3: No code verification on the iPad; do not claim it.
- DA4: Do not identify takes or files by ZUID time prefixes (0.001s resolution at 22-char text
  form); use folder names and take timestamps.

## Z: End Matter

### ZA: References
- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: doc/07XegA-Snapshot-for-Git.md — Snapshot class: git-format change history for one directory
- ZA3: VA/VA/WakeWordSamples.swift — iPad-side capture storage (.documentDirectory)
- ZA4: scripts/train.sh — Mac-side training pipeline reading lab/wakeword/takes
- ZA5: github.com/ish-app/ish — iSH: a full Linux terminal (bash, git, unix tools) inside the iPad sandbox

### ZB: Design Review
Review status: pending. No reviewer has signed off; this is a draft.

#### ZBA: (pending) Review
- ZBA1: A: Overview — pending
- ZBA2: B: Options — pending
- ZBA3: D: Best Practices — pending
- ZBA4: ZA: References — pending
