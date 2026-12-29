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
}
