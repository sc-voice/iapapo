import Foundation

/// Errors thrown by `DirectoryGraph`.
public enum DirectoryGraphError: Error, Equatable {
  /// The root is not a directory.
  case notADirectory(String)
}

/// A live projection of a directory onto a graph.
///
/// `DirectoryGraph` polls a directory (foreground-only) and keeps an
/// `InMemoryGraph` in sync with it: one node per directory and file, one
/// `contains` edge from each parent to each child. The graph is the live
/// view — ephemeral, never persisted.
///
/// Scan conventions (shared with the RootedTree-based FileTree):
/// - labels are `Directory` / `File`
/// - `edgeType` is `contains`
/// - `data` carries `path` (relative to the root), `kind`, `mtime` (ISO 8601)
///   and `size` (files only)
///
/// Symlinks are skipped; hidden files are skipped when `hideHiddenFiles` is
/// set; files whose size is unknown are treated as dataless iCloud placeholders
/// and skipped. Change is detected by modtime: a file whose modtime changed is
/// updated in place.
public actor DirectoryGraph: Graph {
  /// Tunables. Read on each pass, so changes apply at once.
  public struct Config: Sendable {
    /// How often the foreground loop re-scans.
    public var interval: Duration
    /// Hide hidden files (dotfiles).
    public var hideHiddenFiles: Bool

    public init(interval: Duration = .seconds(2), hideHiddenFiles: Bool = true) {
      self.interval = interval
      self.hideHiddenFiles = hideHiddenFiles
    }
  }

  /// The live projection. Private; the `Graph` conformance is the
  /// public surface.
  private let graph: InMemoryGraph
  /// The directory being watched.
  public let root: URL
  private var config: Config
  /// Relative path ("" for the root) → the node's ZUID.
  private var pathMap: [String: ZUID] = [:]
  private var isForeground = true
  private var loopTask: Task<Void, Never>?
  private var eventsContinuation: VAEventStream.Continuation
  /// The stream of events emitted when a pass changes the graph.
  public let events: VAEventStream
  /// The error of the most recent failed pass, if any.
  public private(set) var lastError: DirectoryGraphError?

  public init(root: URL, config: Config = .init()) {
    self.root = root
    self.config = config
    self.graph = InMemoryGraph()
    let (stream, continuation) = VAEventStream.makeStream()
    self.events = stream
    self.eventsContinuation = continuation
  }

  /// Starts the foreground poll loop. Does nothing if already running.
  public func start() {
    guard loopTask == nil else { return }
    loopTask = Task { [weak self] in await self?.runLoop() }
  }

  /// Stops the poll loop and finishes the events stream.
  public func stop() {
    loopTask?.cancel()
    loopTask = nil
    eventsContinuation.finish()
  }

  /// Changes the poll interval. Takes effect on the next tick.
  public func setInterval(_ interval: Duration) {
    config.interval = interval
  }

  /// Changes the hidden-file filter. Takes effect on the next pass.
  public func setHideHiddenFiles(_ hideHiddenFiles: Bool) {
    config.hideHiddenFiles = hideHiddenFiles
  }

  /// The loop only scans while the app is foreground. Backgrounding pauses
  /// polling; foregrounding resumes it on the next tick.
  public func setForeground(_ foreground: Bool) {
    isForeground = foreground
  }

  /// Runs one reconcile pass. Returns true when the graph changed.
  /// Used by tests and by the loop.
  @discardableResult
  public func scanOnce() async throws -> Bool {
    do {
      let changed = try await reconcile()
      lastError = nil
      return changed
    } catch {
      lastError = error as? DirectoryGraphError
      throw error
    }
  }

  private func runLoop() async {
    while !Task.isCancelled {
      if isForeground {
        do {
          if try await scanOnce() {
            eventsContinuation.yield(VAEvent(
              action: .done,
              noun: .directoryChanged,
              value: "graph updated",
            ))
          }
        } catch {
          // lastError is set by scanOnce; keep polling.
        }
      }
      try? await Task.sleep(for: config.interval)
    }
  }

  private struct Entry {
    var modtime: Date?
    var kind: String  // "directory" | "file"
    var size: Int?
  }

  /// The reconcile: scan the directory, then apply the difference to the
  /// graph. Returns true when the graph changed.
  private func reconcile() async throws -> Bool {
    let entries = try scanEntries()
    var writes: [GraphWrite] = []
    var changed = false

    // Removals: child-first so nested deletions are recorded in order.
    let deletions = pathMap.keys.filter { entries[$0] == nil }.sorted { $0.count > $1.count }
    if !deletions.isEmpty {
      var deletedEdges = Set<ZUID>()
      for relPath in deletions {
        guard let zuid = pathMap[relPath] else { continue }
        let outgoing = await graph.edges(from: zuid, type: nil, direction: .outgoing)
        let incoming = await graph.edges(from: zuid, type: nil, direction: .incoming)
        for edge in outgoing + incoming where !deletedEdges.contains(edge.zuid) {
          deletedEdges.insert(edge.zuid)
          writes.append(.deleteEdge(edge.zuid))
        }
      }
      try await graph.apply(writes)
      // Node deletion is protocol-level only, so it is not part of the batch.
      for relPath in deletions {
        guard let zuid = pathMap[relPath] else { continue }
        pathMap[relPath] = nil
        _ = try? await graph.deleteNode(zuid)
      }
      changed = true
    }

    // Additions: parents before children ("" sorts before every path).
    let additions = entries.keys.filter { pathMap[$0] == nil }.sorted()
    var nodeWrites: [GraphWrite] = []
    var edgeWrites: [GraphWrite] = []
    for relPath in additions {
      let entry = entries[relPath]!
      let zuid = ZUID.create()
      pathMap[relPath] = zuid
      nodeWrites.append(.createNode(Node(
        zuid: zuid,
        labels: [entry.kind == "directory" ? "Directory" : "File"],
        name: name(of: relPath),
        summary: "",
        lemmas: "",
        data: data(of: relPath, entry: entry),
      )))
      if !relPath.isEmpty {
        let parentRel = parentPath(of: relPath)
        if let parentZuid = pathMap[parentRel] {
          edgeWrites.append(.createEdge(Edge(
            zuid: ZUID.create(),
            type: "contains",
            fromZUID: parentZuid,
            toZUID: zuid,
          )))
        }
      }
    }
    if !nodeWrites.isEmpty {
      try await graph.apply(nodeWrites + edgeWrites)
      changed = true
    }

    // Updates: modtime changed. The root node's modtime is not tracked — it
    // would change on every child change, which is noise, not signal.
    var updateWrites: [GraphWrite] = []
    for (relPath, entry) in entries {
      guard !relPath.isEmpty, let zuid = pathMap[relPath] else { continue }
      guard let node = await graph.getNode(zuid) else { continue }
      let storedMtime = storedMtime(of: node)
      let currentMtime = entry.modtime.map { formatter.string(from: $0) }
      guard storedMtime != currentMtime else { continue }
      updateWrites.append(.updateNode(Node(
        zuid: node.zuid,
        labels: node.labels,
        name: node.name,
        summary: node.summary,
        lemmas: node.lemmas,
        data: data(of: relPath, entry: entry),
      )))
    }
    if !updateWrites.isEmpty {
      try await graph.apply(updateWrites)
      changed = true
    }

    return changed
  }

  /// Scans the directory. Every entry not skipped by the scan rules is
  /// present in the result. The root itself is always present.
  private func scanEntries() throws -> [String: Entry] {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir),
          isDir.boolValue
    else {
      throw DirectoryGraphError.notADirectory(root.path)
    }

    var entries: [String: Entry] = [
      "": Entry(modtime: modtime(of: root), kind: "directory", size: nil)
    ]

    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isHiddenKey,
      .contentModificationDateKey, .fileSizeKey,
    ]
    let options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
    guard let enumerator = FileManager.default.enumerator(
      at: root, includingPropertiesForKeys: Array(keys), options: options
    ) else {
      throw DirectoryGraphError.notADirectory(root.path)
    }
    // The enumerator's URLs are canonical (e.g. /private/tmp/...), so the
    // root's components may not match the URLs'. Relative paths are computed
    // by anchoring on the root's basename.
    var urls: [URL] = []
    for case let url as URL in enumerator {
      urls.append(url)
    }

    for url in urls {
      guard let relPath = relativePath(of: url) else { continue }
      guard let values = try? url.resourceValues(forKeys: keys) else { continue }
      if values.isSymbolicLink == true { continue }
      if values.isRegularFile == true && values.fileSize == nil { continue }  // not yet downloaded
      if config.hideHiddenFiles && values.isHidden == true { continue }
      let isDirectory = values.isDirectory == true
      let isFile = values.isRegularFile == true
      guard isDirectory || isFile else { continue }

      entries[relPath] = Entry(
        modtime: values.contentModificationDate,
        kind: isDirectory ? "directory" : "file",
        size: isFile ? values.fileSize : nil,
      )
    }
    return entries
  }

  private func modtime(of url: URL) -> Date? {
    try? url.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate
  }

  /// The path of `url` relative to the root, or nil when the URL is not
  /// under the root. The enumerator yields canonical URLs, so the root's
  /// components may not match the URL's; the root basename anchors the match.
  private func relativePath(of url: URL) -> String? {
    let basename = root.lastPathComponent
    let marker = "/\(basename)/"
    guard let range = url.path.range(of: marker) else { return nil }
    return String(url.path[range.upperBound...])
  }

  private func parentPath(of relPath: String) -> String {
    guard let slash = relPath.lastIndex(of: "/") else { return "" }
    return String(relPath[relPath.startIndex..<slash])
  }

  private func name(of relPath: String) -> String {
    if relPath.isEmpty { return root.lastPathComponent }
    guard let slash = relPath.lastIndex(of: "/") else { return relPath }
    return String(relPath[relPath.index(after: slash)...])
  }

  private func data(of relPath: String, entry: Entry) -> [String: JSONValue] {
    var data: [String: JSONValue] = [
      "path": .string(relPath),
      "kind": .string(entry.kind),
    ]
    if let modtime = entry.modtime {
      data["mtime"] = .string(formatter.string(from: modtime))
    }
    if let size = entry.size {
      data["size"] = .number(Double(size))
    }
    return data
  }

  private func storedMtime(of node: Node) -> String? {
    guard case let .string(value) = node.data["mtime"] else { return nil }
    return value
  }

  private var formatter: ISO8601DateFormatter {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
  }

  // MARK: Graph conformance — forwards to the internal projection

  public func createNode(_ node: Node) async throws -> Node {
    try await graph.createNode(node)
  }

  public func getNode(_ zuid: ZUID) async throws -> Node? {
    try await graph.getNode(zuid)
  }

  public func updateNode(_ node: Node) async throws -> Node {
    try await graph.updateNode(node)
  }

  public func deleteNode(_ zuid: ZUID) async throws -> Node {
    try await graph.deleteNode(zuid)
  }

  public func createEdge(_ edge: Edge) async throws -> Edge {
    try await graph.createEdge(edge)
  }

  public func updateEdge(_ edge: Edge) async throws -> Edge {
    try await graph.updateEdge(edge)
  }

  public func getEdge(_ zuid: ZUID) async throws -> Edge? {
    try await graph.getEdge(zuid)
  }

  public func deleteEdge(_ zuid: ZUID) async throws -> Edge {
    try await graph.deleteEdge(zuid)
  }

  public func edges(
    from zuid: ZUID,
    type: String?,
    direction: Direction,
  ) async throws -> [Edge] {
    try await graph.edges(from: zuid, type: type, direction: direction)
  }

  public func countEdges(to zuid: ZUID, type: String?) async throws -> Int {
    try await graph.countEdges(to: zuid, type: type)
  }

  public func findNodes(
    filter: any NodeFilter,
    options: FindNodesOptions?,
  ) async throws -> [Node] {
    try await graph.findNodes(filter: filter, options: options)
  }

  public func fullTextSearch(
    _ query: String,
    labels: LabelQuery,
    limit: Int,
  ) async throws -> [Node] {
    try await graph.fullTextSearch(query, labels: labels, limit: limit)
  }

  public func apply(_ batch: [GraphWrite]) async throws {
    try await graph.apply(batch)
  }
}
