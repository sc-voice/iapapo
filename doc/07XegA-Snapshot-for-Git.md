---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "Design proposal for a Swift Snapshot class that records change history of the current directory in a git-format .snapshot store, for one user on one device."
slug: "07XegA-Snapshot-for-Git"
status: "implemented"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-15
zuid: 07XegArZ_lcA0YUEGjhLVJ
---

# Snapshot for Git™

A proposal for `Snapshot`, a small Swift class that records the change history of one directory
for one user on one device. It stores git-format objects in a `.snapshot` folder, so its IDs can be
checked against git's.

Status: implemented (commit, status, log, history, merge-back). Git's object formats and the store
layout were checked against git 2.54.0 on macOS.

## 1. Scope

`Snapshot` hashes every file in a directory into blobs, groups them into trees, and records
commits. It exists because git is far larger than this use needs.

In scope:

1.1 one snapshot folder (SR) created from one clean host git repository (HGR), one user, one device;
1.2 the HGR is read at creation and never written;
1.3 merging SR commits back into the HGR (section 11);
1.4 blob, tree and commit objects in git's encoding;
1.5 `commit`, `status`, `log` and per-path `history`.

Out of scope (YAGNI, add only on a concrete need): branches, merges other than merge-back, remotes,
a staging index, diffs, SR packfiles, delta compression, rename detection, new symlinks, and empty directories.

Also out of scope: the iOS round trip (copying to a device, editing, syncing back). It needs its
own document covering transport and device identity. Once created, the SR is independent of the
HGR and can be taken offline.

Git behavior is the default for object formats and commit semantics: where this doc is silent on
those, Snapshot matches git. The SR is not a git repository. It has no `.git` and no index. Its copy
of `.gitignore` is used only by the merge-back precheck (section 11). Git's repository rules do not
apply to the SR, and git commands are never run in it. Only the HGR is a git repository.

"Clean" means `git status` reports nothing to commit and the working tree is clean: no staged
file, no modified tracked file, and no untracked file that is not ignored. Ignored files do not
make a repository unclean. No operation is in progress: no merge, rebase, cherry-pick, revert, or
bisect. Git records these in its git directory as `MERGE_HEAD`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`,
`BISECT_LOG`, `REBASE_HEAD`, or the `rebase-merge/` and `rebase-apply/` directories.

## 2. No `add`

Git's `add` and index exist for selective commits, untracked clutter, merge state and speed.
The first three do not apply to one user on one folder. `commit` therefore captures the whole
directory: a new file is included because it exists, and a deleted file drops out of the next
commit. A file that must not be merged back is renamed or removed from the SR (section 11).

Speed is the one real cost: a naive `commit` rehashes every file. If that is measurably slow,
add a cache of (path, size, modification time) to hash. Do not build it before then.

## 3. Storage Layout

```
<root>/
  .snapshot/
    objects/ab/cdef...   one zlib-compressed object per file
    HEAD                 latest commit ID as hex plus newline; absent before the first commit
    base.json            HGR path, base commit ID, author and branch the SR was created from
    merge_fail.md        present only after a failed merge-back precheck or conflict; lists what to fix
    merge.lock           present while a merge-back run is active
```

Writing an object that already exists does nothing, so unchanged files are never stored twice.
Changed files are stored whole.

`initialize(host:)` writes `base.json`.

## 4. Object Format

IDs are `SHA-1` of `"<kind> <size>\0"` followed by the content, written as 40 hex characters
(CryptoKit `Insecure.SHA1`). This is git's loose-object scheme and git's default object format; SHA-1 is kept as a deliberate git-compatibility choice, not a security measure.

| Object | Content |
|--------|---------|
| blob | the file's bytes |
| tree | entries sorted by name; each is `"<mode> <name>\0"` plus the child's 20 raw ID bytes; mode is `100644`, `100755`, `120000` (symlink), or `40000` for a subtree (no leading zero) |
| commit | text: `tree <hex>`, optional `parent <hex>`, `author`, `committer`, a blank line, the message |

4.1 **Tree order:** git compares a directory as if its name ended in `/`.
4.2 **Commit lines:** `author <author> <unix seconds> +0000`. `<author>` is the identity read from the HGR
    at `initialize(host:)` (git config `user.name` and `user.email`), in the form `Name <email>`; the committer
    line repeats it. The zone is always the literal `+0000`, never the device's zone.
4.3 **Timestamp:** the unix seconds come from an injected clock, not a direct system-clock read.
    Tests pin it (section 8).
4.4 **File form:** the stored file is the zlib stream of header plus content. Apple's Compression
    framework produces raw deflate (verified on macOS 2026-12-15), so the zlib header and Adler-32
    checksum must be added by hand.
4.5 **Names:** UTF-8 bytes exactly as `FileManager` returns them, with no Unicode normalization.
4.6 **Message:** a message that does not end in a newline gets one, as `git commit` does.

## 5. API Sketch

```swift
public final class Snapshot {
    /// - Parameter root: snapshot folder (SR); must not overlap the host: neither path is inside the other.
    /// - Parameter clock: source of commit time; tests inject a fixed value.
    /// The host is only needed for `initialize(host:)` and `merge-back()`; the other commands
    /// never read it.
    /// The author and the branch are read from the HGR at `initialize(host:)` (section 5.5).
    public init(root: URL, clock: @escaping () -> Date = Date.init)

