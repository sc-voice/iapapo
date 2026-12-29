import SwiftUI
import VACore

/// The detail pane for the project selected in the outline sidebar. For now it
/// shows the project's name; "things in a project" come next.
struct ProjectView: View {
  var body: some View {
    BackgroundWrapper {
      VStack(alignment: .leading, spacing: 12) {
        Text("Project")
          .vaStyle(.heading)
        if let name = voiceAgent.currentProject {
          Text(name)
            .vaStyle(.title)
        } else {
          Text("No project selected")
            .vaStyle(.note)
            .foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding()
    }
  }
}

#Preview {
  ProjectView()
}
