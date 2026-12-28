import Foundation

/// macOS implementation: shells out to git. The proven, tested path.
final class SnapshotGitMac: SnapshotGit {
  private let host: URL
  /// Lazily opened on the first object read and held for the initialize path.
  private var batch: CatFileBatch?

  init(host: URL) {
    self.host = host
  }

  func uncommittedFiles() throws -> [String] {
    let dirty = try Git.run(
      ["status", "--porcelain=v1", "--untracked-files=all"],
      in: host,
    )
    return dirty.split(separator: "\n")
      .map { line in String(line.dropFirst(min(3, line.count))) }
      .filter { !$0.isEmpty }
      .sorted()
  }

  func existingOperationMarkers() throws -> [String] {
    var found: [String] = []
    for marker in snapshotGitOperationMarkers {
      let path = try Git.run(["rev-parse", "--git-path", marker], in: host)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if FileManager.default.fileExists(atPath: URL(
        fileURLWithPath: path,
        relativeTo: host,
      ).path) {
        found.append(marker)
      }
    }
    return found
  }

  func branch() throws -> String {
    let branch: String
    do {
      branch = try Git.run(["symbolic-ref", "--quiet", "--short", "HEAD"], in: host)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch let error as SnapshotError {
      // `--quiet` exits 1 with no output only for a detached HEAD; anything
      // else is a real failure and must reach the caller.
      if case .gitCommandFailed(let message) = error, message.isEmpty {
        throw SnapshotError.hostNotOnBranch
      }
      throw error
    }
    guard !branch.isEmpty else { throw SnapshotError.hostNotOnBranch }
    return branch
  }

  func author() throws -> String {
    let name = (try? Git.run(["config", "user.name"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let email = (try? Git.run(["config", "user.email"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let name, !name.isEmpty, let email, !email.isEmpty else {
      throw SnapshotError.hostNotConfigured
    }
    return "\(name) <\(email)>"
  }

  func headCommitID() throws -> String {
    let head = try Git.run(["rev-parse", "--verify", "HEAD^{commit}"], in: host)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard isObjectID(head) else { throw SnapshotError.gitCommandFailed("host has no commit") }
    return head
  }

  func readObject(_ id: String, kind: String) throws -> Data {
    if batch == nil { batch = try CatFileBatch(host: host) }
    return try batch!.read(id, kind: kind)
  }

  func close() {
    batch?.close()
    batch = nil
  }
}
