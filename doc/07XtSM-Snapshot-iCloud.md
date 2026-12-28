---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "Karl Lew"
collection: iaapapo
name: Snapshot iCloud
summary: "Design for using iCloud Drive to synchronize project snapshots between a macOS host and mobile iOS devices for the VA app"
slug: "07XtSM-Snapshot-iCloud"
status: "draft"
type: "iapapo.md"
zuid: 07XtSM1EGrBBv8yAxLT8cz
---

# Snapshot iCloud

## A: Overview

### AA: Abstract
A user-initiated sync lifecycle mediated by `Snapshot`: one-time setup on macOS (a clean local Git repo + an iCloud Drive folder), offline iPad editing with one commit per chat turn, and a verified merge-back to the Git repo on macOS.

Terms: the **HGR** is the host Git repository on the Mac; the **SR** is the snapshot folder in iCloud Drive.

### AB: Problem Statement
The VA app runs on mobile iPadOS devices, but the Git project lives on the Mac. We need a way to use iCloud to synchronize project snapshots between them.

### AC: Scope
- AC1: One user, one device pair: the Mac (host) and a mobile iOS device (iPad/iPhone), signed into the same Apple ID and sharing an app-branded iCloud folder.
- AC2: The VA on the iPad is an LLM-assisted editor for planning and documenting, using Apple LLMs or the user's own local LLMs. It is not a primary development platform.
- AC3: Non-goal: auto-sync. The lifecycle is user-initiated (YAGNI).
- AC4: Non-goal: direct human editing of files on the iPad. VA-driven changes are the primary use case (YAGNI).
- AC5: Non-goal: code verification on the iPad.

## B: Constraints

### BA: iCloud Facts
- BA1: iCloud Drive is the OS-managed cross-device channel: a folder shared across every device signed into the same Apple ID, with no custom transport.
- BA2: It guarantees no propagation: no completion signal, no ordering or timing, and no observable freshness.
- BA3: A device can only tell that a file is present but not downloaded (a dataless placeholder). That means the file is not local yet, never that the other device is done.
- BA4: Universal Clipboard is a reliable channel between the user's devices, suitable for passing a commit ID.

### BB: Invariants
- BB1: The SR is the unit of sync, not loose files.
- BB2: Never rely on modification dates, undocumented propagation behavior or the badge. Verify on the Mac.
- BB3: The iPad never claims "synced".
- BB4: The iPad needs no git; the Mac does.
- BB5: If a stronger guarantee is needed, use a direct transport (home Wi-Fi, see ZA4) instead of iCloud.
- BB6: If possible, VA should rely solely on Snapshot library vs. Snapshot CLI. A dependency on Snapshot CLI introduces a suboptimal user experience.

## C: Design

### CA: Actors and Event Flow

| Mac | iCloud | iPad | Payload |
| :--- | :----- | :--- | :------ |
| CA1 | -> | -> | SR holding the HGR's HEAD files |
| <- | <- | CA2 | SR with iPad commits |
| <- | <- | CA3 | `snapshot sync <head-commit-id>` (Universal Clipboard, not iCloud) |
| CA4 | -> | -> | SR refreshed to the merged HGR |

- CA1: Setup on the Mac (CC).
- CA2: Chat-turn commits propagate through iCloud Drive (CD).
- CA3: The user carries the expected commit ID to the Mac (CE).
- CA4: Verified merge-back, then SR refresh (CF).

### CB: Data Layout
The SR holds the working files plus a `.snapshot/` directory:

| Path | Content |
| :--- | :------ |
| `.snapshot/objects/` | immutable git-format loose objects (blobs, trees, commits) |
| `.snapshot/HEAD` | current commit ID |
| `.snapshot/base.json` | host path, base commit ID, author, branch |
| `.snapshot/merge.lock` | present while a merge-back runs |
| `.snapshot/merge_fail.md` | refusal report |

`.snapshot`, `.git` and `.DS_Store` are excluded from commits.

### CC: Setup (Mac, once)
- CC1: The user runs `snapshot init <host-path>` from an empty iCloud Drive folder.
- CC2: `initialize(host:)` requires a clean HGR on a named branch. The library reads the author from the host; the VA supplies the author from its settings instead (ECAB7). Identity is handled only at initialize.
- CC3: It copies the HGR's HEAD files into the SR and writes `.snapshot/`. Untracked and ignored files are not copied. The HGR is only read.
- CC4: Re-running does nothing.

