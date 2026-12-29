import Foundation
import Testing
@testable import VACore

private func makeTempDir() throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("watcher-test-" + UUID().uuidString, isDirectory: true)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func writeFile(_ text: String, to path: String, in dir: URL) throws {
  let url = dir.appendingPathComponent(path)
  try FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try text.write(to: url, atomically: true, encoding: .utf8)
}

private func allNodes(_ graph: any Graph) async -> [Node] {
  let everything = try! PredicateGraph(GraphSnapshot(
    zuid: ZUID.create(),
    nodes: [Node(
      zuid: ZUID.create(),
      labels: ["Predicate.true"],
      summary: "",
      lemmas: "",
      data: [:],
    )],
    edges: [],
  ))
  return (try? await graph.findNodes(filter: everything, options: nil)) ?? []
}

private func node(path: String, in graph: any Graph) async -> Node? {
  let nodes = await allNodes(graph)
  return nodes.first { node in
    guard case let .string(value) = node.data["path"] else { return false }
    return value == path
  }
}

@Test func initialScanBuildsTree() async throws {
  let root = try makeTempDir()
  try writeFile("hello", to: "sub/a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  let changed = try await watcher.scanOnce()
  #expect(changed)

  let rootNode = await node(path: "", in: watcher)
  #expect(rootNode?.labels == ["Directory"])
  #expect(rootNode?.name == root.lastPathComponent)

  let dirNode = await node(path: "sub", in: watcher)
  #expect(dirNode?.labels == ["Directory"])
  #expect(dirNode?.name == "sub")

  let fileNode = await node(path: "sub/a.txt", in: watcher)
  #expect(fileNode?.labels == ["File"])
  #expect(fileNode?.name == "a.txt")
  guard case let .number(size) = fileNode?.data["size"] else {
    Issue.record("expected file size in data")
    return
  }
  #expect(size == 5)

  // Edges: root -> sub -> a.txt, all of type "contains".
  guard let fileZuid = fileNode?.zuid, let dirZuid = dirNode?.zuid else {
    Issue.record("missing file or directory node")
    return
  }
  let incoming = try await watcher.edges(from: fileZuid, type: nil, direction: .incoming)
  #expect(incoming.count == 1)
  #expect(incoming.first?.fromZUID == dirZuid)
  #expect(incoming.first?.type == "contains")
}

@Test func newFileAppearsOnNextScan() async throws {
  let root = try makeTempDir()
  try writeFile("one", to: "a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()
  #expect(await node(path: "b.txt", in: watcher) == nil)

  try writeFile("two", to: "b.txt", in: root)
  let changed = try await watcher.scanOnce()
  #expect(changed)

  let node = await node(path: "b.txt", in: watcher)
  #expect(node != nil)
  #expect(node?.labels == ["File"])
}

@Test func fileDeletionRemovesNode() async throws {
  let root = try makeTempDir()
  try writeFile("gone", to: "a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()
  #expect(await node(path: "a.txt", in: watcher) != nil)

  try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
  let changed = try await watcher.scanOnce()
  #expect(changed)
  #expect(await node(path: "a.txt", in: watcher) == nil)

  // The root still exists.
  #expect(await node(path: "", in: watcher) != nil)
}

@Test func directoryDeletionRemovesSubtree() async throws {
  let root = try makeTempDir()
  try writeFile("nested", to: "sub/deep/file.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()
  #expect(await node(path: "sub/deep/file.txt", in: watcher) != nil)

  try FileManager.default.removeItem(at: root.appendingPathComponent("sub"))
  let changed = try await watcher.scanOnce()
  #expect(changed)
  #expect(await node(path: "sub/deep/file.txt", in: watcher) == nil)
  #expect(await node(path: "sub", in: watcher) == nil)
  #expect(await node(path: "sub/deep", in: watcher) == nil)
}

@Test func modtimeChangeUpdatesNode() async throws {
  let root = try makeTempDir()
  let url = root.appendingPathComponent("a.txt")
  try writeFile("v1", to: "a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()
  let before = await node(path: "a.txt", in: watcher)
  guard case let .string(beforeMtime) = before?.data["mtime"] else {
    Issue.record("expected mtime in data")
    return
  }

  let later = Date().addingTimeInterval(60)
  try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: url.path)
  let changed = try await watcher.scanOnce()
  #expect(changed)

  let after = await node(path: "a.txt", in: watcher)
  guard case let .string(afterMtime) = after?.data["mtime"] else {
    Issue.record("expected mtime in data")
    return
  }
  #expect(beforeMtime != afterMtime)
}

@Test func unchangedFileIsNotUpdated() async throws {
  let root = try makeTempDir()
  try writeFile("same", to: "a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()
  let changed = try await watcher.scanOnce()
  #expect(!changed)
}

@Test func symlinkIsSkipped() async throws {
  let root = try makeTempDir()
  let outside = try makeTempDir()
  defer {
    try? FileManager.default.removeItem(at: root)
    try? FileManager.default.removeItem(at: outside)
  }
  try writeFile("outside", to: "outside.txt", in: outside)
  try FileManager.default.createSymbolicLink(
    at: root.appendingPathComponent("link.txt"),
    withDestinationURL: outside.appendingPathComponent("outside.txt"),
  )
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(root: root)
  _ = try await watcher.scanOnce()

  #expect(await node(path: "link.txt", in: watcher) == nil)
}

@Test func hiddenFilesSkippedWhenFlagSet() async throws {
  let root = try makeTempDir()
  try writeFile("visible", to: "a.txt", in: root)
  try writeFile("hidden", to: ".hidden.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let hiddenWatcher = DirectoryGraph(root: root, config: .init(hideHiddenFiles: true))
  _ = try await hiddenWatcher.scanOnce()
  #expect(await node(path: "a.txt", in: hiddenWatcher) != nil)
  #expect(await node(path: ".hidden.txt", in: hiddenWatcher) == nil)

  let visibleWatcher = DirectoryGraph(root: root, config: .init(hideHiddenFiles: false))
  _ = try await visibleWatcher.scanOnce()
  #expect(await node(path: ".hidden.txt", in: visibleWatcher) != nil)
}

@Test func foregroundPausesPolling() async throws {
  let root = try makeTempDir()
  try writeFile("one", to: "a.txt", in: root)
  defer { try? FileManager.default.removeItem(at: root) }

  let watcher = DirectoryGraph(
    root: root,
    config: .init(interval: .milliseconds(50)),
  )
  await watcher.start()

  try await Task.sleep(for: .milliseconds(200))
  #expect(await node(path: "a.txt", in: watcher) != nil)

  await watcher.setForeground(false)
  try writeFile("two", to: "b.txt", in: root)
  try await Task.sleep(for: .milliseconds(200))
  #expect(await node(path: "b.txt", in: watcher) == nil)

  await watcher.setForeground(true)
  var appeared = false
  for _ in 0..<40 {
    if await node(path: "b.txt", in: watcher) != nil {
      appeared = true
      break
    }
    try await Task.sleep(for: .milliseconds(50))
  }
  #expect(appeared)

  await watcher.stop()
}

@Test func notADirectoryThrows() async throws {
  let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("missing-" + UUID().uuidString, isDirectory: true)
  let watcher = DirectoryGraph(root: root)

  await #expect(throws: DirectoryGraphError.self) {
    try await watcher.scanOnce()
  }
}
