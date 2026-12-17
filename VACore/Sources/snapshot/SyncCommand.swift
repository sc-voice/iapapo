import ArgumentParser
import Foundation
import VACore

/// `snapshot sync`: makes the two sides aligned — merges the SR's changes back
/// into the HGR (if any are unmerged), then materializes the HGR's state into the SR.
struct SyncCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "sync",
    abstract: "Make the two sides aligned: merge the snapshot's changes back into the host, then materialize the host's state into the snapshot."
  )

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    let report = try snapshot.sync()
    print(Self.line(for: report))
  }

  /// Plain human-readable output: `Synced` on success, or the refused files.
  static func line(for report: MergeBackReport) -> String {
    switch report.outcome {
    case .merged:
      return "Synced"
    case .refused:
      let files = report.refusedFiles.joined(separator: ", ")
      if let path = report.mergeFailPath {
        return "Refused: \(files) (see \(path.path))"
      }
      return "Refused: \(files)"
    }
  }
}
