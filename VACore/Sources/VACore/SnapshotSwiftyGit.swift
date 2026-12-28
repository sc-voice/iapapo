import Foundation

/// iOS implementation: pure Swift, no git subprocess.
///
/// This is a deliberately early, dependency-free slice of the iOS backend —
/// the exact SwiftyGit package is not confirmed yet, so the host is read the
/// way `Snapshot` does it everywhere else: read the host's HEAD commit and
/// tree via its loose-object store, scan the host folder and compare. It
/// covers the initialize path's use cases; worktrees and `.git`-as-a-file are
/// not supported (macOS-only for now).
///
/// Two approximations versus the macOS path: identity is read from the host's
/// own `.git/config` (a global or system config is not available in the app
/// sandbox), and the short branch name is derived from `refs/heads/<name>`.
final class SnapshotSwiftyGit: SnapshotGit {
  private let host: URL

  init(host: URL) {
    self.host = host
  }

  func uncommittedFiles() throws -> [String] {
    let commitID = try headCommitID()
    let store = ObjectStore(directory: gitDir.appendingPathComponent("objects"))
    let headFiles = try store.flatten(tree: store.readCommit(commitID).tree)
    var scan = FolderScan(
      root: host,
      headFiles: headFiles,
      contains: { _ in true },
      sink: { _, _, _ in },
    )
    _ = try scan.run()
    return Snapshot.changes(from: headFiles, to: scan.files).map(\.path)
  }

  func existingOperationMarkers() throws -> [String] {
    snapshotGitOperationMarkers.filter { marker in
      FileManager.default.fileExists(atPath: gitDir.appendingPathComponent(marker).path)
    }
  }

  func branch() throws -> String {
    let headText = try String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
    guard headText.hasPrefix("ref:") else { throw SnapshotError.hostNotOnBranch }
    let ref = headText.dropFirst("ref:".count)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard ref.hasPrefix("refs/heads/") else { throw SnapshotError.hostNotOnBranch }
    let branch = String(ref.dropFirst("refs/heads/".count))
    guard !branch.isEmpty else { throw SnapshotError.hostNotOnBranch }
    return branch
  }

  func author() throws -> String {
    let config = try String(contentsOf: gitDir.appendingPathComponent("config"), encoding: .utf8)
    let name = configValue("name", in: config)
    let email = configValue("email", in: config)
    guard let name, !name.isEmpty, let email, !email.isEmpty else {
      throw SnapshotError.hostNotConfigured
    }
    return "\(name) <\(email)>"
  }

  func headCommitID() throws -> String {
    let headText = try String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
    let commitID: String
    if headText.hasPrefix("ref:") {
      let ref = headText.dropFirst("ref:".count)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard ref.hasPrefix("refs/heads/") else {
        throw SnapshotError.gitCommandFailed("host has no commit")
      }
      let refFile = gitDir.appendingPathComponent(ref)
      guard FileManager.default.fileExists(atPath: refFile.path) else {
        throw SnapshotError.gitCommandFailed("host has no commit")
      }
      commitID = try String(contentsOf: refFile, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
      commitID = headText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard isObjectID(commitID) else {
      throw SnapshotError.gitCommandFailed("host has no commit")
    }
    return commitID
  }

  func readObject(_ id: String, kind: String) throws -> Data {
    let store = ObjectStore(directory: gitDir.appendingPathComponent("objects"))
    return try store.read(id, kind: kind)
  }

  func close() {}

  private var gitDir: URL { host.appendingPathComponent(".git") }

  /// Reads `key` (`name`, `email`) from the host's `.git/config` `[user]` section.
  private func configValue(_ key: String, in config: String) -> String? {
    var section = ""
    for rawLine in config.split(separator: "\n") {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("["), line.hasSuffix("]") {
        section = String(line.dropFirst().dropLast())
        continue
      }
      guard section == "user" else { continue }
      guard let eq = line.firstIndex(of: "=") else { continue }
      let name = line[..<eq].trimmingCharacters(in: .whitespaces)
      guard name == key else { continue }
      var value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      }
      return value
    }
    return nil
  }
}
