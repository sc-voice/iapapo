import Foundation

/// Git's per-operation state files and directories in the git directory.
let snapshotGitOperationMarkers = [
  "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG",
  "REBASE_HEAD", "rebase-merge", "rebase-apply",
]

/// The host-interaction surface `Snapshot` needs for its initialize path.
/// Internal: the public contract stays `Snapshot`.
///
/// The implementation hides the git invocation — status parsing, marker
/// resolution and object reads stay inside the implementations, so `Snapshot`
/// never sees git vocabulary.
protocol SnapshotGit {
  /// Paths of files with uncommitted changes (modified, added, removed,
  /// untracked), sorted by path.
  func uncommittedFiles() throws -> [String]
  /// Names of operation markers currently present in the host's git directory.
  func existingOperationMarkers() throws -> [String]
  /// The short name of the branch HEAD points at (`main` for `refs/heads/main`).
  /// Throws `hostNotOnBranch` when HEAD is detached or not a named branch.
  func branch() throws -> String
  /// The host's author in `Name <email>` form.
  /// Throws `hostNotConfigured` when the identity is missing.
  func author() throws -> String
  /// The object ID of the host's HEAD commit.
  /// Throws `gitCommandFailed` with "host has no commit" when absent.
  func headCommitID() throws -> String
  /// The object stored under `id`, checked against `kind`.
  /// Throws `corruptObject` when the stored object does not check out.
  func readObject(_ id: String, kind: String) throws -> Data
  /// Releases anything the implementation holds (e.g. a long-running git process).
  func close()
}

/// The implementation for the current platform: subprocess git on macOS,
/// pure Swift elsewhere.
func makeSnapshotGit(host: URL) -> any SnapshotGit {
  #if os(macOS)
    return SnapshotGitMac(host: host)
  #else
    return SnapshotSwiftyGit(host: host)
  #endif
}