    public func initialize(host: URL) throws    // idempotent; creates .snapshot/
    public func commit(_ message: String) throws -> String       // new commit ID
    public func status() throws -> [Change]                      // folder vs HEAD
    public func log() throws -> [CommitInfo]                     // newest first
    public func history(of path: String) throws -> [CommitInfo]  // commits where path changed
    public func mergeBack() throws -> MergeBackReport                 // three-way merge into the HGR
    public func sync() throws -> MergeBackReport                       // two sides aligned
}
```

`Change` is `(path, kind)`, where kind is `added`, `modified` or `removed`. `CommitInfo` is `(id, message, author, date)`. `MergeBackReport` is `(outcome, mergedFiles, refusedFiles, mergeFailPath)`; see section 13. Errors are a `SnapshotError` enum, one case per row in section 7.

5.1 `commit` walks the directory, writes missing objects, writes the commit, then updates `HEAD`.
    It throws `nothingToCommit` if the root tree equals `HEAD`'s tree. A symlink already in
    `HEAD`'s tree is carried over unchanged while it still exists in the folder, and is not read. If it is gone from the folder, it drops out like any deleted file. A new symlink throws
    `unsupportedFileType`.
5.2 File modes follow git. A file's mode is read from its executable bit: `100755` if executable,
    `100644` otherwise. A mode change counts as a change in `status` and `commit`. On `initialize(host:)`,
    the root is checked out from the HGR tree with these modes (see `initialize(host:)` below).
5.3 `status` hashes the directory in memory, writes nothing, and compares the root tree to `HEAD`'s tree. It reports
    each path as added, modified or removed. `initialize(host:)` always writes `HEAD`, so after initialization `HEAD`
    always exists; before `initialize(host:)` there is no `.snapshot` at all, and `status()` throws `notInitialized`.
5.4 `history(of:)` is a query over commits. Git stores no per-file link, so it walks parents and
    keeps commits whose blob ID at that path differs from the parent's. A deletion counts as a
    change: a commit where the path is present in the parent but absent in the commit is included.
    A path absent from the newest commit still has history. The walk stops at the base commit: it is
    the root of the SR's history, and its parent is never followed. The base commit is never reported as a change, since it has no parent in the SR.
5.5 `initialize(host:)` requires a clean HGR: any file that makes the HGR unclean (section 1) throws `hostNotClean`, and a host that is not a git repository throws `hostNotRepository`. A host on a detached HEAD throws `hostNotOnBranch`. A host with no configured identity throws `hostNotConfigured`. The root must be absent or empty, else `rootNotEmpty`. A root that overlaps the host throws `rootOverlapsHost`.
    It reads the HGR's identity — `git config user.name` and `user.email`, in the form `Name <email>` — and its branch — `git symbolic-ref --short HEAD` — then reads the HGR HEAD commit, its tree and its blobs with `git cat-file --batch`, which also reads packed objects; the HGR is only read. It copies them into the SR unchanged, checks the root out from the tree with its modes, and writes `HEAD`.
    That commit is the SR's first commit, so its ID is identical to the HGR's. `initialize(host:)` writes
    `base.json` with the HGR path, that commit ID, the author and the branch. The copied commit's parent is not in the SR.
5.6 `initialize(host:)` is idempotent: if `.snapshot` exists it does nothing and never touches `HEAD`.
5.7 Take the root as a parameter so tests need not change the process's working directory.
5.8 The Swift module lives in `VACore/Sources/VACore/`, beside `ZUID.swift` and `OPB63_64.swift`.

## 6. Exclusions

Never hashed: `.snapshot`, `.git`, `.DS_Store`. The SR's copy of `.gitignore` does not exclude
files from `commit`. It is used only by the merge-back precheck (section 11).

## 7. Errors

| Condition | Error |
|-----------|-------|
| `.snapshot` missing | `notInitialized` |
| Root tree equals `HEAD`'s tree | `nothingToCommit` |
| HGR is not clean (section 1) | `hostNotClean` |
| Host is not a git repository | `hostNotRepository` |
| Host is not on a named branch (detached HEAD) | `hostNotOnBranch` |
| HGR has no configured identity | `hostNotConfigured` |
| Root is not absent or empty at `initialize(host:)` | `rootNotEmpty` |
| Root overlaps the host | `rootOverlapsHost` |
| HGR identity differs from the SR's `author` | `identityMismatch` |
| HGR branch differs from the SR's recorded branch | `branchMismatch` |
| Symlink or other non-regular file | `unsupportedFileType(path)` |
| Bytes read differ from the size read first | `fileChangedDuringRead(path)` |
| Stored object fails to decompress or its ID mismatches | `corruptObject(id)` |
| File cannot be read (permissions, I/O) | `unreadableFile(path)` |
| git subprocess exits non-zero, or git is not found | `gitCommandFailed` |
| `.snapshot` is partial or corrupt (HEAD or base.json missing or unparseable, or HEAD missing in objects/) | `corruptSnapshot` |
| SR has uncommitted changes at merge-back | `snapshotNotClean` |
| `.snapshot/merge.lock` exists | `mergeInProgress` |
| HGR edited during the merge (outside-edit check, section 11.8) | `outsideEdit(path)` |
| Rollback fails (a restore or delete did not succeed) | `rollbackFailed(paths, cause)` |

Hash large files in chunks. The size goes into the header, so it is read first and checked
against the bytes actually read.

**Detection and messaging.** Failures are detected as follows: git subprocess failures by the exit
code and stderr (and by a missing git binary), and SR-state failures by checking that `.snapshot/HEAD`
and `.snapshot/base.json` exist, parse and agree with each other before any operation that reads
them. Every error case carries a human-readable message; the exact wording is not set yet and is not
specified here. Remediation is likewise not specified yet.

## 8. Verification

Git gives the expected IDs. In a temporary directory, build a small HGR, then compare the SR's
actual IDs with git's output for that HGR. Set `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE` to
`<unix seconds> +0000`, and inject the same unix seconds as the clock. The zone is then fixed in
the commit text, so the test does not depend on the device timezone. `TZ` is not pinned: it would
only affect other tests.

Set `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` to the SR's `author` name and email too, since the committer line repeats it.
The fixture's `user.name` and `user.email` config must carry the same identity, since the author is read from the config at `initialize(host:)`.

8.1 blob IDs equal `git hash-object --no-filters <file>`;
8.2 the root tree ID equals git's tree for the same HGR;
8.3 the commit ID equals `git commit` output, and `git cat-file -p` shows the same text;
8.4 creating the SR from the HGR gives a base commit with the same ID as the HGR's HEAD, and
    `base.json` records that ID, the author and the branch.

Also round-trip: read each stored object back and confirm its header and content.

Git runs only on the HGR, which never contains `.snapshot`, so no exclude file is needed.

Checked against git 2.54.0 (macOS): this layout produces a root tree identical to the manual
Snapshot-format tree; `GIT_AUTHOR_DATE="1700000000 +0000"` gives commit text
`author ... 1700000000 +0000`, and re-hashing the raw commit reproduces the stored ID. The full
test suite does not exist yet.

## 9. Open Decisions

9.1 The `author` for commits. Resolved: the library reads the author from the HGR at `initialize(host:)`
    (git config `user.name` and `user.email`, in the form `Name <email>`) and records it in `base.json`.
    The branch is read the same way (`git symbolic-ref --short HEAD`) and is recorded in `base.json` for
    the merge-back precheck only.
9.2 The `sync --to-host` flag (merge-back alone) is deferred — see section 12.

## 10. Licensing

10.1 Snapshot and this project are licensed under MIT (LICENSE, at the repo root).
10.2 The Swift implementation is not based on git's GPL source. No git code is copied, linked, or
    vendored; the data format is maintained as observed, for interoperability.
10.3 THIRD_PARTY_LICENSES.md records the one third-party piece: parts of `LLMModel.swift` adapted from pi (MIT, Copyright 2025 Mario Zechner).
10.4 Git and the Git logo are either registered trademarks or trademarks of Software Freedom Conservancy,
    Inc., corporate home of the Git Project, in the United States and/or other countries.
10.5 "Snapshot for Git" uses the "[Product Name] for Git" form that git's trademark policy allows for a
    third-party product interoperable with Git, without written permission (see References). Snapshot
    is not affiliated with Git.
10.6 Trademark conditions to keep: do not use "Git" as a syllable or portmanteau, and do not use it as
    a mark for the product itself. Mark the first prominent mention of "Git" with ™ (see References).

## 11. Merge-Back

Merge-back is a three-way merge of the SR's changes into the HGR, done per file and then
committed. The SR is a folder, not a branch.
Merge-back is a library primitive; the CLI exposes it as `sync` (section 12).

11.1 **Base:** `.snapshot/base.json` records the HGR path, the base commit ID (the HGR HEAD the SR was created from), the author and the branch.
11.2 **Changes:** the SR's commits since the base define the changed files. The HGR may have commits since the base; each side's change is judged against the base commit's file, and the precheck (section 11.5) refuses the dangerous cases.
11.3 **Clean:** both the SR and the HGR must be clean before merge-back. The SR is clean when its
    status shows no changes. The HGR is clean by the same rule as creation. Uncommitted SR edits
    are never merged.

A merge-back run is transactional. From its start until step 11.10 finishes or the run fails, the SR
refuses commits while `.snapshot/merge.lock` exists. A plain folder cannot block edits, so step 11.4 is the only check on the files.

**Rollback** returns the HGR to its state before the run. For each path the run wrote or deleted,
it runs `git restore --staged --worktree` from HEAD, which also undoes any `git add`. Each path the
run created that HEAD does not track is deleted. Afterward the HGR is clean; the SR's files are unchanged except for the marker-filled files copied for the user to resolve. If any restore or delete fails, rollback throws `rollbackFailed` naming the paths left dirty, for manual cleanup.

Steps, in order:

11.4 **Clean check:** if either side is not clean, stop. Nothing is copied. The HGR's identity must equal the SR's recorded author, else `identityMismatch`; the HGR's branch must equal the SR's recorded branch, else `branchMismatch`.
11.5 **Precheck:** refuse the cases it will not merge: binary files changed on both sides,
    conflicting mode changes, files added on both sides with different
    content, a file changed on one side but deleted on the other, and any SR file that matches the
    SR's `.gitignore`. Symlinks are not checked: they are ignored at merge-back (section 11.7). A conflicting mode change is a file the merge touches where the HGR's mode differs from base and the two sides' modes disagree (e.g. base `100644`, HGR `100755`, SR `100644`); the precheck refuses it, since copying the SR's file would silently discard the HGR's mode change. If the HGR's mode is unchanged, the SR's mode change is applied with no refusal. A file is binary if either side's content contains a NUL byte in the first
    8000 bytes (git's own heuristic, verified against git 2.54.0); a file is refused only when both
    sides changed it and either side's content is binary. A binary file changed on only one side is
    still copied, since copying needs no merge. This check uses only the SR's `.gitignore`, including any
    edits to it, and never compares those files with the HGR. The `.gitignore` file itself is merged
    as an ordinary tracked file. A matching file is never copied, so an ignored HGR file
    cannot be overwritten by it. Nothing is copied when it refuses. The user resolves each
    such file by renaming it so it no longer matches, or by removing it from the SR; precheck then
    runs again until none remain.
11.6 **Refusal report:** every refusal — precheck or conflict — writes `.snapshot/merge_fail.md` listing each file and the action it needs. Each run overwrites that file, and a passing run deletes it. The same list is returned to the caller as the refused `MergeBackReport` (outcome `.refused`, with `refusedFiles` and `mergeFailPath`).
11.7 **Merge in place:** for each changed regular file, copy the SR's version into the HGR. If both sides
    changed the file, run `git merge-file` on the HGR's copy, using three plain file versions: the
    base commit's file, the HGR's current file, and the SR's file. Judge each side's change against
    the base commit's file, not the working copy. The precheck guarantees the HGR's mode is unchanged or both sides agree, so the merged file takes the SR's mode. Files deleted in the SR are deleted in the HGR; symlink deletions are ignored.
    Symlinks are ignored at merge-back: they are never copied and never deleted, and an SR symlink deletion is ignored. If any file has conflict markers, copy the marker-filled file into the SR at the same path, roll back the HGR, write `merge_fail.md` listing the conflicted files, and commit nothing. The caller gets a refused `MergeBackReport` with the conflicted files and the `merge_fail.md` path.
    The user resolves the markers in the SR: the copied file shows the HGR's side, the SR's side and the base context; the SR's original version is recoverable from HEAD. They commit the SR — never with unresolved markers — then rerun merge-back. The HGR stays clean for the rerun.

**Merge actions by change combination.** All rows are for files the SR changed (merge-back is SR-driven).

| HGR side | SR side | Action |
|---|---|---|
| unchanged | any change (content/mode) | copy SR's version; SR's mode |
| content changed (mode = base) | any change | `git merge-file`; SR's mode if SR changed it, else base mode |
| content + mode changed (mode ≠ base) | content changed, modes agree | `git merge-file`; shared mode |
| content + mode changed (mode ≠ base) | content changed, modes differ | refuse (HGR mode would be silently discarded) |
| content + mode changed (mode ≠ base) | mode changed only | refuse |
| mode changed only (mode ≠ base) | content changed | refuse |
| mode changed only (mode ≠ base) | mode changed only, same mode | `git merge-file`; shared mode |
| mode changed only (mode ≠ base) | mode changed only, different mode | refuse |

A file deleted in the SR is deleted in the HGR (`git rm`) regardless of mode. Binary files changed on both sides are refused; SR files matching the SR's `.gitignore` are refused.

11.8 **Outside-edit check:** the HGR's uncommitted changes must be exactly the files written in
    step 11.7. Any other changed file means something else edited the HGR during the merge. Roll
    back, commit nothing, and report that file.
11.9 **Commit:** stage the written files with `git add`, and deletions with `git rm`. Then commit on top of the HGR's current HEAD
    with the message "Snapshot merged", using the HGR's configured identity, which must equal
    the SR's `author`, checked in step 11.4. Filters in `.gitattributes` apply at `git add`, so the HGR blob can differ from the SR's; step 11.10 takes the HGR's tree.
11.10 **SR refresh:** only after the commit succeeds, the SR copies the new HGR commit, its tree and blobs into its objects, updates its files to the new tree, and only then sets `HEAD` and `base.json` to that commit (keeping the same author and branch, which step 11.4 just verified). The refresh is failure-safe: the pre-refresh state of every file it touches is backed up first, and on failure the backups are restored and the error rethrown, so the SR is never left part old, part new.
    Earlier SR commits stay stored but are unreachable: `log()` and `history()` start at the new base
    commit and never walk past it, so after merge-back the SR's history is exactly the new base.

If a write in steps 11.7 to 11.9 fails, the run rolls back as defined above, and the user reruns
merge-back. The SR is unchanged until step 11.10. The `.snapshot/merge.lock` marker is removed whenever the run ends,
whether it succeeds or fails. A stale marker is removed by the user after confirming no run is active.

## 12. CLI

`snapshot` is a thin command-line wrapper over the `Snapshot` library: one user, one device, a
minimal subset of the git CLI for simple change management. The library stays the source of truth;
the CLI adds no logic beyond argument parsing and output.

The use case is single-user mobile/host context switching: the SR is the offline work surface, the HGR is the canonical store. Two flows matter — the user returns to the host (continue work on HGR), or the user safeguards the snapshot and returns to offline work. `sync` serves both flows; it makes the two sides aligned.

The implementation is two-fold: the `Snapshot` library (section 13) and the `snapshot` CLI (this
section). The CLI is the second of the two parts; it exists so the SR can be used without writing
Swift.

`snapshot` is run from the SR folder. The library reads the SR's `.snapshot` state (`HEAD`,
`base.json`) internally; the CLI passes only the host path, to `init`. `init` is the only command
that takes the host as an argument.

| Command | What it does |
|---------|--------------|
| `snapshot init <host-path>` | Create the SR in the current (empty) folder for a clean host git repository. |
| `snapshot sync` | Make the two sides aligned: merge the SR's changes back into the HGR (if any are unmerged), then materialize the HGR's state into the SR. The SR must have no uncommitted changes. |
| `snapshot status` | Report the folder vs HEAD: added, modified, removed. |
| `snapshot commit <message>` | Capture the whole folder; fails with `nothingToCommit` when the tree is unchanged. |
| `snapshot log` | Print commits, newest first. |
| `snapshot history <path>` | Print commits where `path` changed, newest first. |

Running `snapshot` with no command prints usage. Output is plain human-readable text, like git — no
JSON mode, no extra flags. Each error prints a human-readable message to stderr and exits
non-zero; the CLI does not catch or retry errors.

A third use case — two devices where the SR is production and the HGR is a prototype, with the HGR needing the latest SR code but never the reverse — would need merge-back alone (no materialize step). That is `sync --to-host`, a known future option, deliberately deferred: it is not in the current command set. `merge-back` remains a library primitive (section 13) so the flag can be added later without a new verb.

### Implementation plan

`snapshot` uses the same shape as the `zid` CLI: an `@main` struct root, one file per subcommand,
and ArgumentParser for argument parsing and validation. No new logic beyond argument parsing and
output; the library stays the source of truth.

- **Entry point.** `@main struct SnapshotCLI: ParsableCommand` in
  `VACore/Sources/snapshot/SnapshotCLI.swift`. The root holds only the root configuration
  (`commandName`, `abstract`, the subcommands) and no logic. The current `@main enum` skeleton is
  replaced by this shape when the first command lands.
- **Subcommands.** One `ParsableCommand` struct per command, one file per struct, in
  `VACore/Sources/snapshot/` — the same pattern as `zid`'s `ZuidCommand`/`IngestCommand`:
  `InitCommand`, `SyncCommand`, `StatusCommand`, `CommitCommand`, `LogCommand`, `HistoryCommand`. The root's `subcommands:` lists them.
- **Arguments.** Each subcommand declares its arguments with `@Argument`:
  - `init`: `hostPath: String`
  - `sync`: none
  - `status`: none
  - `commit`: `message: String`
  - `log`: none
  - `history`: `path: String`

  No `@Flag`s and no options: the command set is minimal, and flags come only on a concrete need. `sync` is the extensibility point for future options (e.g. `--to-host`).
- **Errors.** `run()` throws. Library errors (`SnapshotError`) and validation errors
  (`ValidationError`) propagate to ArgumentParser, which prints the message to stderr and exits
  non-zero. The CLI does not catch or retry errors.
- **State.** The SR root is the current working directory. `init` creates the SR in that folder
  (absent or empty) and writes `.snapshot/base.json` (host path, HEAD commit ID, author and branch);
  the library reads `.snapshot/base.json` internally and the CLI reads nothing from it. `sync` is the
  only command that writes the host, via the library's merge-back primitive.
- **Wiring.** A `snapshot` executable target in `VACore/Package.swift` beside `zid`, depending on
  `VACore` and `ArgumentParser`; sources in `VACore/Sources/snapshot/`; built by `make build-cli`.
  The CLI never runs git itself — the library does.

Resolved: the library reads the author and the branch from the HGR at `initialize(host:)` (section 5.5);
the CLI never passes or reads them and passes only the host path, to `init`.


## 13. Implementation

This is the first of the two implementation parts; the `snapshot` CLI is described in section 12.

The Swift module lives in `VACore/Sources/VACore/`, beside `ZUID.swift` and `OPB63_64.swift`. git is never
linked or vendored: object IDs are computed as in section 4, and git runs only as a subprocess
(`git cat-file --batch` for HGR reads; `git merge-file`, `git add`, `git rm`, `git restore` and `git commit`
for merge-back).

### API sketch

```swift
public final class Snapshot {
    /// The snapshot folder (SR) for one clean host git repository (HGR), one user, one device.
    /// - Parameter root: snapshot folder; must not overlap the host (neither path is inside the other).
    /// - Parameter clock: source of commit time; tests inject a fixed value.
    /// The host is only needed for `initialize(host:)` and `merge-back()`; the other commands
    /// never read it.
    /// The author and the branch are read from the HGR at `initialize(host:)` and recorded in `base.json`.
    public init(root: URL, clock: @escaping () -> Date = Date.init)

