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
One of the primary use cases for agentic work is working with the same content on different devices. For MacOS devices, synchronizing work directly is trivial via existing technology such as Git. However, iOS devices operate in a much more restrictive environment with limited capability (ZA5). Applications such as iSH are kept on a tight security leash, and iSH cannot use JIT compilation because generating code on the fly is not intended for use by third-party applications — it requires entitlements that cannot be used when uploading to App Store Connect (as is necessary for distribution via TestFlight). These restrictions, actual or foreseen, lead us to consider carefully the ways in which our iOS application supports work across MacOS/iOS devices. However, the iSH project also suggests that our iOS application might benefit from file-sharing. Indeed iSH itself is an Apple iOS File Provider.
### AA: Problem Statement
The VA app runs on iPadOS; the git project lives on this Mac (macOS 27+). The iPad must be able
to work with the project offline, then sync back. Code is the lesser portion of agentic work —
most time is investigating, brainstorming, and planning. The iPad is an offline editor, not a
code-authoring device: there is no verification of source changes on the iPad, and the Mac
remains the source of truth for code.

### AB: Investigation
The use case is a user-initiated Snapshot sync of a project on home Wi-Fi: initial sync-from-host (the iPad receives a copy of the project, mediated by Snapshot, following .gitignore semantics); iPad changes (edits happen locally on the iPad, text-first: investigation, brainstorm, planning); and sync-to-host (user-initiated on home Wi-Fi; iPad → Mac merge via Snapshot).

Auto-sync is deferred (YAGNI). The lifecycle may later grow a background update of some sort, but nothing in this document requires it. 

- ~~AB1: Live direct editing of Mac files on home Wi-Fi — out of scope; replaced by the~~
  ~~user-initiated Snapshot sync lifecycle.~~
- ~~AB2: iCloud Drive — async, not live. A Snapshot folder could be shared via iCloud across devices.~~
- AB3: Finder file sharing — read-only browsing; not an editing channel.
- AB4: SMB — the Files app can browse shares; the VA app itself cannot write to a share without
  its own client.
- AB5: Document Picker — fine for one-off exports; clunky as a lifecycle.
- AB6: Transport for Snapshot sync — open (see B).
- AB7: Background auto-sync — deferred; the lifecycle is user-initiated.

### ABA: Mac File Sharing
Sharing a Mac folder for use with VA and Obsidian.
Obsidian's VIM support for editing is quite useful for editing MD files on the actual Git repo, however, the lack of a keyboard on iPhone/iPad suggests that the VA itself would be used to view/edit Snapshot MD files on mobile devices. 
### ABB: iCloud
We are prototyping the iCloud solution; no transport is final.
Sharing a Snapshot folder for use with VA and Obsidian. The happy path first: getting the end-to-end flow crystal clear makes every edge case obvious later.

ABB events across the three actors:

