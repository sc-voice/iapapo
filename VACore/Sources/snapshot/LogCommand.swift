import ArgumentParser
import Foundation
import VACore

/// `snapshot log`: prints commits, newest first.
struct LogCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "log",
    abstract: "Print commits, newest first."
  )

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    for commit in try snapshot.log() {
      print(Self.line(for: commit))
    }
  }

  /// Git's `log --oneline` form: `<id> <message>`.
  static func line(for commit: CommitInfo) -> String {
    "\(commit.id) \(commit.message)"
  }
}