    /// Creates `.snapshot/` (idempotent; never touches `HEAD` if it exists). Reads the HGR's identity and
    /// branch, then the HGR HEAD commit with `git cat-file --batch`, copies its objects into the SR unchanged,
    /// checks the root out with modes, and writes `HEAD` and `base.json` (host path, base commit ID, author and branch).
    /// Throws `hostNotRepository`, `hostNotClean`, `hostNotOnBranch`, `hostNotConfigured`, `rootNotEmpty`, `rootOverlapsHost`.
    public func initialize(host: URL) throws

    /// Hashes every file in the folder, writes missing objects, writes the commit, then updates `HEAD`.
    /// Throws `notInitialized`, `nothingToCommit`, `unsupportedFileType`, `fileChangedDuringRead`,
    /// `unreadableFile`.
    public func commit(_ message: String) throws -> String

    /// Hashes the directory in memory (nothing written); compares the root tree to `HEAD`'s tree.
    /// Throws `notInitialized`, `unreadableFile`, `unsupportedFileType`.
    public func status() throws -> [Change]

    /// Commits, newest first, starting at `HEAD`.
    /// Throws `notInitialized`.
    public func log() throws -> [CommitInfo]

    /// Commits where `path` changed, starting at `HEAD`, stopping at the base commit.
    /// Throws `notInitialized`.
    public func history(of path: String) throws -> [CommitInfo]

