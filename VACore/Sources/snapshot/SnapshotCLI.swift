import ArgumentParser

/// Root of the `snapshot` CLI, which records the change history of the current
/// folder in a git-format .snapshot store. It only lists its subcommands; each
/// subcommand lives in its own file.
@main
struct SnapshotCLI: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "snapshot",
    abstract: "Records the change history of the current folder in a git-format .snapshot store.",
    subcommands: [
      InitCommand.self,
      SyncCommand.self,
      StatusCommand.self,
      CommitCommand.self,
      LogCommand.self,
      HistoryCommand.self,
    ]
  )
}
