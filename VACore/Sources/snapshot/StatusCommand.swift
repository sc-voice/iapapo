import ArgumentParser
import Foundation
import VACore

/// `snapshot status`: reports the folder vs HEAD: added, modified, removed.
struct StatusCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "status",
    abstract: "Report the folder vs HEAD: added, modified, removed."
  )

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    for change in try snapshot.status() {
      print(Self.line(for: change))
    }
  }

  /// Git's `status --short` form: `A  path`, `M  path`, `D  path`.
  static func line(for change: Change) -> String {
    switch change.kind {
    case .added: "A  \(change.path)"
    case .modified: "M  \(change.path)"
    case .removed: "D  \(change.path)"
    }
  }
}
