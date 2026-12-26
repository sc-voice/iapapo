//
//  ImportProjectSheet.swift
//  VA
//
//  SR naming sheet for the ECA prototype (ECAB3): offered a different SR name
//  when the default name is taken.
//

import SwiftUI

/// Sheet shown when the host's default SR name is taken: confirm or edit the name.
struct ImportProjectNameSheet: View {
  /// The suggested name (host project name).
  let suggestedName: String
  /// Called with the chosen name.
  let onConfirm: (String) -> Void
  /// Called on cancel.
  let onCancel: () -> Void

  @State private var name: String

  init(suggestedName: String, onConfirm: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
    self.suggestedName = suggestedName
    self.onConfirm = onConfirm
    self.onCancel = onCancel
    _name = State(initialValue: suggestedName)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Name the snapshot folder")
        .font(.headline)
      Text("The name “\(suggestedName)” is already taken. Choose a different name.")
        .font(.callout)
        .foregroundStyle(.secondary)
      TextField("Folder name", text: $name)
        .textFieldStyle(.roundedBorder)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel) { onCancel() }
        Button("Create") { onConfirm(name) }
          .keyboardShortcut(.defaultAction)
      }
    }
    .padding()
    .frame(minWidth: 320)
  }
}
