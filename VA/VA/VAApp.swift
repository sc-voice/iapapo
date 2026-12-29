//
//  VAApp.swift
//  VA
//
//  Created by Visakha on 10/29/26.
//

import SwiftUI
import VACore

@main
struct VAApp: App {
  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0

  /// Sets the zoom, rounded to the step and clamped to the allowed range.
  private func setZoom(_ value: Double) {
    let stepped = (value * 10).rounded() / 10
    zoom = min(max(stepped, TextMetrics.zoomRange.lowerBound), TextMetrics.zoomRange.upperBound)
  }

  init() {
    VALogger.log.info("Version \(marketingVersion) build \(buildVersion)")
  }

  var body: some Scene {
    WindowGroup {
      NavigationSplitView {
        OutlineSidebar()
      } detail: {
        if outlineModel.currentRow?.last == ChatView.viewZUID {
          ChatScreen()
        } else if outlineModel.currentRow?.last == SettingsView.viewZUID {
          SettingsView()
        } else if voiceAgent.currentProject != nil {
          ProjectView()
        } else {
          ContentView()
        }
      }
    }
    .commands {
      CommandGroup(after: .newItem) {
        Button("Import Project...") { importProject.presentPicker() }
      }
      CommandGroup(after: .toolbar) {
        Button("Zoom In") { setZoom(zoom + TextMetrics.zoomStep) }
          .keyboardShortcut("+", modifiers: .command)
        Button("Zoom Out") { setZoom(zoom - TextMetrics.zoomStep) }
          .keyboardShortcut("-", modifiers: .command)
        Button("Actual Size") { setZoom(1.0) }
          .keyboardShortcut("0", modifiers: .command)
      }
    }
  }
}
