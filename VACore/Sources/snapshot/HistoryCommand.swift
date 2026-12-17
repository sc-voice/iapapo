import ArgumentParser
import Foundation
import VACore

/// `snapshot history <path>`: prints commits where `path` changed, newest first.
struct HistoryCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "history",
    abstract: "Print commits where path changed, newest first."
  )

  @Argument(help: "Path to follow through history.")
  var path: String

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    for commit in try snapshot.history(of: path) {
      print(Self.line(for: commit))
    }
  }

  /// Git's `log --oneline` form: `<id> <message>`.
  static func line(for commit: CommitInfo) -> String {
    "\(commit.id) \(commit.message)"
  }
}
