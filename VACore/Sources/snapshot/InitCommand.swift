import ArgumentParser
import Foundation
import VACore

/// `snapshot init <host-path>`: creates the SR in the current (empty) folder
/// for a clean host git repository.
struct InitCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "init",
    abstract: "Create the snapshot in the current folder for a clean host git repository."
  )

  @Argument(help: "Path to the clean host git repository (HGR).")
  var hostPath: String

  func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let snapshot = Snapshot(root: root)
    try snapshot.initialize(host: URL(fileURLWithPath: hostPath))
  }
}
