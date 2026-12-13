import ArgumentParser

/// Root of the `zid` CLI, which manages several things. It only lists its
/// subcommands; each subcommand lives in its own file.
@main
struct Zid: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "zid",
    abstract: "Manage ZUIDs and other unspecified things.",
    subcommands: [ZuidCommand.self, IngestCommand.self]
  )
}
