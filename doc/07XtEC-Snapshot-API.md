---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "Karl Lew"
name: Snapshot API
collection: world
summary: "Public API surface of the snapshot library (Snapshot, its types and errors) and the snapshot CLI purpose."
slug: "07XtEC-Snapshot-API"
status: "reference"
type: "nameforma.md"
zuid: 07XtECzP4E1A6IDGkort_v
---

# Snapshot API

## A: Overview

This document lists the public API of the `VACore` Swift module's `Snapshot` library and of the
`snapshot` CLI. Design and storage format are in `doc/07XegA-Snapshot-for-Git.md`.

## B: Snapshot CLI

The `snapshot` CLI is intended for terminal use on MacOS with git.

`snapshot` records the change history of the current folder in a git-format `.snapshot` store, for
one user on one device. It is a thin wrapper over `Snapshot`: each subcommand creates a `Snapshot`
for the current directory and prints its result in git's `--oneline` or `--short` style.

```
OVERVIEW: Records the change history of the current folder in a git-format
.snapshot store.

USAGE: snapshot <subcommand>

OPTIONS:
  -h, --help              Show help information.

SUBCOMMANDS:
  init                    Create the snapshot in the current folder for a clean
                          host git repository.
  sync                    Make the two sides aligned: merge the snapshot's
                          changes back into the host, then materialize the
                          host's state into the snapshot.
  status                  Report the folder vs HEAD: added, modified, removed.
  commit                  Capture the whole folder; fails with nothingToCommit
                          when the tree is unchanged.
  log                     Print commits, newest first.
  history                 Print commits where path changed, newest first.

  See 'snapshot help <subcommand>' for detailed help.
```

## C: Snapshot Library

The Snapshot library is inteneded for iOS application use without git.

`public final class Snapshot` (VACore). Constructing it performs no I/O.

### CA: Initializer and Properties

- CA1: `init(root: URL, clock: @escaping () -> Date = Date.init)`: `root` is the snapshot folder (SR); it must not overlap the host repository. The library takes both paths at initialization: `root` in the constructor and the host in `initialize(host:)`. An application passes its own branded folder path as `root` (e.g. `Snapshots/<PROJECT_NAME>`); the current working directory is a CLI concern only.
- CA2: `let root: URL`: the snapshot folder.
- CA3: `let clock: () -> Date`: source of commit time; tests inject a fixed value.

### CB: Methods

- CB1: `initialize(host: URL, author: String? = nil) throws`: creates `.snapshot/` in `root` from the host's HEAD commit. Reads the host branch; reads the host identity and records it as the author, or records `author` when given. Writes `HEAD` and `base.json`. Idempotent when `.snapshot/` exists. The host is read only.
- CB2: `commit(_ message: String) throws -> String`: records the whole folder as a commit on top of HEAD and returns the new commit ID. Throws `nothingToCommit` when the folder matches HEAD.
- CB3: `status() throws -> [Change]`: compares the folder with HEAD, sorted by path. Writes nothing.
- CB4: `log() throws -> [CommitInfo]`: commits from HEAD back to the base commit, newest first.
- CB5: `history(of path: String) throws -> [CommitInfo]`: commits where `path` was added, modified or removed, newest first. The base commit is never reported.
- CB6: `mergeBack() throws -> MergeBackReport`: three-way merges the SR's changes into the host, per file, and commits them as "Snapshot merged". A failure rolls the host back.
- CB7: `sync(expectedCommitId: String? = nil) throws -> MergeBackReport`: calls `mergeBack()`. If `expectedCommitId` is given, first checks that HEAD equals it, else throws `headMismatch`.

### CC: Library: Types

- CC1: `enum ChangeKind: String, Equatable, Sendable`: `added`, `modified`, `removed`.
- CC2: `struct Change: Equatable, Sendable`: `path: String`, `kind: ChangeKind`.
- CC3: `struct CommitInfo: Equatable, Sendable`: `id: String`, `message: String`, `author: String`, `date: Date`.
- CC4: `struct MergeBackReport: Equatable, Sendable`: `outcome: Outcome`, `mergedFiles: [String]`, `refusedFiles: [String]`, `mergeFailPath: URL?`, and a public memberwise `init`.
- CC5: `MergeBackReport.Outcome`: `merged` (committed as "Snapshot merged") or `refused` (precheck or conflict; host unchanged, nothing committed). `mergeFailPath` is set on refusal and points to `.snapshot/merge_fail.md`.

### CD: Library: Errors

`enum SnapshotError: Error, Equatable, CustomStringConvertible`. Each case has a human-readable `description`.

- CD1: Setup: `notInitialized`, `rootNotEmpty`, `rootOverlapsHost`.
- CD2: Host state: `unableToProcessGitRepository`, `hostNotClean`, `hostNotOnBranch`, `hostNotConfigured`, `identityMismatch`, `branchMismatch`.
- CD3: Commit and files: `nothingToCommit`, `unsupportedFileType(String)`, `fileChangedDuringRead(String)`, `unreadableFile(String)`.
- CD4: Store integrity: `corruptObject(String)`, `corruptSnapshot`, `gitCommandFailed(String)`.
- CD5: Merge and sync: `snapshotNotClean`, `mergeInProgress`, `headMismatch`, `outsideEdit(String)`.
- CD6: `rollbackFailed(paths: [String], cause: String? = nil)`: a merge failed and the rollback did not complete.


## Z: End Matter

### ZA: References

References are list items:

- ZA1: `doc/07XegA-Snapshot-for-Git.md`: design and storage format.
- ZA2: `doc/07XqGw-File-Sharing-Investigation.md`: file sharing investigation that relies on Snapshot.
- ZA3: `VACore/Sources/VACore/Snapshot.swift`: `Snapshot` library implementation.
- ZA4: `VACore/Sources/snapshot/SyncCommand.swift`: `snapshot sync` subcommand.
- ZA5: `VACore/Tests/VACoreTests/SnapshotTests.swift`: library tests.
- ZA6: `VACore/Tests/snapshotTests/SyncCommandTests.swift`: `snapshot sync` tests.
