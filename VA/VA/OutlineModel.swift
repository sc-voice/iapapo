//
//  OutlineModel.swift
//  VA
//
//  Owns the live outline: the static app-ux-tree chrome (Home wrapper and
//  section nodes) with the Projects section's children rendered from a
//  DirectoryGraph over the iCloud Snapshots folder. A live projection, not a
//  store — the graph is the truth, reconciled by DirectoryGraph's poll loop.
//

import Foundation
import VACore

@MainActor
@Observable
final class OutlineModel {
  /// The rendered outline rows (top-level: the static section nodes).
  private(set) var roots: [OutlineItem] = []
  /// A user-facing failure message, or nil when healthy.
  private(set) var failureMessage: String?
  /// The selected row's path (chain of ZIDs from the section root), or nil.
  var currentRow: [ZUID]?

  /// The live graph over the Snapshots folder; nil when iCloud is unavailable.
  private let directoryGraph: DirectoryGraph?
  /// The static sections from app-ux-tree.json, loaded once at start.
  private var staticSections: [OutlineItem] = []
  private var eventTask: Task<Void, Never>?

  init() {
    if let snapshots = try? SnapshotLocation.snapshotsFolder() {
      self.directoryGraph = DirectoryGraph(root: snapshots)
    } else {
      self.directoryGraph = nil
      self.failureMessage = "iCloud Drive is unavailable. Sign in to iCloud in System Settings, then try again."
    }
  }

  /// Loads the static chrome, starts the live graph and its event loop.
  /// Idempotent.
  func start() async {
    guard eventTask == nil else { return }
    eventTask = Task { [weak self] in
      guard let self else { return }
      await self.loadChrome()
      if let graph = self.directoryGraph {
        await graph.start()
        let events = await graph.events
        for await _ in events { await self.refresh() }
      }
      await self.refresh()
    }
  }

  /// Cancels the event loop. Not wired into the view yet — the model lives
  /// for the app's lifetime, like importProject.
  func stop() {
    eventTask?.cancel()
    eventTask = nil
  }

  // MARK: - Chrome

  /// Loads app-ux-tree.json once and extracts the Home node's section items.
  /// Failures are logged and surfaced in the sidebar.
  private func loadChrome() async {
    guard let url = Bundle.main.url(forResource: "app-ux-tree", withExtension: "json") else {
      failureMessage = "app-ux-tree.json is missing from the app bundle."
      VALogger.log.error("outline: app-ux-tree.json missing from bundle")
      return
    }
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      failureMessage = "app-ux-tree.json could not be read from \(url.path)."
      VALogger.log.error("outline: app-ux-tree.json unreadable")
      return
    }
    do {
      let tree = try RootedTree.fromJSON(text)
      let graph = try await tree.toGraph()
      let homeLabel = UserDefaultsSettings().homeLabel
      guard let home = try await Outline.homeRoot(label: homeLabel, in: graph) else {
        failureMessage = "app-ux-tree.json has no Home node."
        VALogger.log.error("outline: no Home node in app-ux-tree.json")
        return
      }
      guard let homeItem = try await Outline.tree(root: home.zuid, edgeTypes: ["app-ux-child"], in: graph) else {
        failureMessage = "app-ux-tree.json has no outline sections."
        VALogger.log.error("outline: no sections in app-ux-tree.json")
        return
      }
      staticSections = homeItem.children ?? []
      failureMessage = nil
    } catch {
      failureMessage = "app-ux-tree.json is not a valid RootedTree: \(error)"
      VALogger.log.error("outline: app-ux-tree.json invalid: \(error)")
    }
  }

  // MARK: - Refresh

  /// Re-projects the outline. Static sections render as stored; the Projects
  /// section's children come from the live graph — the folder's immediate
  /// children, each carrying its subtree.
  private func refresh() async {
    guard let graph = directoryGraph else { return }
    do {
      var projectsChildren: [OutlineItem] = []
      let projectsSectionPath = staticSections
        .first { $0.node.labels.contains("Projects") }?.path ?? []
      if let root = try await Outline.oldest(in: graph),
         let liveTree = try await Outline.tree(root: root.zuid, edgeTypes: ["contains"], in: graph) {
        for child in liveTree.children ?? [] {
          projectsChildren.append(remap(child, to: projectsSectionPath))
        }
      }
      roots = staticSections.map { section in
        guard section.node.labels.contains("Projects") else { return section }
        return OutlineItem(
          path: section.path,
          node: section.node,
          children: projectsChildren.isEmpty ? nil : projectsChildren,
        )
      }
      failureMessage = nil
    } catch {
      roots = []
      failureMessage = "The outline could not be read."
      VALogger.log.error("outline: refresh failed: \(error)")
    }
    if let cur = currentRow, !pathExists(cur, in: roots) {
      currentRow = nil
    }
  }

  /// Whether `path` appears anywhere in the rendered roots.
  private func pathExists(_ path: [ZUID], in items: [OutlineItem]) -> Bool {
    for item in items {
      if item.path == path { return true }
      if let children = item.children, pathExists(path, in: children) { return true }
    }
    return false
  }

  /// Re-roots an item's path under its static section so disclosure state
  /// tracks the stable section identity.
  private func remap(_ item: OutlineItem, to sectionPath: [ZUID]) -> OutlineItem {
    let newPath = sectionPath + item.path.dropFirst()
    let newChildren = item.children?.map { remap($0, to: newPath) }
    return OutlineItem(path: newPath, node: item.node, children: newChildren)
  }
}

/// The app's outline singleton.
@MainActor let outlineModel = OutlineModel()
