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

  @Argument(help: "Expected commit ID for the snapshot's HEAD. When given, the SR's HEAD is verified against it before any merge; a mismatch throws headMismatch.")
  var commitId: String?

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    let report = try snapshot.sync(expectedCommitId: commitId)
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