### CD: Editing and Commit (iPad)
- CD1: The VA edits files in the SR. Edits are local and work offline.
- CD2: The app commits once at the end of each chat turn. The app sets this transaction boundary, not the library.
- CD3: `commit(_:)` writes the new loose objects, then updates `HEAD`.
- CD4: The commit history is intended as an undo store that protects against misunderstood VA edits (see EB2).

### CE: Verified Handoff
- CE1: The app generates `snapshot sync <head-commit-id>` with the iPad's HEAD.
- CE2: Universal Clipboard carries the command to the Mac.
- CE3: The user runs it in the SR on the Mac. A HEAD mismatch throws `headMismatch` before any merge work.
- CE4: A matching HEAD names the commit; the clean check (CF2) then confirms the working files equal it. Together they show the Mac holds what the iPad had when the command was copied.
- CE5: The commit ID is optional. Without it, a stale but self-consistent SR is merged.

### CF: Merge-back (Mac)
- CF1: `sync()` checks the expected commit ID, then calls `mergeBack()`.
- CF2: The SR must match its HEAD, and the HGR must be clean, with the recorded author and branch.
- CF3: Each file changed since the base is merged three ways into the HGR. Symlinks are skipped.
- CF4: All mobile commits are squashed into one HGR commit, `"Snapshot merged"`.
- CF5: The SR is refreshed to the HGR's HEAD, including changes made on the Mac, and the base advances.

### CG: User Experience
- CG1: Setup is quick, and the folder then appears in iCloud Drive on the iPad.
- CG2: Saves are fast and offline, with no Git jargon: a version timeline (`log()`) and per-file history (`history(of:)`).
- CG3: The iOS badge has two states only: "saved locally" (the commit succeeded) and "sync in progress".
- CG4: Merge-back leaves a clean commit ready to `git push`.

## D: Failure Modes
Except for D9, a refusal or error leaves no partial merge in the HGR. If the SR refresh fails after the commit, the commit is kept and a rerun recovers.

| Label | Condition | Result | Recovery |
| :---- | :-------- | :----- | :------- |
| D1 | iPad's `HEAD` not yet on the Mac | `headMismatch` | wait, rerun |
| D2 | working files not yet current | `snapshotNotClean` | wait, rerun |
| D3 | objects or metadata partial | `corruptSnapshot` or `corruptObject` | wait, rerun |
| D4 | HGR dirty or mid-operation | `hostNotClean` | commit or stash, rerun |
| D5 | HGR author or branch changed | `identityMismatch`, `branchMismatch` | restore them, rerun |
| D6 | ignored file, or binary, mode or add/add conflict | refused, see `merge_fail.md` | fix as the report says |
| D7 | text conflict | refused; marker-filled files copied into the SR | resolve, `snapshot commit`, rerun |
| D8 | HGR edited during the merge | `outsideEdit`, rolled back | rerun |
| D9 | rollback fails | `rollbackFailed` naming the paths | repair the HGR by hand |
| D10 | `merge.lock` left by a crashed run | `mergeInProgress`, also blocks commits | confirm no run is active, delete it |

## E: Verification

### EA: Current State
- EA1: The library and the `snapshot` CLI (`init`, `commit`, `status`, `log`, `history`, `sync`) are implemented.
- EA2: `SnapshotTests.swift` covers initialize, commit, history, merge-back, sync and refusals, on local folders.
- EA3: The app side is not implemented: chat-turn commits (CD2), command generation (CE1) and the badge (CG3).
- EA4: No test covers iCloud itself: partial downloads, dataless placeholders or two-device timing.

### EB: Open Questions
- EB1: When does "sync in progress" end, given that the iPad can never claim "synced"?
- EB2: How does the user undo? The library has history but no restore operation.
- EB3: What happens if the iPad commits while the Mac is merging or refreshing the SR? `merge.lock` reaches the iPad only if iCloud delivers it in time.
- EB4: How does `status()` behave on a dataless placeholder on the Mac: download, block or fail? Untested.
- EB5: Does the executable bit survive iCloud? If not, D2 would recur until the mode is fixed. Untested.
### EC: Prototypes
Prototypes will be used to validate specific design issues.
#### ECA: VA/Mac snapshot creation

Validate that the VA/Mac can create a Snapshot in iCloud Drive for a user-given project: the project semantics (user-picked vs VA-created), where the SR lives. (required for EA3/EA4)