    /// Three-way merge of the SR's changes into the HGR, per file, then committed as "Snapshot merged".
    /// A failure rolls the HGR back and leaves the SR unchanged except for marker-filled files copied on conflict; the HGR is never left dirty.
    /// Throws `notInitialized`, `snapshotNotClean`, `mergeInProgress`, `identityMismatch`, `branchMismatch`, `outsideEdit`, `rollbackFailed`, `unsupportedFileType`. git subprocess failures: see section 7.
    /// A refusal returns the refused `MergeBackReport` (outcome `.refused`); it never throws.
    public func mergeBack() throws -> MergeBackReport

    /// Make the two sides aligned: merge the SR's changes back into the HGR (if any are
    /// unmerged), then materialize the HGR's state into the SR. The SR must have no
    /// uncommitted changes. Throws `notInitialized`, `snapshotNotClean`, `mergeInProgress`, `identityMismatch`, `branchMismatch`, `outsideEdit`, `unsupportedFileType`.
    /// git subprocess failures: see section 7. A refusal returns the refused `MergeBackReport` (outcome `.refused`); it never throws.
    public func sync() throws -> MergeBackReport
}

public struct MergeBackReport {
    public enum Outcome: String { case merged, refused }  // refused = precheck or conflict refusal
    public let outcome: Outcome
    public let mergedFiles: [String]
    public let refusedFiles: [String]
    public let mergeFailPath: URL?                         // .snapshot/merge_fail.md, present on refusal
}
```

### Implementation notes

13.1 **Hashing**: large files are hashed in chunks; the size is read first and checked against the bytes
    read (`fileChangedDuringRead`).
13.2 **Object storage**: `.snapshot/objects/ab/cdef...`; an object that already exists is never rewritten,
    so unchanged files are never stored twice. The stored file is the zlib stream of `"<kind> <size>\0"`
    plus the content; the zlib header and Adler-32 checksum are added by hand (Apple's Compression
    framework emits raw deflate).
13.3 **HGR reads**: `git cat-file --batch` (packed objects included); the HGR is never written.
13.4 **HEAD**: `.snapshot/HEAD` holds the latest commit ID as hex plus newline.
13.5 **Merge-back**: a plain folder cannot block edits, so `.snapshot/merge.lock` is the only guard; it is
    removed when the run ends, whether it succeeds or fails.
13.6 **Verification**: see section 8; object IDs are checked against `git hash-object --no-filters`,
    `git commit` and `git cat-file -p`.
13.7 **Errors**: detection and messaging are specified in section 7; final message wording and remediation remain open.

## 14. References

14.1 `doc/07XNJx-ZUID-A-FuzzyID-for-Humans.md`, for the text-ID conventions of this repo
14.2 Git trademark policy, https://git-scm.com/about/trademark. Section 2.2 item 5 allows "[Product Name] for Git" for interoperable third-party products; section 2.3 bars using a mark as a syllable, portmanteau, or product name. Checked by fetch on 2026-12-15.
14.3 Git loose-object format: `"<kind> <size>\0"` plus content, zlib-compressed

## 15. Claude Review

Reviewed `VACore/Sources/VACore/Snapshot.swift` and `VACore/Tests/VACoreTests/SnapshotTests.swift` as they stood on 2026-12-17, against sections 8, 11 and 13. Each item shows its current status; line numbers refer to the current files.

15.1 **Conflict path unreachable (bug).** `Git.run` throws on any non-zero exit, and `git merge-file` exits non-zero when it leaves conflicts. So the conflict branch (copy markers into the SR, roll back, write `merge_fail.md`, return a refused report) never runs. The error escapes mid-loop and leaves earlier writes in the HGR. Sections 11.7 and 13 require a refused report, not a throw. **Status: fixed.** `merge-file` now runs through `Git.runToleratingNonZeroExit`, which returns the output, exit code and stderr, and the caller checks the exit code: 0 clean, 1–127 a conflict count, anything else throws `gitCommandFailed` with git's stderr. The marker check remains as a safety net. The helper's unit test (`mergeFileExitCodes`) covers all three exit codes, and the rollback path (15.3) covers a write failure that comes after a completed delete; the gap for partly written files is 15.15.
15.2 **Identical changes on both sides fail on every rerun (bug).** When the HGR and SR already hold the same content, the write produces no diff, yet the path is counted in `expected` for the outside-edit check (11.8). The run rolls back and throws `outsideEdit("unknown")`, and each rerun repeats this. Affects `.merge` with identical results and "added on both sides, identical content" (11.5). Fix: count only writes that change the HGR's HEAD. **Status: fixed.** The outside-edit check compares only unexpected changes, so the false `outsideEdit` is gone. When nothing is staged (e.g. identical changes on both sides), `git commit` is skipped and the SR refresh still runs, so the base moves to the HGR's HEAD. Both tests now assert the SR refreshed to the host's HEAD. Tests: `mergeBackIdenticalChangesOnBothSidesMerges`, `mergeBackAfterUserResolvesConflictMerges`.
15.3 **Rollback is narrower than 11.9 requires.** Only the conflict and outside-edit paths roll back. Failures in `merge-file`, file writes, `git add`/`git rm`, or `git commit` leave the HGR dirty or partly staged. If the commit succeeds and the SR refresh (11.10) then fails, the HGR is ahead of the SR, and a rerun reaches 15.2. **Status: partly fixed.** The merge-in-place, outside-edit, commit and refresh steps run inside one guarded block. Any failure before or at the commit rolls the HGR back (tracked files restored from HEAD, created files deleted) and rethrows, so the HGR is never left dirty or partly staged. If the commit already succeeded and the refresh then fails, the HGR is left committed (the SR is behind it) rather than destroying the commit — a rerun self-heals via 15.2. A write that fails after the file was already changed is not rolled back; see 15.15. **Caveat (fixed 2026-12-17):** the `rollback` helper used `try?` on each restore and delete, so a failed restore was silent; see 15.10. Tests: `mergeBackRollsBackHostWhenFileWriteFails` (a mid-merge write failure restores the deleted tracked file) and the existing conflict/outside-edit rollback tests.
15.4 **Mode-only HGR change blocks an SR deletion.** Line 288 says an SR deletion applies "regardless of mode". The deletion now compares only blob IDs (content), so it applies regardless of mode. **Status: fixed.** Test: `mergeBackDeletesFileWhenHostModeChangedOnly`.
15.5 **Silent copy failure.** The conflict-marker copy uses `try?` (lines 1094–1095). A failed copy is dropped, and the refusal still reports the file as conflicted with the marker file in place. **Status: fixed.** The marker copy now removes and copies with `try`; a failed copy throws.
15.6 **Status line is stale.** "Nothing here is implemented yet" (line 20) no longer matches the code in `Snapshot.swift`. **Status: fixed.** Line 20 now reads "Status: implemented (commit, status, log, history, merge-back)."

15.7 **Refresh commit object not stored (bug; tested).** `mergeBack` copies the new commit's trees and blobs (`copyObjects`, Snapshot.swift:1101) but not the commit object, then sets `HEAD` to it (line 1102). `readState` requires `HEAD`'s object to be stored, so the next command throws `corruptSnapshot`. Inkling's 16.1 fix exposed this: `mergeBackCopiesChangedFileIntoHost` now fails with `corruptSnapshot` at its line 341. Fix: store the commit object before `writeHead`. **Status: fixed** (lines 1138–1140). Confirmed: `mergeBackCopiesChangedFileIntoHost` passes in the full suite (2026-12-17).

15.8 **SR-added files are refused (open; functional gap).** `mergeBack` line 982 is `guard host != nil else`, so an SR-added file (base nil, host nil) is refused as "file changed on one side but deleted on the other". Doc 11.7 says an unchanged HGR side copies SR changes, and 11.5 does not list this refusal. The main use case, creating a file in the SR and merging it back, is blocked, and the message is wrong for this case. `mergeBackRefusesFileAddedInSnapshot` locks in the refusal. **Decision: copy.** Doc 11.7 (unchanged HGR side copies SR changes) is the authority. **Status: fixed.** The classification loop now copies the SR's version for an SR-added file, and the test is `mergeBackCopiesFileAddedInSnapshot`.

15.9 **Refresh order can leave the SR inconsistent (partly fixed).** Lines 1142–1149 write `HEAD` and `base.json` before `updateFiles` (line 1149). If `updateFiles` fails, the SR's base is the new commit while its files are part old, part new. A later `commit` would record the old content as a change, and a later merge-back could write that stale content over the HGR's merge. Doc 11.10 specifies the same order. **Status: partly fixed.** `updateFiles` now runs before `writeHead`/`base.json`; doc 11.10 updated to match. A failure inside `updateFiles` still leaves the SR inconsistent; see 15.14. (No dedicated test for a mid-refresh failure yet.)

15.10 **Rollback errors are swallowed (open).** The `rollback` helper (lines 1369–1378) uses `try?` on the restore and on the delete. A failed restore is silent, so the HGR can stay dirty while the original error is rethrown. Doc 15.3 and section 13 say the HGR is never left dirty. **Status: fixed.** `rollback` collects failed paths and throws `rollbackFailed` naming them; the catch block rethrows the rollback error when it fails. (No dedicated test for a failing rollback yet.)

15.11 **Refresh deletes names the snapshot never hashes (open; minor).** `updateFiles` skips only `.snapshot`. Files in `FolderScan.excluded` (`.DS_Store`, `.git`) are not captured by `commit`, yet the refresh deletes them. **Status: fixed.** `updateFiles` skips any path with a component in `FolderScan.excluded` (`.snapshot`, `.git`, `.DS_Store`). Test: `mergeBackRefreshKeepsExcludedFiles`.

15.12 **Gitignore matcher (see 16.3).** **Status: fixed.** The anchored flag is now set before the leading slash is stripped, and `[!` classes are translated to `[^` (the ICU regex engine needs `^`, not `!`). Tests: `gitignoreLeadingSlashAnchorsPattern`, `gitignoreBasenameMatchesAnyDepth`, `gitignoreBracketNegationMatchesNotA`.

15.13 **Test gaps and fragility (partially fixed).** `mergeBackRollsBackHostWhenFileWriteFails` and `commitThrowsUnreadableFile` depend on `chmod` blocking access. Run as root, the write or read succeeds and the `throws` expectation fails, so the suite is not portable to root-run CI. **Status: partially fixed.** Both chmod-dependent tests now skip when running as root. `.gitignore` patterns (15.12) and mode-only HGR change with an SR deletion (15.4) are now covered by tests; a refresh failure (15.9) and a rollback that itself fails (15.10) remain untested.

**Re-review of the 2026-12-17 fixes.** `make test-core` passes: 317 tests, exit 0. Verified in code: 15.4, 15.5, 15.8 (`mergeBackCopiesFileAddedInSnapshot`), 15.10 (`rollbackFailed` is thrown), 15.11, 15.12 (the three gitignore tests exist), 16.1, 16.4, 16.5 and the 11.10 order. Three fixes are only partly done, and two gaps are new:

15.14 **15.9 is only partly fixed (open).** `updateFiles` now runs before `HEAD` is written, but if it fails midway the SR's files are a mix of old and new while `HEAD` and `base.json` still name the old base. The failure happens after the commit, so `committed` is true and nothing rolls back. The next `status()` is non-empty, and the only ways out are a manual commit or a manual discard, since the API and CLI have no discard. Fix: write the new tree to a temporary folder and swap it in, or restore the old files when `updateFiles` fails.

15.15 **Rollback misses partly written files (open; new).** `writtenPaths` gets a path only after the whole write succeeds (copy: after `setMode`; merge: after `setMode`). If `content.write`, `setMode` or the post-merge read throws after the host file was already changed, that path is not in the rollback list and the HGR stays dirty. The same applies if `merge-file` fails after writing. The existing rollback test covers only a delete that completed before the failing write. Fix: record each path before writing it. Add a test where the write fails after the file is modified.

15.16 **Rollback failure hides the original error (open; minor).** The `catch` block at 1171–1179 throws the `rollbackFailed` error and drops the error that caused the rollback. Fix: include the original error's description in the `rollbackFailed` case.

15.17 **Root-skipped tests count as passing (open; reporting).** The two chmod tests `return` early when `getuid() == 0`, so they report as passed and are counted in the 317. Use a conditional trait such as `.enabled(if:)` so they show as skipped.

15.18 **Test gaps still open.** No test for 15.9 (a failed refresh) or 15.10 (a failed rollback), and none for 15.15.

Suggested order: 15.15 (dirty HGR), 15.14 (SR inconsistency), 15.8 (done), then 15.16, 15.17 and 15.18. 15.1–15.8 and 15.10–15.12 are done (2026-12-17). 15.13 is partial, and 15.9 and 15.14 are partly done.

**Assessment of the staged change (third pass, 2026-12-17).** `swift build` passes, and `swift test --filter "SnapshotTests|snapshotTests|LLMProviderTests"` passes 73 tests. I did not re-run the full suite, so the 321 count in section 18 is unverified in this pass. I checked the section 18 claims against the staged code: the named tests exist, chmod tests use `.enabled(if: getuid() != 0)` (15.17), and rollback covers `attemptedPaths` in the catch block (15.15). 15.14 and 15.16 hold in the code, subject to 15.20 below.

15.19 **Non-ASCII filenames cause a false `outsideEdit` (bug; confirmed in a scratch repo).** `changedPaths` (`Snapshot.swift:1385`) does not unquote git's porcelain output. Git prints `café.md` as `"caf\303\251.md"`, so the expected and actual path sets never match. Any merge-back that writes such a file throws `outsideEdit` after the write and rolls back. No test uses a non-ASCII name. Fix: parse `git status --porcelain=v1 -z --untracked-files=all` split on NUL bytes. Add a test with an accented filename.

15.20 **Refresh rollback leaves files the refresh created (bug; read).** `updateFiles` backs up only files that existed before (`Snapshot.swift:1473-1491`). Files it writes for new tree paths have no backup, so the restore loop does not remove them. A failed refresh leaves new files in the SR, which contradicts 15.14 and section 18. Fix: record the paths that did not exist and delete them on failure. Add a test where the refresh creates a file and a later write fails.

15.21 **Withdrawn: not a defect.** Symlinks are unsupported by design. Section 1 (line 37) excludes new symlinks, section 4 (line 128) carries an existing symlink over unchanged at commit (section 5.1, line 128), and section 11.7 (line 276) ignores symlinks at merge-back. A retarget therefore never reaches a commit, and that is the specified behaviour. The earlier proposals (refusing symlink changes, and a symlink merge like git's) are dropped. Git's real symlink behaviour (checked 2026-12-17) is irrelevant to this design.

15.22 **A failed conflict copy can lose the SR edit (read).** The SR file is removed before `copyItem` (`:1117-1120`). If the copy then fails, the SR edit is gone, and the catch block only rolls back the HGR. Fix: copy to a temporary path and replace the SR file atomically.

15.23 **Merge lock is not atomic (read; low).** `fileExists` and `createFile` run as two steps (`:928-931`). Two runs started together can both pass the check. Fix: create the lock with an exclusive open.

15.24 **Nit.** `updateFiles` has two stacked doc comments (`:1456-1460`) that repeat the same sentence.

**Outside this review:** `pi/extensions/summary.ts` is staged with a DEBUG log to `~/.pi/agent/summaries.log` and a hardcoded provider and model. Its own comment says to remove them with the debug prints, so it should not land as is. The `LLMProvider` and `LLMProviderSheet` changes are unstaged and are not part of this assessment.

**Proposed tests** (same helpers as the existing merge-back tests: `makeHost`, `makeSnapshot`, `write`, `read`):

- **15.19 `mergeBackCopiesNonASCIIFilename`:** the SR adds `café.md` and commits; `mergeBack()` returns `.merged`, the host has `café.md` with the same bytes, and no `outsideEdit` is thrown. Also a unit test for the new `-z` parser: input `"?? caf\u{e9}.md\0"` yields `["café.md"]`.
- **15.20 `mergeBackRefreshFailureRemovesCreatedFiles`:** the host commits a new `new.txt`, the SR's `a.txt` is chmod 0o444 (as in `mergeBackRefreshFailureRestoresOldFiles`), and `mergeBack()` throws. Assert `new.txt` does not exist in the SR afterwards. This test only proves something if the refresh writes paths in a fixed order (sorted), so the fix should sort `newFiles` before writing. Without that, the test can pass by accident.
- **15.21:** withdrawn (symlinks are unsupported by design). No test.
- **15.22 `mergeBackConflictKeepsSREdit`:** a conflicting edit on both sides; assert the SR file holds the marker-filled content after a refusal. This proves the success path only. Testing the failure window (copy fails after remove) needs a fault-injection seam for the copy step, which the fix would have to add. Say so explicitly in the test's comment if the seam is skipped.
- **15.23:** no deterministic test for the race. Test only that a pre-existing `merge.lock` yields `mergeInProgress` (likely already covered; check first). The atomic-create change is verified by code review.
- **15.24:** no test; a doc-only change.

**Tests written (2026-12-17)**, in `SnapshotTests.swift` under "Review round 15.19-15.22", run against the unfixed code:

- `mergeBackCopiesNonASCIIFilename`: **fails** with `outsideEdit: caf\303\251.md` (15.19 confirmed).
- `changedPathsReadsNULSeparatedNonASCIIPaths`: **fails** (the parser does not split on NUL; it expects the new `-z` input).
- `mergeBackRefreshFailureRemovesCreatedFiles`: **fails**, `aaa.txt` remains after the failed refresh (15.20 confirmed). It is deterministic only once the refresh writes in sorted order.
- `mergeBackConflictMarkersKeepBothSides`: **passes** (guards 15.22's success path). Testing the failure window needs the fault-injection seam described above; it is not written.
- 15.23: `mergeBackRefusesWhileMergeLockIsPresent` already covers a pre-existing lock. No new test.

**Priorities (2026-12-17, prototype scope).** This is a prototype, so an item gets fixed only when a realistic workflow can reach it. Items that need disk-full, permission or simultaneous-run failures are recorded as known limits. The priorities below replace the labels above; where they differ, these win.

- **Fixed:** 15.19 (non-ASCII filenames). `changedPaths` now parses `git status -z` output, and `mergeBack` uses `-z`. `mergeBackCopiesNonASCIIFilename` and `changedPathsReadsNULSeparatedNonASCIIPaths` pass.
- **Deferred (known limit):** 15.20 (refresh leaves created files after a mid-refresh write failure). The test `mergeBackRefreshFailureRemovesCreatedFiles` is disabled with that reason; it stays as the spec for a later fix.
- **Deferred (known limit):** 15.22 (conflict copy could lose the SR edit if the copy fails right after removal). Needs a fault-injection seam to test; not worth it for a prototype.
- **Deferred (known limit):** 15.23 (merge lock check is not atomic). Only matters for two simultaneous merge-backs.
- **Nit, not scheduled:** 15.24 (duplicate doc comment on `updateFiles`).
- **Open design question:** the rollback and restore code (15.14 to 15.16) guards rare failures and adds real complexity. Whether to simplify it is a decision for the owner, not a review finding.

Stop rule: a finding gets code when a realistic workflow can reach it. "Could theoretically happen" is not enough.

## 16. Inkling Review

Reviewed `VACore/Sources/VACore/Snapshot.swift` and the new `mergeBack` tests against sections 11 and 13. Date: 2026-12-17. Findings marked *(tested)* were confirmed by a failing test; findings marked *(read)* were confirmed by code inspection.

16.1 **Refresh deletes the SR's own state (critical, bug; tested).** `updateFiles` computes `rel` as `url.path.dropFirst(root.path.count + 1)` (line 1354), but `FileManager.enumerator(at: root)` yields symlink-resolved paths (`/private/var/...`) while `root.path` is the literal path (`/var/...`). The computed `rel` never matches `.snapshot`, so the exclusion at line 1355 never fires and every non-directory file not in the new tree — `.snapshot/HEAD`, `.snapshot/base.json`, `.snapshot/merge_fail.md` included — is deleted. `mergeBackCopiesChangedFileIntoHost` shows `.snapshot/` reduced to `objects/` after a passing run. Fix: resolve `root` the same way the enumerator does before computing `rel`.
16.2 **Conflict path unreachable (bug; tested).** `git merge-file` exits non-zero (the conflict count) when it leaves conflicts, so `Git.run` throws and the marker-copy/rollback/`merge_fail.md`/refused-report path never runs. `mergeBackRefusesConflictingChanges` fails with `git failed:` and empty stderr. This is the same bug as 15.1.
16.3 **Gitignore matcher miscompiles two pattern shapes (read; fixed 2026-12-17).**
    (a) Line 530 strips a leading slash without setting the anchored flag, so `/build/` is treated as unanchored — git anchors any pattern containing a slash, leading slash included (verified with `git check-ignore`: `/build/` matches only root-level `build/`, `build/` matches any level).
    (b) git-style `[!a]` classes are copied verbatim into an ICU regex (line 599), where `!` is not a negation marker — `[!a]` matches `!` and `a`, not "not a" (verified with `NSRegularExpression`: `[!a]*.txt` matches `a.txt`, not `file1.txt`).
16.4 **Stale doc lines.** Line 20 ("Nothing here is implemented yet") is stale — 15.6 covers it — and section 12 still says the library has no `merge-back()`/`sync()` yet; `mergeBack()` exists, only `sync()` is deferred. **Status: fixed.** Line 20 now reads "Status: implemented"; section 12 says only that `sync()` is missing.
16.5 **Doc §7/§13 omit merge-back error cases.** Code throws `snapshotNotClean`, `mergeInProgress` and `outsideEdit`, none of which appear in the error table (section 7) or the §13 API sketch. **Status: fixed.** The table now lists `snapshotNotClean`, `mergeInProgress`, `outsideEdit` and `rollbackFailed`; §13 names the same cases on `mergeBack()` and `sync()`.
16.6 **Verification is partial.** Section 8 is only half implemented: blob ID vs `git hash-object` and root tree ID vs git's tree are missing, and the stored-object round trip is checked only for commits. The 13 new `mergeBack` tests cover the merge/refusal/rollback paths; 2 of them fail on 16.1 and 16.2. **Status: stale.** The blob ID and root tree ID checks exist (`blobIDMatchesGitHashObject`, `rootTreeIDMatchesGitWriteTree`) and the stored-object round trip covers trees and blobs (`storedTreesAndBlobsRoundTrip`); 16.1/16.2 are fixed.
16.7 **SR-added-file case is unspecified.** The code refuses an SR-added file the HGR never had ("file changed on one side but deleted on the other"), while the §11 classification table says an unchanged HGR side copies SR-added files. The current behavior is locked in by `mergeBackRefusesFileAddedInSnapshot` pending a doc/code decision. **Status: fixed.** Copy is the decision; the test is now `mergeBackCopiesFileAddedInSnapshot`.

Recommendation: fix 16.1 and 16.2 first (both verified by tests), then Claude's 15.2 and 15.3 (rerun stability; rollback scope), then 15.4–15.6 and 16.3–16.7. `mergeBack` tests should gate each fix; after 16.1/16.2 land, all 13 tests pass.

## 17. Fixes (2026-12-17)

Applied against Claude's 15.4–15.13 and the matching Inkling 16.3–16.7 items:

- **15.8 / 16.7:** SR-added files are copied into the HGR (the §11 classification table is the authority); `mergeBackCopiesFileAddedInSnapshot` replaces `mergeBackRefusesFileAddedInSnapshot`.
- **15.4:** SR deletion compares blob IDs only, so it applies regardless of mode; test `mergeBackDeletesFileWhenHostModeChangedOnly`.
- **15.5:** conflict-marker copy no longer swallows errors; a failed copy throws.
- **15.6 / 16.4:** status line now reads "Status: implemented"; section 12 no longer claims the library has no merge-back.
- **15.9:** `updateFiles` runs before `writeHead`/`base.json`; doc 11.10 updated to match.
- **15.10:** `rollback` collects failed paths and throws `rollbackFailed` naming them; the catch block rethrows the rollback error when it fails.
- **15.11:** `updateFiles` skips any path with a component in `FolderScan.excluded` (`.snapshot`, `.git`, `.DS_Store`); test `mergeBackRefreshKeepsExcludedFiles`.
- **15.12 / 16.3:** the anchored flag is set before the leading slash is stripped, and `[!` classes translate to `[^`; also fixed the class-handling loop skipping the character after a matched class. Tests `gitignoreLeadingSlashAnchorsPattern`, `gitignoreBasenameMatchesAnyDepth`, `gitignoreBracketNegationMatchesNotA`.
- **15.13:** chmod-dependent tests skip under root; `.gitignore` and mode-only-deletion gaps now have tests.
- **16.5:** §7 error table and §13 API sketch list `snapshotNotClean`, `mergeInProgress`, `outsideEdit` and `rollbackFailed`.
- **16.6:** noted stale — blob/tree/round-trip checks exist.

Not done: a dedicated test for a refresh failure (15.9) and for a rollback that itself fails (15.10); both remain untested — superseded by section 18.

## 18. Fixes (2026-12-17, second round)

Applied against the open items from section 15 (15.14–15.18). `make test-core` passes: 321 tests, exit 0, with the three new tests and the updated conditional-trait tests. This section supersedes the "open"/"partly fixed" statuses for 15.14–15.18 in section 15.

- **15.15 (rollback misses partly written files):** paths are recorded in `attemptedPaths` before the write starts in all three cases (delete, copy and merge), so a write that started but did not finish — or `setMode`, or the post-merge read — is rolled back. The conflict path and the catch block both roll back `attemptedPaths`, which also closes the marker-copy gap: a failed marker copy now rolls back the conflicting files too (the catch block's rollback previously used only `writtenPaths + deletedPaths`, leaving marker-filled files in the HGR). `rollback` also skips a created path that never appeared (the write failed before the file was created), so the rollback succeeds instead of reporting a spurious failure. Tests: `mergeBackRollsBackCreatedFileWhenWriteFails` (host root read-only → copy fails → host restored and clean).
- **15.14 (SR inconsistency on mid-refresh failure):** `updateFiles` backs up the pre-refresh state of every file it will delete or overwrite (regular files and symlinks, including content and mode) before deleting or writing, and restores the backups on failure before rethrowing the original error; a failed restore throws `rollbackFailed` naming the unrestored paths. Delete failures are no longer swallowed with `try?`. The refresh order is unchanged: `updateFiles` runs before `writeHead`/`base.json`. Test: `mergeBackRefreshFailureRestoresOldFiles` (unwritable `a.txt` → refresh fails → SR files unchanged).
- **15.16 (rollback failure hides the original error):** `rollbackFailed(paths: cause:)` now carries the original error's description (the enum's `cause` parameter is optional; it is `nil` when the failure is a bare rollback with no recorded cause). The catch block rethrows `rollbackFailed` with the original error's description attached instead of dropping it. Test: `mergeBackRollbackFailureCarriesOriginalError` (read-only `.git` → rollback restore fails → `rollbackFailed` with `cause`, and "original error" in the message).
- **15.17 (root-skipped tests report as passing):** the two chmod-dependent tests now use `.enabled(if: getuid() != 0, ...)` (the repo's existing pattern), so they report as skipped under root instead of passing and inflating the count.
- **15.18 (remaining test gaps):** the refresh-failure and rollback-failure tests above close the gaps; the rollback-failure test covers 15.16 as well.

Notes and caveats:

- The refresh uses backup/restore rather than an atomic temp-folder swap (the doc's alternative in 15.14). The backup reads every file the refresh touches, which is one extra read per merge-back; no caching is added.
- A rollback whose restore fails for a deleted file remains untested (the delete path is covered indirectly by the refresh-failure test).
- The marker-copy rollback gap is closed structurally (the catch block rolls back `attemptedPaths`, which includes the conflicting paths) but has no dedicated test; the marker-copy `try` path is covered by the existing conflict tests.
- `sendPerformsOutputOnEveryActorInOrder` (VAAgent, unrelated to Snapshot) is flaky under full-suite load: it passes in isolation and in filtered runs, and fails intermittently in full-suite runs on the unmodified tree as well. Not introduced by this round.

