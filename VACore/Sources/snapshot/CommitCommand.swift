import ArgumentParser
import Foundation
import VACore

/// `snapshot commit <message>`: captures the whole folder. Fails with
/// `nothingToCommit` when the tree is unchanged.
struct CommitCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "commit",
    abstract: "Capture the whole folder; fails with nothingToCommit when the tree is unchanged."
  )

  @Argument(help: "Commit message.")
  var message: String

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    let id = try snapshot.commit(message)
    print(Self.line(for: id, message: message))
  }

  /// Git's `log --oneline` form: `<id> <message>`.
  static func line(for id: String, message: String) -> String {
    "\(id) \(message)"
  }
}
