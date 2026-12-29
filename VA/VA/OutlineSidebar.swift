import SwiftUI
import VACore

/// The sidebar outline, rendered live from the Snapshots folder.
/// The static app-ux-tree chrome (Home wrapper, Projects section) is loaded
/// once; the Projects section's children come from the live DirectoryGraph.
struct OutlineSidebar: View {
  var body: some View {
    List(
      outlineModel.roots,
      children: \.children,
      selection: Binding(
        get: { outlineModel.currentRow },
        set: { outlineModel.currentRow = $0 }
      )
    ) { item in
      Text(item.node.name.isEmpty ? "\(item.node.zuid)" : item.node.name)
        .vaStyle(.content)
    }
    .navigationTitle("Outline")
    .onChange(of: outlineModel.currentRow) { _, _ in updateCurrentProject() }
    .task { await outlineModel.start() }
    .overlay {
      if outlineModel.roots.isEmpty {
        if let failureMessage = outlineModel.failureMessage {
          VStack(alignment: .center, spacing: 6) {
            Text("Outline unavailable")
              .vaStyle(.heading)
            Text(failureMessage)
              .vaStyle(.note)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          .padding()
        } else {
          Text("No outline")
            .vaStyle(.content)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
  /// Mirrors the selected row into `voiceAgent.currentProject`: the row's name
  /// when it is a project (a direct child of the Projects section), else nil.
  private func updateCurrentProject() {
    guard let row = outlineModel.currentRow,
          let item = projectItem(for: row) else {
      voiceAgent.currentProject = nil
      return
    }
    voiceAgent.currentProject = item.node.name.isEmpty ? "\(item.node.zuid)" : item.node.name
  }

  /// The project row for `row`, or nil when `row` is not a direct child of the
  /// Projects section.
  private func projectItem(for row: [ZUID]) -> OutlineItem? {
    for section in outlineModel.roots
    where section.node.labels.contains("Projects") {
      for child in section.children ?? [] where child.path == row {
        return child
      }
    }
    return nil
  }
}
