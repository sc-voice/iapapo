//
//  ImportProjectIdentitySheet.swift
//  VA
//
//  ECA prototype: git identity sheet — asked once, then stored in the app's
//  settings and reused for every import (ECAB7).
//

import SwiftUI

/// Sheet shown when no git identity is stored yet: collects the name and email
/// to use as the snapshot commit author. The fields are prefilled from the
/// host's reflog when available.
struct ImportProjectIdentitySheet: View {
  /// Called with the chosen name and email.
  let onConfirm: (String, String) -> Void
  /// Called on cancel.
  let onCancel: () -> Void
  /// Whether the fields were prefilled from the host's git history.
  let prefilledFromHistory: Bool

  @State private var name: String
  @State private var email: String

  init(
    initialName: String = "",
    initialEmail: String = "",
    onConfirm: @escaping (String, String) -> Void,
    onCancel: @escaping () -> Void,
  ) {
    self.onConfirm = onConfirm
    self.onCancel = onCancel
    prefilledFromHistory = !initialName.isEmpty || !initialEmail.isEmpty
    _name = State(initialValue: initialName)
    _email = State(initialValue: initialEmail)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Snapshot author")
        .font(.headline)
      Text(
        "Snapshot commits are recorded under this identity. "
          + "It is asked once, stored, and reused for every imported project.",
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      if prefilledFromHistory {
        Text("Prefilled from the host's git history — edit if this isn't you.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      TextField("Name", text: $name)
        .textFieldStyle(.roundedBorder)
      TextField("Email", text: $email)
        .textFieldStyle(.roundedBorder)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel) { onCancel() }
        Button("Continue") { onConfirm(name, email) }
          .keyboardShortcut(.defaultAction)
          .disabled(!isValid)
      }
    }
    .padding()
    .frame(minWidth: 320)
  }

  private var isValid: Bool {
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
    return !trimmedName.isEmpty && trimmedEmail.contains("@")
  }
}