| Mac  | iCloud | iPad | Payload                                                                                                                                |
| :--- | :----- | :--- | :------------------------------------------------------------------------------------------------------------------------------------- |
| ABB1 | ->     | ->   | shared iCloud snapshot folder, which initially contains only the host's tracked files and omits ignored files (e.g., build artifacts) |
| <-   | <-     | ABB2 | shared iCloud snapshot folder with iPad committed file updates                                                                         |
|      |        | ABB5 | open: saved locally / sync in progress (iPad)                                                                                          |
| ABB3 |        |      | `mergeBack()` — 3-way merge → `"Snapshot merged"`                                                                                      |
- ABB1: **Setup on macOS (one-time).** User action: run the snapshot CLI pointing at a clean local Git repo (`host`) and an iCloud Drive folder (`root`). Behind the scenes: `initialize(host:)` copies `HEAD` files into the iCloud Drive folder and writes `.snapshot/base.json`, `HEAD`, and loose objects. UX feel: instant setup; the folder appears in iCloud Drive on the user's iPhone/iPad.
- ABB2: **Editing & saving on iOS (the core loop).** User action: edit or create files inside the iCloud Drive snapshot folder and the app commits at the end of each chat turn (one chat turn = one commit). Behind the scenes: `Snapshot.commit(_:)` hashes changed files in Swift and writes new immutable loose objects + updates `.snapshot/HEAD`. UX feel: fast, offline-capable local saves with zero Git jargon — a clean version timeline (`log()`) and per-file history (`history(of:)`).
- ABB3: **Syncing back on macOS (closing the loop).** User action: return to the Mac (once iCloud Drive has synced `.snapshot/`) and run the CLI's sync / merge-back command. Behind the scenes: `mergeBack()` checks that both the snapshot folder and host repo are clean, performs a 3-way merge per file, commits `"Snapshot merged"` to the host Git repo, and advances the snapshot base. UX feel: seamless handoff — mobile edits land in the real Git repository as a clean commit ready to `git push`.
- ABB5: **Sync readiness indicator (open).** A simple status badge on iOS. It must stay honest — "saved locally" is knowable; "synced to iCloud" is not, since iCloud propagation is not guaranteed and not reliably observable. The honest default is a two-state badge (saved locally / sync in progress).


Caveats: iCloud Drive provides no guaranteed propagation — the Mac must verify `.snapshot/` consistency (e.g., the `corruptSnapshot` checks) before merge-back rather than trusting a badge. `.snapshot/HEAD` and `base.json` are mutable and propagate while edited (loose objects are immutable, which is fine). The transport remains open (see B).

*Chat-turn transactions*: given that mobile edits will be mediated and made by the VA itself, snapshot commits are organized at chat-turn granularity — all edits made during one chat turn are committed as a single commit. Chat-turn transactions are the primary use case for snapshot commits; the transaction boundary is driven by the app, not the library. In addition, the snapshot is intended to serve the app as an undo/redo store that will safeguard VA changes against misunderstood edits. Human direct editing is deferred (YAGNI); VA-driven changes are the primary use case. 

***Sync-to-host transactions**:* the initial design for sync-to-host will be to squash all mobile changes as a single commit transaction that consolidates all the mobile edits.

### ABBA: iCloud Sync Confirmation

iCloud Drive provides no guaranteed propagation: no completion signal, no ordering or timing guarantee, and no observable freshness. The design must not rely on it.

- ABBA1: The app cannot know when iCloud has synced the folder; the badge must never claim "synced" — only "saved locally" (the commit succeeded).
- ABBA2: The Mac sees the folder as a directory on the mount; it can verify consistency (HEAD and base.json parse and agree) but not freshness, and it must not trust the badge.
- ABBA3: The one detectable signal is the dataless placeholder (not-downloaded state) — useful for "some files are not local yet", useless for "the iPad is done".
- ABBA4: Do not rely on modification dates or undocumented propagation behavior; iCloud is not a channel that provides guarantees.
- ABBA5: If a stronger guarantee is needed, use a direct transport (home Wi-Fi — BA1/BA3) instead of iCloud.
- ABBA6: The clipboard protocol: the app generates a `snapshot sync <head-commit-id>` command with the mobile device's HEAD commit ID; Universal Clipboard carries it to the Mac (same Apple ID).
- ABBA7: The Mac verifies the folder's HEAD equals the expected commit ID before merging; a mismatch refuses the merge. This turns iCloud's unverifiable propagation into a verified handoff.
- ABBA8: The verification is relative to the copy time — it proves the folder contains exactly the commit the iPad made when the command was copied, not that the iPad is done.
### AC: Abstract
A user-initiated Snapshot sync lifecycle with .gitignore semantics: sync-from-host → offline iPad editing → sync-to-host. The iPad is an offline editor for text/planning content, not a code device.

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
- BA5: iCloud Drive — the OS-managed cross-device channel; a Snapshot folder shared across devices, edited on the iPad, merged back on the Mac. Verdict: open (see ABB).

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
