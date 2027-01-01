//
//  AppView.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/3/23.
//

import Foundation
import SwiftUI

struct AppView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager
    @Environment(\.openSettings_backport) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            if bluetoothManager.mugs.isEmpty {
                ConnectMugView()
            } else {
                MugSwitcherView()
            }
        }
        .overlay {
            if appState.shouldShowSnowfall {
                SnowfallView()
            }
        }
        .contextMenu {
            Button("Settings") {
                openSettings()
            }
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .onAppear {
            syncSelection()
        }
        .onChange(of: bluetoothManager.mugs.map(\.id.uuidString)) { _ in
            syncSelection()
        }
    }

    private var selectedMug: EmberMug? {
        guard let id = appState.selectedMugId else { return nil }
        return bluetoothManager.mugs.first(where: { $0.id == id })
    }

    private func firstNonEmptyConnectedMug() -> EmberMug? {
        bluetoothManager.mugs.first(where: { $0.connectionState == .connected && $0.liquidState != .empty })
    }

    private func syncSelection() {
        let mugs = bluetoothManager.mugs
        guard !mugs.isEmpty else {
            appState.selectedMugId = nil
            return
        }

        // Keep current selection if it still exists (user can switch to any mug regardless of liquid state).
        if let selected = selectedMug {
            appState.selectedMugId = selected.id
            return
        }

        // No valid selection: prefer any non-empty connected mug, then first.
        if let nonEmpty = firstNonEmptyConnectedMug() {
            appState.selectedMugId = nonEmpty.id
            return
        }

        appState.selectedMugId = mugs.first?.id
    }
}

struct MugSwitcherView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager

    var body: some View {
        Group {
            if let mug = selectedMug {
                MugControlView(mug: mug)
                    .id(mug.id)
            } else {
                Text("No mug selected").padding()
            }
        }
    }

    private var selectedMug: EmberMug? {
        guard let id = appState.selectedMugId else { return bluetoothManager.mugs.first }
        return bluetoothManager.mugs.first(where: { $0.id == id }) ?? bluetoothManager.mugs.first
    }
}