Findings (import prototype, 2026-12-26):
- The VA app is iOS/iPadOS, so `Snapshot` uses the pure-Swift backend (`SnapshotSwiftyGit`): it reads the host's identity only from the host's own `.git/config`, never from the global config (unavailable in the app sandbox). A host whose identity lives only in the global config or in the HEAD commit/reflog is refused as "no configured identity".
- The identity is available on the host: the global `~/.gitconfig`, the reflog `.git/logs/HEAD`, and the HEAD commit's `author` line (copied verbatim into the SR). The backend need not consult any of them — the VA supplies the author from settings.
- Multi-author hosts: reading the last commit's author would silently record the wrong identity, so identity is not read from the host's history at all — the user confirms `gitUserName`/`gitUserEmail` once and the app reuses them.

#### ECAA: User Story

- ECAA1: MacOS VA users clicks Import Project in the File menu, which opens a folder selection dialog that allows user to select a project folder to import.
- ECAA2: If necessary, VA creates a branded iCloud folder to hold projects.
- ECAA3: VA creates a Snapshot folder of the same name as the host project and initializes it from the host project.
#### ECAB: Decisions

Decisions to be made before ECAA can be implemented:

- ECAB1: iCloud access — the VA needs an iCloud Drive entitlement (and signing) before any iCloud logic. The branded folder is a user-visible folder in the user's iCloud Drive — not a private app container — because this is the user's information; the VA creates it under iCloud Drive root and resolves its path from the iCloud Drive root URL.
- ECAB2: branded folder name and hierarchy — the branded folder hierarchy is `IaPapo/Snapshots` under iCloud Drive root, visible to the user; the VA creates it on demand per ECAA2, and the SR lives in it as `<host project name>` by default (or a user-chosen name per ECAB3).
- ECAB3: SR naming and collisions — the SR defaults to the host project name; if that name is taken (by any folder, Snapshot or not), the user is offered a different SR name rather than a refusal. Renaming is safe because `.snapshot/base.json` records the host path — the SR's identity is its host, not its folder name. Importing the same host twice is still disallowed.
- ECAB4: "if necessary" semantics — the branded folder hierarchy (`IaPapo/Snapshots`) is created only when absent; it is never reused to overwrite or merge into an existing SR, and a duplicate import is disallowed per ECAB3.
- ECAB5: host semantics — the imported folder must be a git repository: clean, on a named branch. It need not have a configured identity: the VA supplies the author from its stored `gitUserName`/`gitUserEmail` (ECAB7), confirmed once and reused across every repo. Non-git folders are refused with a clear message, surfaced per ECAB6.
- ECAB6: error surface — import is blocked with a message: the SR is not created (the library cleans up partial inits), the VA shows a plain-language explanation of what to fix, and the user fixes the host and re-imports. Cancel import and remove incomplete snapshot. A missing stored identity is not a refusal: the VA asks for `gitUserName`/`gitUserEmail` once, stores them, and proceeds.
- ECAB7: identity source — the author recorded in `base.json` comes from the VA's settings (`gitUserName`, `gitUserEmail` in the app's settings), not from the host's config, commit or reflog. The Settings tab carries the two fields; the user confirms once, and every import reuses them. This answers the multi-author-repo caution by explicit user choice rather than by reading the host's history. Identity is handled only at initialize: the recorded author is what later commits reuse, and the merge-back precheck keeps its own check against the host's current configured identity.

## Z: End Matter

### ZA: References

- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: doc/07XegA-Snapshot-for-Git.md — Snapshot class: git-format change history for one directory
- ZA3: doc/07XtEC-Snapshot-API.md — Snapshot public API surface
- ZA4: doc/07XqGw-File-Sharing-Investigation.md — file sharing investigation (iCloud section, clipboard protocol)
- ZA5: VACore/Sources/VACore/Snapshot.swift — Snapshot library implementation
- ZA6: VACore/Sources/snapshot/SyncCommand.swift — `snapshot sync` subcommand
- ZA7: VACore/Tests/VACoreTests/SnapshotTests.swift — library tests

### ZB: Design Review

Review status: pending. No reviewer has signed off; this is a draft.

#### ZBA: (pending) Review

- ZBA1: A: Overview — pending
- ZBA2: B: Constraints — pending
- ZBA3: C: Design — pending
- ZBA4: D: Failure Modes — pending
- ZBA5: E: Verification — pending
- ZBA6: ZA: References — pending
