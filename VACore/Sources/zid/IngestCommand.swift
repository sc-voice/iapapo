import ArgumentParser
import Foundation
import VACore

/// `zid ingest PATH`: ingests one Markdown file into a graph and prints the
/// graph as JSON. Only `.md` files are supported.
struct IngestCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "ingest",
    abstract: "Ingest a Markdown file into a graph and print it as JSON."
  )

  @Argument(help: "Path to a .md file.")
  var path: String

  func run() async throws {
    print(try await IngestCommand.graphJSON(
      path: path,
      summarizer: AppleSummarizer(),
    ))
  }

  /// Ingests `path` and returns its graph as JSON text.
  /// - Parameters:
  ///   - path: the file to ingest. Its extension must be `md`.
  ///   - summarizer: summarizes the body.
  /// - Returns: the graph, in the text form `GraphSnapshot.toString()` writes.
  /// - Throws: `ValidationError` if the file is not `.md`, or the ingester's
  ///   error.
  static func graphJSON(
    path: String,
    summarizer: any Summarizer,
  ) async throws -> String {
    guard URL(fileURLWithPath: path).pathExtension.lowercased() == "md" else {
      throw ValidationError("ingest supports only .md files: \(path)")
    }
    let graph = try await MarkdownIngester(summarizer: summarizer).ingest(path)
    let snapshot = await GraphSnapshot.fromGraph(graph)
    let signed = GraphSnapshot(
      zuid: snapshot.zuid,
      nodes: snapshot.nodes,
      edges: snapshot.edges,
      signature: try snapshot.getSignature(),
    )
    return try signed.toString()
  }
}
