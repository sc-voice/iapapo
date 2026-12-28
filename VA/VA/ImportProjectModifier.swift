//
//  ImportProjectModifier.swift
//  VA
//
//  Wires the ECA prototype's file picker, naming sheet and alert into any view.
//

import SwiftUI
import UniformTypeIdentifiers

/// Applies the Import Project flow modifiers to the app's root view.
struct ImportProjectModifier: ViewModifier {
  func body(content: Content) -> some View {
    content
      .fileImporter(
        isPresented: Binding(
          get: { importProject.presentingPicker },
          set: { importProject.presentingPicker = $0 },
        ),
        allowedContentTypes: [.folder],
      ) { result in
        importProject.handleHostSelection(result)
      }
      .sheet(isPresented: Binding(
        get: { importProject.pendingHost != nil },
        set: { if !$0 { importProject.cancelName() } },
      )) {
        ImportProjectNameSheet(
          suggestedName: importProject.pendingHost?.lastPathComponent ?? "",
          onConfirm: { name in importProject.confirmName(name) },
          onCancel: { importProject.cancelName() },
        )
      }
      .sheet(isPresented: Binding(
        get: { importProject.pendingIdentityHost != nil },
        set: { if !$0 { importProject.cancelIdentity() } },
      )) {
        ImportProjectIdentitySheet(
          initialName: importProject.pendingIdentityPrefill?.name ?? "",
          initialEmail: importProject.pendingIdentityPrefill?.email ?? "",
          onConfirm: { name, email in
            importProject.confirmIdentity(name: name, email: email)
          },
          onCancel: { importProject.cancelIdentity() },
        )
      }
      .alert(
        "Import Project",
        isPresented: Binding(
          get: { importProject.message != nil },
          set: { if !$0 { importProject.message = nil } },
        ),
        actions: {
          Button("OK") {}
        },
        message: { Text(importProject.message ?? "") },
      )
  }
}
